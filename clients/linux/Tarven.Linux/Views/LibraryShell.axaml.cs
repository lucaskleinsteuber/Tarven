using System.ComponentModel;
using Tarven.Contracts;
using Tarven.Linux.Controls;
using Tarven.Linux.Core;
using Tarven.Linux.Core.Flow;
using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Library;
using Tarven.Linux.Management;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Chrome;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;

namespace Tarven.Linux.Views;

/// <summary>A row in the sidebar.</summary>
public sealed record SidebarItem(LibraryDestination Destination, string Title, Geometry? Icon, int BadgeCount = 0)
{
    public bool HasBadge => BadgeCount > 0;

    public string BadgeText => BadgeCount > 99 ? "99+" : BadgeCount.ToString(System.Globalization.CultureInfo.InvariantCulture);
}

/// <summary>
/// The window's frame: the blurred sidebar with the library pages, and the page beside it. Pages
/// stay full height beneath the sidebar, like the Mac app's. Each sidebar page stays alive while
/// another is shown, so its scroll position and artwork stay; detail pages open over it and Back
/// (or Alt+Left) returns.
/// </summary>
public sealed partial class LibraryShell : UserControl, ILibraryNavigator
{
    public const double MinimumSidebarWidth = 210;
    public const double MaximumSidebarWidth = 300;

    private readonly Dictionary<LibraryDestination, LibraryPageBase> pages = [];
    private readonly List<LibraryPageBase> details = [];
    private double sidebarWidth;
    private double? resizeStartWidth;
    private double resizeStartX;
    private bool sidebarVisible = true;
    private double leadingInset;
    private AppSession? session;
    /// <summary>Stops the owner's security notes for the profile that was open.</summary>
    private Action? stopSecurityAlerts;
    /// <summary>Stops asking for devices waiting to be let in.</summary>
    private Action? stopDeviceRequests;

    /// <summary>The banner's waiting devices while an owner profile is open on a server that lists them.</summary>
    internal DeviceApprovalBanner? DeviceApprovalBanner { get; private set; }
    private LibraryContext? context;

    /// <summary>The connected server's library client, for settings that depend on what the server offers.</summary>
    public LibraryClient? Client => context?.Store.Client;
    private bool restoring;

    /// <summary>The decoder factory, for previews outside the player such as the intro and credits editor.</summary>
    public Tarven.Linux.Core.Playback.IVideoEngineFactory? Engines { get; set; }

    public LibraryShell()
    {
        InitializeComponent();
        // A closed window asks for no more waiting devices; shown again, it asks again.
        DetachedFromVisualTree += (_, _) =>
        {
            stopDeviceRequests?.Invoke();
            stopDeviceRequests = null;
        };
        AttachedToVisualTree += (_, _) =>
        {
            if (stopDeviceRequests is null && context is { } open) StartDeviceRequests(open.Store);
        };
        SidebarBackdrop.Source = PageLayer;
        sidebarWidth = Sidebar.Width;
        BuildSidebar(SidebarLayout.Default, supportsWatchlist: true);
        SidebarList.SelectionChanged += (_, _) =>
        {
            if (restoring) return;
            details.Clear();
            ShowCurrentPage();
            if (context is { } open)
                open.Store.Preferences.SaveLastDestination(open.Store.Client.Server.ServerId, open.Store.Client.Profile.User.Id, Destination);
            if (Destination == LibraryDestination.Home && context is { } current) _ = current.Store.RefreshShownHomeAsync();
        };
        // Choosing the page already selected (Home while a title is open) returns to it.
        SidebarList.Tapped += (_, _) =>
        {
            if (details.Count == 0) return;
            details.Clear();
            ShowCurrentPage();
        };
        SidebarToggle.Click += (_, _) => SidebarVisible = !SidebarVisible;
        SettingsButton.Click += (_, _) => SettingsRequested?.Invoke();
        ProfileButton.Click += async (_, _) =>
        {
            if (session is not null) await session.SwitchProfileAsync();
        };
        WindowDecorationProperties.SetElementRole(SidebarToggle, WindowDecorationsElementRole.User);
        SidebarResizeHandle.PointerPressed += (_, e) =>
        {
            resizeStartWidth = sidebarWidth;
            resizeStartX = e.GetPosition(this).X;
            e.Pointer.Capture(SidebarResizeHandle);
            e.Handled = true;
        };
        SidebarResizeHandle.PointerMoved += (_, e) =>
        {
            if (resizeStartWidth is { } start) SidebarWidth = start + e.GetPosition(this).X - resizeStartX;
        };
        SidebarResizeHandle.PointerReleased += (_, e) =>
        {
            resizeStartWidth = null;
            e.Pointer.Capture(null);
        };
        ErrorDismiss.Click += (_, _) => context?.Store.ClearError();
        ErrorRetry.Click += async (_, _) =>
        {
            if (context is null) return;
            context.Store.ClearError();
            await context.Store.RefreshAsync();
        };
        // The shortcuts listen on the whole window: right after signing in, or after a click on an
        // empty part of a page, nothing in the library has focus, and Ctrl+F, Alt+Left and Esc did
        // nothing (audit Linux L1). Keys typed in Settings or another layer stay theirs.
        TopLevel? listening = null;
        AttachedToVisualTree += (_, _) =>
        {
            listening = TopLevel.GetTopLevel(this);
            listening?.AddHandler(KeyDownEvent, OnWindowKeyDown);
        };
        DetachedFromVisualTree += (_, _) =>
        {
            listening?.RemoveHandler(KeyDownEvent, OnWindowKeyDown);
            listening = null;
        };
        SidebarList.SelectedIndex = 0;
        ShowCurrentPage();
        UpdateSidebarLayout();
    }

    internal IReadOnlyList<SidebarItem> SidebarItems => (IReadOnlyList<SidebarItem>)SidebarList.ItemsSource!;

    public LibraryDestination Destination
    {
        get => (SidebarList.SelectedItem as SidebarItem)?.Destination ?? LibraryDestination.Home;
        set => SidebarList.SelectedItem = SidebarItems.FirstOrDefault(item => item.Destination == value);
    }

    public double SidebarWidth
    {
        get => sidebarWidth;
        set
        {
            sidebarWidth = Math.Clamp(value, MinimumSidebarWidth, MaximumSidebarWidth);
            Sidebar.Width = sidebarWidth;
            UpdateSidebarLayout();
        }
    }

    public bool SidebarVisible
    {
        get => sidebarVisible;
        set
        {
            if (sidebarVisible == value) return;
            sidebarVisible = value;
            UpdateSidebarLayout();
        }
    }

    /// <summary>Room taken by window buttons at the left edge; the sidebar toggle sits beside them while the sidebar is hidden.</summary>
    public double LeadingInset
    {
        get => leadingInset;
        set
        {
            leadingInset = value;
            UpdateSidebarLayout();
        }
    }

    /// <summary>The connection whose profile shows at the foot of the sidebar and whose library the pages show.</summary>
    public AppSession? Session
    {
        get => session;
        set
        {
            if (session is not null) session.PropertyChanged -= OnSessionChanged;
            session = value;
            if (session is not null) session.PropertyChanged += OnSessionChanged;
            ShowProfile();
            AttachLibrary(session?.Library);
        }
    }

    /// <summary>The page shown now: the open detail page, or the sidebar page.</summary>
    internal LibraryPageBase? CurrentPage => PageHost.Content as LibraryPageBase;

    internal SheetHost SheetHost => Sheets;
    internal int DetailDepth => details.Count;

    public void OpenDetail(CatalogItemSummary item)
    {
        if (context is null) return;
        Push(new DetailPage(context, item));
    }

    public void OpenCollection(CollectionSummary collection)
    {
        if (context is null) return;
        Push(new CollectionDetailPage(context, collection));
    }

    public void OpenPerson(string name, string? personKey)
    {
        if (context is null) return;
        Push(new PersonPage(context, name, personKey));
    }

    public void Back()
    {
        if (details.Count == 0) return;
        details.RemoveAt(details.Count - 1);
        ShowCurrentPage();
    }

    /// <summary>Raised by the gear next to the profile; the window opens Settings.</summary>
    public event Action? SettingsRequested;

    /// <summary>Raised by the tour's buttons: the window opens Settings on that page.</summary>
    public event Action<Settings.SettingsCategory>? SettingsPageRequested;

    /// <summary>
    /// The tour's pages (F1, and once after the first connection): what Tarven does, each with a
    /// way to its settings. Done or Skip Tour close it; <paramref name="closed"/> follows with
    /// false after Skip Tour, which skips the spotlight tour too, as on the Mac.
    /// </summary>
    public void ShowGuide(bool owner, Action<bool>? closed = null)
    {
        var pages = Core.Flow.TarvenGuide.Pages(owner);
        var index = 0;
        var picture = new PathIcon { Width = 52, Height = 52, Foreground = Brushes.White };
        var tile = new Border
        {
            Width = 108,
            Height = 108,
            CornerRadius = new CornerRadius(28),
            HorizontalAlignment = HorizontalAlignment.Center,
            Background = new LinearGradientBrush
            {
                StartPoint = new RelativePoint(0, 0, RelativeUnit.Relative),
                EndPoint = new RelativePoint(1, 1, RelativeUnit.Relative),
                GradientStops = { new GradientStop(Color.FromRgb(51, 66, 158), 0), new GradientStop(Color.FromRgb(13, 97, 112), 1) },
            },
            Child = picture,
        };
        var title = new TextBlock { FontSize = 20, FontWeight = FontWeight.Bold, HorizontalAlignment = HorizontalAlignment.Center, TextAlignment = TextAlignment.Center };
        // Room for the longest page's text and a settings button on every page, so the card keeps
        // its size and Next stays where it was.
        var text = new TextBlock { Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, MaxWidth = 420, MinHeight = 72 };
        var open = new Button { Classes = { "chip" }, HorizontalAlignment = HorizontalAlignment.Center };
        var counter = new TextBlock { Classes = { "subdued" }, FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
        var back = new Button { Content = "Back", Classes = { "chip" } };
        var next = new Button { Classes = { "primary" }, IsDefault = true };
        var skip = new Button { Content = "Skip Tour", Classes = { "chip" } };
        AutomationProperties.SetName(next, "Next");
        void Show()
        {
            var page = pages[index];
            picture.Data = Application.Current?.FindResource(page.Icon) as Geometry;
            title.Text = page.Title;
            text.Text = page.Text;
            open.Opacity = page.Settings is null ? 0 : 1;
            open.IsHitTestVisible = open.Focusable = page.Settings is not null;
            open.Content = page.Settings is null ? "" : $"Open Settings › {(Enum.TryParse<Settings.SettingsCategory>(page.Settings, out var shown) ? Settings.SettingsView.CategoryName(shown) : page.Settings)}";
            counter.Text = $"{index + 1} of {pages.Count}";
            back.IsEnabled = index > 0;
            next.Content = index == pages.Count - 1 ? "Start Watching" : "Next";
        }
        back.Click += (_, _) => { if (index > 0) { index--; Show(); } };
        next.Click += (_, _) =>
        {
            if (index < pages.Count - 1) { index++; Show(); }
            else Sheets.Close(true);
        };
        skip.Click += (_, _) => Sheets.Close(false);
        open.Click += (_, _) =>
        {
            if (!Enum.TryParse<Settings.SettingsCategory>(pages[index].Settings, out var category)) return;
            Sheets.Close(true);
            SettingsPageRequested?.Invoke(category);
        };
        var panel = new StackPanel
        {
            Spacing = 14,
            Width = 480,
            Children =
            {
                tile, title, text, open,
                new DockPanel
                {
                    Margin = new Thickness(0, 10, 0, 0),
                    Children =
                    {
                        new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { back, next } }.Also(p => DockPanel.SetDock(p, Dock.Right)),
                        new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { skip, counter } },
                    },
                },
            },
        };
        Show();
        _ = ShowGuideAsync(panel, closed);
    }

    private async Task ShowGuideAsync(Control panel, Action<bool>? closed)
    {
        var finished = await Sheets.ShowAsync(panel);
        closed?.Invoke(finished);
    }

    /// <summary>Lists the keyboard shortcuts, as the Mac app's Keyboard Shortcuts sheet.</summary>
    public void ShowShortcuts()
    {
        var rows = new (string Keys, string Action)[]
        {
            ("Ctrl+F", "Search the library"), ("F9", "Show or hide the sidebar"), ("Alt+Left, Esc", "Back from a title"),
            ("Ctrl+,", "Settings"), ("F1", "Tarven Tour"), ("F11", "Full screen"), ("Ctrl+Q", "Quit"),
            ("Space", "Play or pause"), ("Left / Right", "Seek back or forward"), ("M", "Mute"), ("F", "Full screen in the player"),
            ("P / N", "Previous or next episode"), ("Esc", "Leave full screen, then close the player"),
        };
        var list = new StackPanel { Spacing = 6, Width = 440 };
        list.Children.Add(new TextBlock { Text = "Keyboard Shortcuts", FontSize = 18, FontWeight = FontWeight.Bold, Margin = new Thickness(0, 0, 0, 6) });
        foreach (var (keys, action) in rows)
        {
            list.Children.Add(new DockPanel
            {
                Children =
                {
                    new TextBlock { Text = keys, FontWeight = FontWeight.SemiBold, Width = 140 }.Also(t => DockPanel.SetDock(t, Dock.Left)),
                    new TextBlock { Text = action, Classes = { "subdued" } },
                },
            });
        }
        var done = new Button { Content = "Done", Classes = { "primary" }, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 10, 0, 0), IsDefault = true };
        done.Click += (_, _) => Sheets.Close(true);
        list.Children.Add(done);
        _ = Sheets.ShowAsync(list);
    }

    /// <summary>Raised when a page asks to play a title; the window opens the player.</summary>
    public event Action<CatalogItemSummary, bool>? PlayRequested;

    public event Action<IReadOnlyList<CatalogItemSummary>, CatalogItemSummary, bool>? PlayCollectionRequested;

    public void Play(CatalogItemSummary item, bool fromLastPosition) => PlayRequested?.Invoke(item, fromLastPosition);

    public void PlayCollection(IReadOnlyList<CatalogItemSummary> playlist, CatalogItemSummary target, bool fromLastPosition) =>
        PlayCollectionRequested?.Invoke(playlist, target, fromLastPosition);

    /// <summary>The window that hosts offline downloads for the library.</summary>
    public MainWindow? HostWindow { get; set; }

    public Task ShowWrappedAsync(int year, int? month = null) =>
        context is null ? Task.CompletedTask : Sheets.ShowAsync(new WrappedSheet(context, Sheets, year, month), fullWindow: true);

    public Tarven.Linux.Core.Playback.OfflineDownloads? Downloads => HostWindow?.Downloads;

    public void Download(CatalogItemSummary item) => HostWindow?.Download(item);

    public void DownloadAll(IReadOnlyList<CatalogItemSummary> items) => HostWindow?.DownloadAll(items);

    public void PlayOffline(Tarven.Linux.Core.Playback.OfflineTitle title) => HostWindow?.PlayOffline(title);

    public void EditCollection(CollectionSummary? collection, CatalogItemSummary? preselected) =>
        EditCollection(collection, preselected, null);

    public void EditCollection(CollectionSummary? collection, CatalogItemSummary? preselected, int? seasonNumber)
    {
        if (context is null) return;
        _ = Sheets.ShowAsync(new CollectionEditorSheet(context, Sheets, collection, preselected, seasonNumber));
    }

    public Task<bool> ConfirmAsync(string title, string message, string confirmLabel, bool destructive) =>
        Sheets.ConfirmAsync(title, message, confirmLabel, destructive);

    public async Task ManageTitleAsync(CatalogItemSummary item, TitleAction action)
    {
        if (session?.Library is not { CanManageMedia: true } library) return;
        var scope = new AdminScope(session, Sheets);
        var changed = action switch
        {
            TitleAction.EditMetadata => await Sheets.ShowAsync(new MetadataEditorSheet(scope, item.Id, Engines)),
            TitleAction.FindMatch => await Sheets.ShowAsync(new MetadataMatchSheet(scope, item.Id, item.Title)),
            _ => await TitleAdmin.RemoveAsync(scope, item),
        };
        if (!changed) return;
        if (action == TitleAction.Remove && details.Count > 0 && details[^1] is DetailPage { Item.Id: var shown } && shown == item.Id) Back();
        await library.RefreshAsync();
    }

    public async Task StartAiTaskAsync(CatalogItemSummary item, int? seasonNumber, AiTaskKind kind)
    {
        if (session?.Library is not { CanManageMedia: true } library || !library.Client.Supports(ServerFeatures.AiTasks)) return;
        var scope = new AdminScope(session, Sheets);
        await Sheets.ShowAsync(new AiTaskStartSheet(scope, item, seasonNumber, kind,
            () => SettingsPageRequested?.Invoke(Settings.SettingsCategory.AiSubtitles)));
    }

    /// <summary>Applies a changed sidebar layout from Settings › Sidebar.</summary>
    public void ReloadSidebar()
    {
        if (context is null) return;
        BuildSidebar(context.Store.Preferences.Sidebar(), context.Store.Client.SupportsWatchlist, context.Store.Client.SupportsWishes, context.Store.WishBadgeCount, context.Store.Client.SupportsPeople);
        ShowCurrentPage();
    }

    /// <summary>Builds the pages again after a display setting changed (poster size, watched titles).</summary>
    public void RebuildPages()
    {
        foreach (var page in pages.Values) page.Rebuild();
        foreach (var page in details) page.Rebuild();
    }

    /// <summary>The tour shown over the library, if one runs.</summary>
    internal SpotlightTour? Tour { get; private set; }

    /// <summary>The short library tour after setup, or from Settings › About › Show Tour.</summary>
    public SpotlightTour StartTour(Action finished)
    {
        if (Tour is { } running) return running;
        var stops = new TourStop[]
        {
            new(FirstTitle, "Open a Title", "Click a poster to see its details. Play starts it, and the ••• button has everything else."),
            new(() => SidebarList, "Your Library", "Home, Movies, TV Shows, Collections, your Watchlist, the People in your titles and the family's Wishes. Click any page to open it."),
            new(() => ProfileButton, "Switch Profiles", "Everyone has a profile with their own progress, favorites and watchlist."),
            new(() => SettingsButton, "Settings", "Playback, your profile, the server and About Tarven are here."),
            new(() => null, "Enjoy Watching", "Search anytime with Ctrl+F, and press F11 for full screen. Have fun!"),
        };
        var tour = new SpotlightTour(stops, () =>
        {
            Tour = null;
            finished();
        });
        Tour = tour;
        ((Panel)Content!).Children.Add(tour);
        return tour;
    }

    /// <summary>The first title card that is on screen, for the tour.</summary>
    private Button? FirstTitle() => PageHost.GetVisualDescendants().OfType<Button>()
        // A title card, not another button styled as a card (audit Linux W3).
        .FirstOrDefault(button => button.Classes.Contains("titleCard") && button.IsEffectivelyVisible
            && button.TranslatePoint(new Point(0, 0), PageHost) is { } at && at.X >= 0 && at.Y >= 0
            && at.X + button.Bounds.Width <= PageHost.Bounds.Width && at.Y + button.Bounds.Height <= PageHost.Bounds.Height);

    public void FindInLibrary()
    {
        if (context is null) return;
        details.Clear();
        // People has its own search, as on the Mac; every other page without one switches to Library.
        if (Destination is not (LibraryDestination.Library or LibraryDestination.Movies or LibraryDestination.TvShows or LibraryDestination.RecentlyAdded or LibraryDestination.People))
            Destination = LibraryDestination.Library;
        ShowCurrentPage();
        if (CurrentPage is BrowsePage browse) Avalonia.Threading.Dispatcher.UIThread.Post(browse.FocusSearch);
        if (CurrentPage is PeopleBrowsePage people) Avalonia.Threading.Dispatcher.UIThread.Post(people.FocusSearch);
    }

    /// <summary>Whether Settings, the player or another layer covers the library; it then leaves the keys alone.</summary>
    public Func<bool> IsCovered { get; set; } = () => false;

    private void OnWindowKeyDown(object? sender, KeyEventArgs e)
    {
        if (e.Handled || !IsEffectivelyVisible || IsCovered()) return;
        // Only keys meant for the library: focus inside it, or on nothing (the window itself).
        if (e.Source is Visual source && !ReferenceEquals(source, sender) && !this.IsVisualAncestorOf(source)) return;
        OnKeyDown(sender, e);
    }

    private void OnKeyDown(object? sender, KeyEventArgs e)
    {
        if (Sheets.IsShowing) return;
        if (e.Key == Key.F && e.KeyModifiers == KeyModifiers.Control)
        {
            FindInLibrary();
            e.Handled = true;
        }
        else if (e.Key == Key.Oem2 && e.KeyModifiers == KeyModifiers.Control)
        {
            ShowShortcuts();
            e.Handled = true;
        }
        else if ((e.Key == Key.Left && e.KeyModifiers == KeyModifiers.Alt) || (e.Key == Key.Escape && details.Count > 0))
        {
            Back();
            e.Handled = true;
        }
    }

    private void OnSessionChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(AppSession.Library)) AttachLibrary(session?.Library);
        if (e.PropertyName == nameof(AppSession.Profile)) ShowProfile();
    }

    private void AttachLibrary(LibraryStore? store)
    {
        stopSecurityAlerts?.Invoke();
        stopSecurityAlerts = null;
        StartDeviceRequests(store);
        // The owner hears about devices that sign in for the first time.
        if (store is not null && session is not null && store.Client.Profile.User.Role == UserRole.Owner
            && session.Capabilities.Contains(ServerFeatures.Security))
        {
            var watcher = new SecurityAlertWatcher(new AdminScope(session, Sheets), SecurityAlerts);
            stopSecurityAlerts = watcher.Dispose;
        }
        if (context?.Store is { } old) old.PropertyChanged -= OnStoreChanged;
        pages.Clear();
        details.Clear();
        context = store is null ? null : new LibraryContext(store, this);
        if (store is not null)
        {
            store.PropertyChanged += OnStoreChanged;
            BuildSidebar(store.Preferences.Sidebar(), store.Client.SupportsWatchlist, store.Client.SupportsWishes, store.WishBadgeCount, store.Client.SupportsPeople);
            RestoreDestination(store);
        }
        ShowCurrentPage();
        UpdateError();
    }

    /// <summary>The owner allows new devices here, comparing the code each one shows ("device-requests-v1").</summary>
    private void StartDeviceRequests(LibraryStore? store)
    {
        stopDeviceRequests?.Invoke();
        stopDeviceRequests = null;
        DeviceApprovalBanner = null;
        if (store is null || session is not { } open || store.Client.Profile.User.Role != UserRole.Owner
            || !open.Capabilities.Contains(ServerFeatures.DeviceRequests)) return;
        var banner = new DeviceApprovalBanner(new AdminScope(open, Sheets), DeviceRequests,
            () => Avalonia.Threading.Dispatcher.UIThread.CheckAccess() && TopLevel.GetTopLevel(this) is Window { IsActive: true }
                && open.Profile?.User.Role == UserRole.Owner);
        DeviceApprovalBanner = banner;
        stopDeviceRequests = banner.Dispose;
    }

    private void OnStoreChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(LibraryStore.Error)) UpdateError();
        if (e.PropertyName is nameof(LibraryStore.WishBadgeCount) or nameof(LibraryStore.WishSummary) && context is { } open)
        {
            BuildSidebar(open.Store.Preferences.Sidebar(), open.Store.Client.SupportsWatchlist, open.Store.Client.SupportsWishes, open.Store.WishBadgeCount, open.Store.Client.SupportsPeople);
        }
    }

    private void UpdateError()
    {
        var message = context?.Store.Error;
        ErrorBanner.IsVisible = message is not null;
        ErrorText.Text = message;
    }

    /// <summary>The start screen preference, or the last page for this server and profile, as on the Mac.</summary>
    private void RestoreDestination(LibraryStore store)
    {
        var prefs = store.Preferences;
        LibraryDestination target = prefs.StartScreen switch
        {
            "home" or "continueWatching" => LibraryDestination.Home,
            "library" => LibraryDestination.Library,
            "movies" => LibraryDestination.Movies,
            "series" => LibraryDestination.TvShows,
            "collections" => LibraryDestination.Collections,
            "watchlist" => store.Client.SupportsWatchlist ? LibraryDestination.Watchlist : LibraryDestination.Library,
            "wishes" => store.Client.SupportsWishes ? LibraryDestination.Wishes : LibraryDestination.Library,
            "recentlyAdded" => LibraryDestination.RecentlyAdded,
            _ => prefs.LastDestination(store.Client.Server.ServerId, store.Client.Profile.User.Id) ?? LibraryDestination.Home,
        };
        if (target == LibraryDestination.Watchlist && !store.Client.SupportsWatchlist) target = LibraryDestination.Home;
        if (target == LibraryDestination.Wishes && !store.Client.SupportsWishes) target = LibraryDestination.Home;
        if (target == LibraryDestination.People && !store.Client.SupportsPeople) target = LibraryDestination.Home;
        restoring = true;
        Destination = SidebarItems.Any(item => item.Destination == target) ? target : SidebarItems.Count > 0 ? SidebarItems[0].Destination : LibraryDestination.Library;
        restoring = false;
    }

    private void BuildSidebar(SidebarLayout layout, bool supportsWatchlist, bool supportsWishes = false, int wishBadgeCount = 0, bool supportsPeople = false)
    {
        var selected = SidebarList.SelectedItem as SidebarItem;
        restoring = true;
        SidebarList.ItemsSource = layout.VisibleItems(supportsWatchlist, supportsWishes, supportsPeople)
            .Select(destination => new SidebarItem(
                destination,
                destination.Title(),
                Icon(destination),
                destination == LibraryDestination.Wishes ? wishBadgeCount : 0))
            .ToList();
        SidebarList.SelectedItem = SidebarItems.FirstOrDefault(item => item.Destination == selected?.Destination) ?? (SidebarItems.Count > 0 ? SidebarItems[0] : null);
        restoring = false;
    }

    private void Push(LibraryPageBase page)
    {
        details.Add(page);
        ShowCurrentPage();
    }

    private void ShowCurrentPage()
    {
        if (context is null)
        {
            PageHost.Content = new TextBlock
            {
                Text = "Loading your library…",
                Classes = { "subdued" },
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
            };
            return;
        }
        var page = details.Count > 0 ? details[^1] : PageFor(Destination);
        page.SidebarOverlap = sidebarVisible ? sidebarWidth : 0;
        if (ReferenceEquals(PageHost.Content, page)) return;
        PageHost.Content = page;
        Motion.Appear(page, rise: 8);
    }

    private LibraryPageBase PageFor(LibraryDestination destination)
    {
        if (pages.TryGetValue(destination, out var existing)) return existing;
        LibraryPageBase page = destination switch
        {
            LibraryDestination.Home => new HomePage(context!),
            LibraryDestination.Library => new BrowsePage(context!, BrowseSection.Library),
            LibraryDestination.Movies => new BrowsePage(context!, BrowseSection.Movies),
            LibraryDestination.TvShows => new BrowsePage(context!, BrowseSection.TvShows),
            LibraryDestination.RecentlyAdded => new BrowsePage(context!, BrowseSection.RecentlyAdded),
            LibraryDestination.Collections => new CollectionsPage(context!),
            LibraryDestination.Watchlist => new WatchlistPage(context!),
            LibraryDestination.Wishes => new WishesPage(context!),
            LibraryDestination.People => new PeopleBrowsePage(context!),
            LibraryDestination.History => new HistoryPage(context!),
            LibraryDestination.Downloads => new DownloadsPage(context!),
            _ => new StatisticsPage(context!),
        };
        page.Rebuild();
        pages[destination] = page;
        return page;
    }

    private void ShowProfile()
    {
        ProfileFooter.Children.Clear();
        if (session?.Profile is { } profile)
        {
            ProfileFooter.Children.Add(new ProfileAvatar(profile.User, 30));
            ProfileFooter.Children.Add(new TextBlock { Text = ProfileVisuals.ShownName(profile.User), FontWeight = FontWeight.SemiBold, VerticalAlignment = VerticalAlignment.Center });
            AutomationProperties.SetName(ProfileButton, $"Switch Profile, {ProfileVisuals.ShownName(profile.User)}");
        }
        else
        {
            ProfileFooter.Children.Add(ConnectionLabel);
        }
    }

    private void UpdateSidebarLayout()
    {
        Sidebar.IsVisible = sidebarVisible;
        // The toggle sits at the sidebar's top right, or at the window's edge while it is hidden.
        SidebarToggle.Margin = new Thickness(sidebarVisible ? sidebarWidth - 46 : Math.Max(12, leadingInset + 4), 10, 0, 0);
        var label = sidebarVisible ? "Hide Sidebar" : "Show Sidebar";
        AutomationProperties.SetName(SidebarToggle, label);
        ToolTip.SetTip(SidebarToggle, $"{label} (F9)");
        if (CurrentPage is { } page) page.SidebarOverlap = sidebarVisible ? sidebarWidth : 0;
    }

    internal static Geometry? Icon(LibraryDestination destination) => Icon("Icon" + destination);

    private static Geometry? Icon(string key) => Application.Current?.FindResource(key) as Geometry;
}
