using Tarven.Contracts;
using Tarven.Linux.Controls;
using Tarven.Linux.Core;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Connection;
using Tarven.Linux.Core.Flow;
using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Platform;
using Tarven.Linux.Core.Hosting;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Core.Settings;
using Tarven.Linux.Core.Updates;
using Tarven.Linux.Library;
using Tarven.Linux.Management;
using Tarven.Linux.Views;
using Avalonia.Threading;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using static Tarven.Linux.Settings.SettingsRows;

namespace Tarven.Linux.Settings;

/// <summary>
/// The pages of Settings, in the Mac app's order: personal ones for every profile, then the
/// server's. Each says in one sentence what it is for; nothing hides behind an "Advanced"
/// disclosure (owner, 30.11.2026).
/// </summary>
public enum SettingsCategory
{
    General,
    Home,
    Sidebar,
    Activity,
    Playback,
    SubtitlesAndIntros,
    Downloads,
    Profile,
    Updates,
    About,
    Server,
    Library,
    Maintenance,
    Backups,
    Move,
    Network,
    Power,
    ProfilesAndDevices,
    Security,
    ServerUpdates,
    Performance,
    Diagnostics,
}

/// <summary>
/// Tarven's settings, shown inside the main window over the library (not in a window of its
/// own): a list of categories with a search field and the chosen category beside it. Done, Esc or
/// Ctrl+W return to the library. Library and Metadata appear for owners and administrators,
/// Server and Power only for the owner, whose requests alone the server accepts there.
/// </summary>
public sealed class SettingsView : UserControl
{
    private static readonly Dictionary<SettingsCategory, string[]> Keywords = new()
    {
        [SettingsCategory.General] = ["start", "screen", "poster", "size", "watched", "motion", "rest", "sleep", "appearance", "wish", "wishes", "notification", "notifications"],
        [SettingsCategory.Home] = ["home", "rows", "continue watching", "months", "because", "genres", "favorites"],
        [SettingsCategory.Sidebar] = ["sidebar", "order", "pages", "hide", "show", "reset"],
        [SettingsCategory.Activity] = ["history", "statistics", "watch time", "streak", "year"],
        [SettingsCategory.Playback] = ["resume", "next", "episode", "up next", "sleep", "sleep timer", "good night", "night", "rate", "speed", "volume", "seek", "skip", "back", "forward", "time left", "full screen", "controls", "hours", "cinema", "streaming"],
        [SettingsCategory.SubtitlesAndIntros] = ["audio", "subtitle", "language", "track", "color", "edge", "position", "intro", "credits", "speech", "translation", "ai", "helper", "model", "this computer"],
        [SettingsCategory.Downloads] = ["download", "offline", "quality", "remove watched"],
        [SettingsCategory.Profile] = ["profile", "pin", "lock", "switch", "name", "picture", "photo"],
        [SettingsCategory.Updates] = ["update", "version", "release", "beta"],
        [SettingsCategory.About] = ["about", "version", "build", "license", "legal", "copyright", "github", "what's new", "changes", "introduction", "tour", "assistant", "getting started"],
        [SettingsCategory.Server] = ["server", "health", "restart", "limits", "conversion", "address", "fingerprint", "connection", "disconnect"],
        [SettingsCategory.Library] = ["storage", "location", "folder", "scan", "import", "health", "duplicate", "offline", "reset", "monitor"],
        [SettingsCategory.Maintenance] = ["tmdb", "metadata", "artwork", "match", "review", "enrich", "token", "maintenance", "scrub", "preview", "file watch"],
        [SettingsCategory.Backups] = ["backup", "restore", "encrypted"],
        [SettingsCategory.Move] = ["move", "moving", "new computer"],
        [SettingsCategory.Network] = ["network", "port", "certificate", "remote", "tailscale"],
        [SettingsCategory.Power] = ["power", "sleep", "shut down", "turn off", "wake", "lan", "unused", "idle", "awake", "energy", "keep running", "login"],
        [SettingsCategory.ProfilesAndDevices] = ["profiles", "device", "pair", "code", "apple tv", "browser", "revoke"],
        [SettingsCategory.Security] = ["security", "log", "blocked", "sign-in"],
        [SettingsCategory.ServerUpdates] = ["server update", "version"],
        [SettingsCategory.Performance] = ["performance", "slow", "queries", "requests"],
        [SettingsCategory.Diagnostics] = ["diagnostics", "report", "logs", "events", "details"],
    };

    /// <summary>One sentence at the top of each page: what it is for.</summary>
    public static string CategorySummary(SettingsCategory category) => category switch
    {
        SettingsCategory.General => "How Tarven looks, starts and behaves on this computer.",
        SettingsCategory.Home => "Which rows Home shows and in which order.",
        SettingsCategory.Sidebar => "Which places the sidebar shows and in which order.",
        SettingsCategory.Activity => "Your watch history and statistics.",
        SettingsCategory.Playback => "How titles start, continue, sound and finish on this computer.",
        SettingsCategory.SubtitlesAndIntros => "Subtitle languages and look, skipping intros, and writing, translating and finding intros on the server, in the background while nobody watches.",
        SettingsCategory.Downloads => "Titles downloaded to this computer to watch without the server.",
        SettingsCategory.Profile => "Your name, picture and PIN, and switching profiles.",
        SettingsCategory.Updates => "Updates of Tarven for Linux.",
        SettingsCategory.About => "Version, the tour, source code and legal notes.",
        SettingsCategory.Server => "The server's state, name and limits, restarting it, and this computer's connection.",
        SettingsCategory.Library => "The folders Tarven reads your movies and shows from.",
        SettingsCategory.Maintenance => "Scans, movie and TV info, matches, previews and the file watch.",
        SettingsCategory.Backups => "Automatic and encrypted backups of the server's data, and restoring them.",
        SettingsCategory.Move => "Takes this server with everything in it to another computer.",
        SettingsCategory.Network => "Where the server can be reached at home and from outside.",
        SettingsCategory.Power => "Sleep, turning off and waking the server.",
        SettingsCategory.ProfilesAndDevices => "Who watches, what they may see, and the devices signed in.",
        SettingsCategory.Security => "New sign-ins, blocked devices and the security log.",
        SettingsCategory.ServerUpdates => "Which version the server runs, and updating it.",
        SettingsCategory.Performance => "How quickly the server answers, and its slowest requests and queries.",
        SettingsCategory.Diagnostics => "What the server runs on, its event log, and a report for troubleshooting.",
        _ => "",
    };

    /// <summary>The server's pages follow the personal ones under a heading.</summary>
    public static bool IsServerPage(SettingsCategory category) => category >= SettingsCategory.Server;

    private readonly AppSession session;
    private readonly AppServices services;
    private readonly LibraryShell? shell;
    private readonly ListBox categories = new() { Classes = { "sidebar" } };
    private readonly ScrollViewer content = new() { HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
    private readonly SheetHost sheets = new();
    private System.Action? detachUpdater;

    public Func<Task<bool>>? InstallUpdate { get; set; }

    /// <summary>The window's AI helper, for Settings › Advanced › AI Helper.</summary>
    public Core.AiHelper.AiHelperHost? AiHelper
    {
        get => aiHelper;
        set
        {
            aiHelper = value;
            if (Category == SettingsCategory.SubtitlesAndIntros) ShowSelected();
        }
    }

    private Core.AiHelper.AiHelperHost? aiHelper;

    public System.Action? QuitAfterUpdate { get; set; }

    /// <summary>Starts the installed version and quits this one.</summary>
    public System.Action? RestartAfterUpdate { get; set; }

    private readonly TextBox search = new TextBox { PlaceholderText = "Search settings…", Margin = new Thickness(12, 0, 12, 10) }.WithGlass();

    public SettingsView(AppSession session, LibraryShell? shell, AppServices services, SettingsCategory category = SettingsCategory.General)
    {
        this.session = session;
        this.shell = shell;
        this.services = services;
        Background = Application.Current?.FindResource("TarvenCanvasBrush") as IBrush;
        Focusable = true;
        AutomationProperties.SetName(search, "Search Settings");
        search.TextChanged += (_, _) => FillCategories();
        categories.SelectionChanged += (_, _) => ShowSelected();
        KeyBindings.Add(new KeyBinding { Gesture = new KeyGesture(Key.W, KeyModifiers.Control), Command = new RelayCommand(Close) });
        var done = new Button { Content = "Done", Classes = { "chip" }, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 14, 12, 0) };
        AutomationProperties.SetName(done, "Done");
        ToolTip.SetTip(done, "Back to the library (Esc)");
        done.Click += (_, _) => Close();
        KeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape && !sheets.IsShowing) Close();
        };
        var navigation = new Grid
        {
            Width = 230,
            HorizontalAlignment = HorizontalAlignment.Left,
            Background = new SolidColorBrush(Color.Parse("#1B1E21")),
            Children =
            {
                new DockPanel
                {
                    Children =
                    {
                        new StackPanel { Margin = new Thickness(0, 58, 0, 0), Children = { search } }.Also(p => DockPanel.SetDock(p, Dock.Top)),
                        categories,
                    },
                },
                done,
            },
        };
        Content = new Panel
        {
            Children =
            {
                new DockPanel { Children = { navigation.Also(n => DockPanel.SetDock(n, Dock.Left)), content } },
                sheets,
            },
        };
        FillCategories();
        Category = category;
    }

    /// <summary>Raised when Settings closes and the library shows again.</summary>
    public event EventHandler? Closed;

    /// <summary>Settings › About › Show Introduction.</summary>
    public event Action? IntroductionRequested;

    /// <summary>Settings › About › Show Tour.</summary>
    public event Action? TourRequested;

    /// <summary>Tarven Test only: Settings › About › Reset App Data, after the person confirmed it.</summary>
    public event Action? ResetRequested;

    private bool closed;

    /// <summary>Returns to the library.</summary>
    public void Close()
    {
        if (closed) return;
        closed = true;
        detachUpdater?.Invoke();
        Closed?.Invoke(this, EventArgs.Empty);
    }

    public SettingsCategory Category
    {
        get => (categories.SelectedItem as ListBoxItem)?.Tag is SettingsCategory current ? current : SettingsCategory.General;
        set => categories.SelectedItem = categories.Items.OfType<ListBoxItem>().FirstOrDefault(item => item.Tag is SettingsCategory tagged && tagged == value);
    }

    internal Control? Page => CurrentPage ?? content.Content as Control;

    /// <summary>The panel the open category's sections are in.</summary>
    private StackPanel? CurrentPage => (content.Content as Grid)?.Children.OfType<StackPanel>().FirstOrDefault();

    internal SheetHost Sheets => sheets;

    internal IReadOnlyList<SettingsCategory> VisibleCategories => [.. categories.Items.OfType<ListBoxItem>().Where(item => item.Tag is SettingsCategory).Select(item => (SettingsCategory)item.Tag!)];

    public static string CategoryName(SettingsCategory category) => category switch
    {
        SettingsCategory.SubtitlesAndIntros => "Subtitles & Intros",
        SettingsCategory.Library => "Storage Locations",
        SettingsCategory.Maintenance => "Library Maintenance",
        SettingsCategory.Move => "Move to a New Server",
        SettingsCategory.Network => "Network & Remote Access",
        SettingsCategory.ProfilesAndDevices => "Profiles and Devices",
        SettingsCategory.ServerUpdates => "Server Updates",
        _ => category.ToString(),
    };

    /// <summary>The Mac's symbols for the categories, drawn with Tarven's own icons.</summary>
    public static string CategoryIcon(SettingsCategory category) => category switch
    {
        SettingsCategory.General => "IconSettings",
        SettingsCategory.Sidebar => "IconSidebar",
        SettingsCategory.Activity => "IconStatistics",
        SettingsCategory.Playback => "IconPlay",
        SettingsCategory.Home => "IconHome",
        SettingsCategory.SubtitlesAndIntros => "IconSubtitles",
        SettingsCategory.Downloads => "IconDownloads",
        SettingsCategory.Profile => "IconPerson",
        SettingsCategory.Library => "IconFolder",
        SettingsCategory.Maintenance => "IconLibrary",
        SettingsCategory.Backups => "IconHistory",
        SettingsCategory.Move => "IconArrowRight",
        SettingsCategory.Network => "IconNetwork",
        SettingsCategory.ProfilesAndDevices => "IconPeople",
        SettingsCategory.Security => "IconLock",
        SettingsCategory.Server => "IconServer",
        SettingsCategory.ServerUpdates => "IconDownload",
        SettingsCategory.Performance => "IconSpeed",
        SettingsCategory.Diagnostics => "IconNote",
        SettingsCategory.Power => "IconSleep",
        SettingsCategory.Updates => "IconDownload",
        SettingsCategory.About => "IconTarven",
        _ => "IconSliders",
    };

    /// <summary>The categories whose name or keywords contain the search text.</summary>
    public static IReadOnlyList<SettingsCategory> Matching(string? text)
    {
        var query = (text ?? "").Trim();
        return [.. Enum.GetValues<SettingsCategory>().Where(category => query.Length == 0
            || CategoryName(category).Contains(query, StringComparison.CurrentCultureIgnoreCase)
            || CategorySummary(category).Contains(query, StringComparison.CurrentCultureIgnoreCase)
            || Keywords[category].Any(keyword => keyword.Contains(query, StringComparison.CurrentCultureIgnoreCase)))];
    }

    private void FillCategories()
    {
        var selected = Category;
        categories.Items.Clear();
        var headed = false;
        foreach (var category in Matching(search.Text).Where(IsAvailable))
        {
            if (IsServerPage(category) && !headed)
            {
                headed = true;
                categories.Items.Add(new ListBoxItem
                {
                    IsEnabled = false,
                    Focusable = false,
                    Margin = new Thickness(0, 10, 0, 0),
                    Content = new TextBlock { Text = "SERVER", FontSize = 11, FontWeight = FontWeight.SemiBold, Classes = { "subdued" } },
                });
            }
            var item = new ListBoxItem
            {
                Tag = category,
                Content = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Spacing = 11,
                    Children =
                    {
                        new PathIcon { Data = Application.Current?.FindResource(CategoryIcon(category)) as Geometry, Width = 16, Height = 16, VerticalAlignment = VerticalAlignment.Center },
                        new TextBlock { Text = CategoryName(category), VerticalAlignment = VerticalAlignment.Center },
                    },
                },
            };
            AutomationProperties.SetName(item, CategoryName(category));
            categories.Items.Add(item);
        }
        Category = selected;
        if (categories.SelectedItem is null && categories.Items.OfType<ListBoxItem>().FirstOrDefault(item => item.Tag is SettingsCategory) is { } first) categories.SelectedItem = first;
    }

    private void ShowSelected()
    {
        detachUpdater?.Invoke();
        detachUpdater = null;
        if (categories.SelectedItem is not ListBoxItem { Tag: SettingsCategory category }) return;
        // Every page has the same reading width: up to 720 points from the left, narrower only when
        // the window is. Sized to its content, each page had another width (audit Linux D2).
        var page = new StackPanel { Spacing = 22, HorizontalAlignment = HorizontalAlignment.Stretch };
        page.Children.Add(PageTitle(CategoryName(category)));
        page.Children.Add(new TextBlock { Text = CategorySummary(category), Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, -12, 0, 0) });
        switch (category)
        {
            case SettingsCategory.General: General(page); break;
            case SettingsCategory.Home: HomeRows(page); break;
            case SettingsCategory.Sidebar: Sidebar(page); break;
            case SettingsCategory.Activity: Activity(page); break;
            case SettingsCategory.Playback: Playback(page, PlaybackPart.Playback); break;
            case SettingsCategory.SubtitlesAndIntros:
                Playback(page, PlaybackPart.Subtitles);
                if (Owner) page.Children.Add(new ServerPage(Admin(), part: ServerPart.Subtitles));
                // The server may use this PC for its AI subtitles ("ai-helper-v1").
                if (AiHelper is { } helper && session.Capabilities.Contains(ServerFeatures.AiHelper)) page.Children.Add(AiHelperSection.Build(helper));
                break;
            case SettingsCategory.Downloads: Playback(page, PlaybackPart.Downloads); break;
            case SettingsCategory.Profile: Profiles(page); break;
            case SettingsCategory.Updates: Updates(page); break;
            case SettingsCategory.About: About(page); break;
            case SettingsCategory.Server:
                page.Children.Add(new ServerPage(Admin()));
                Connection(page);
                break;
            case SettingsCategory.Library: page.Children.Add(new LibraryPage(Admin(), Prefs, Refresh)); break;
            case SettingsCategory.Maintenance:
                page.Children.Add(new MetadataPage(Admin()));
                if (Owner) page.Children.Add(new ServerPage(Admin(), part: ServerPart.Maintenance));
                break;
            case SettingsCategory.Backups: page.Children.Add(new ServerPage(Admin(), part: ServerPart.Backups)); break;
            case SettingsCategory.Move: page.Children.Add(new ServerPage(Admin(), part: ServerPart.Move)); break;
            case SettingsCategory.Network: page.Children.Add(new ServerPage(Admin(), part: ServerPart.Network)); break;
            case SettingsCategory.Power: page.Children.Add(new ServerPage(Admin(), session.Server is { LocallyManaged: true } ? LocalHosting() : null, part: ServerPart.Power)); break;
            case SettingsCategory.ProfilesAndDevices: if (session.Library is not null) page.Children.Add(new PeoplePage(Admin(), withSecurity: false)); break;
            case SettingsCategory.Security: if (session.Library is not null) page.Children.Add(new SecuritySection(Admin())); break;
            case SettingsCategory.ServerUpdates: page.Children.Add(new ServerPage(Admin(), part: ServerPart.Updates)); break;
            case SettingsCategory.Performance: page.Children.Add(new ServerPage(Admin(), part: ServerPart.Performance)); break;
            case SettingsCategory.Diagnostics: page.Children.Add(new ServerPage(Admin(), part: ServerPart.Diagnostics)); break;
        }
        // Only the page beside the list changes, fading in over 150 ms (owner, 30.11.2026).
        var frame = new Grid
        {
            Margin = new Thickness(36, 58, 36, 40),
            ColumnDefinitions = { new ColumnDefinition(GridLength.Star) { MaxWidth = PageWidth } },
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Children = { page },
        };
        if (content.Content is not null)
        {
            frame.Opacity = 0;
            frame.Transitions = [new Avalonia.Animation.DoubleTransition { Property = OpacityProperty, Duration = TimeSpan.FromMilliseconds(150) }];
            Avalonia.Threading.Dispatcher.UIThread.Post(() => frame.Opacity = 1, Avalonia.Threading.DispatcherPriority.Loaded);
        }
        content.Content = frame;
        content.Offset = default;
    }

    /// <summary>The width of every settings page, as the Mac's settings column.</summary>
    public const double PageWidth = 720;

    private GeneralPreferences Prefs => session.Preferences;

    private AdminScope? admin;

    /// <summary>One management scope per window, so the Server Password prompt opens over this window.</summary>
    private AdminScope Admin() => admin ??= new AdminScope(session, sheets);

    /// <summary>Like the Mac: Library for those who manage storage, Metadata for administrators, Server for the owner.</summary>
    internal bool IsAvailable(SettingsCategory category) => IsAvailable(category, session.Library is null ? null : session.Profile?.User);

    /// <param name="user">The open profile, or null while no library is open.</param>
    public static bool IsAvailable(SettingsCategory category, UserSummary? user)
    {
        var manages = user?.Role is UserRole.Owner or UserRole.Admin;
        var owns = user?.Role == UserRole.Owner;
        return category switch
        {
            SettingsCategory.Library => manages && (owns || user!.AccessMode != ProfileAccessMode.SelectedTitles),
            SettingsCategory.Maintenance or SettingsCategory.ProfilesAndDevices => manages,
            SettingsCategory.Server or SettingsCategory.Power or SettingsCategory.Backups or SettingsCategory.Move or SettingsCategory.Network
                or SettingsCategory.Security or SettingsCategory.ServerUpdates or SettingsCategory.Performance or SettingsCategory.Diagnostics => owns,
            _ => true,
        };
    }

    /// <summary>Raised when the hosting choices change, so the window updates its icon and keep-awake lock.</summary>
    public event Action? HostingChanged;

    /// <summary>The Mac's "When the Server Runs" for the server this computer hosts.</summary>
    private StackPanel LocalHosting()
    {
        var current = HostingSettings.Read(Prefs.Store);
        var hosting = services.HostingSystem;
        DockPanel? login = null;
        StackPanel? section = null;
        var problem = AdminScope.Message();
        async void Save(HostingPreferences updated)
        {
            if (section is not null) section.IsEnabled = false;
            problem.IsVisible = false;
            try
            {
                updated = updated with { StartAtSignIn = updated.KeepRunning && updated.StartAtSignIn };
                if (hosting is not null && (updated.KeepRunning != current.KeepRunning || updated.StartAtSignIn != current.StartAtSignIn))
                    await hosting.ConfigureBackgroundAsync(updated.KeepRunning, updated.StartAtSignIn);
                current = updated;
                HostingSettings.Write(Prefs.Store, current);
            }
            catch (Exception failure) when (failure is IOException or UnauthorizedAccessException or InvalidOperationException or Tmds.DBus.Protocol.DBusExceptionBase)
            {
                problem.Text = failure.Message;
                problem.IsVisible = true;
                // Rebuild from saved values after a denied desktop permission request.
                ShowSelected();
                if (CurrentPage is { } page)
                {
                    var failureMessage = AdminScope.Message();
                    failureMessage.Text = failure.Message;
                    failureMessage.IsVisible = true;
                    page.Children.Add(failureMessage);
                }
                return;
            }
            finally
            {
                if (section is not null) section.IsEnabled = true;
            }
            if (login is not null)
            {
                login.IsEnabled = current.KeepRunning;
                if (!current.KeepRunning && login.Children.OfType<ToggleSwitch>().FirstOrDefault() is { IsChecked: true } toggle) toggle.IsChecked = false;
            }
            HostingChanged?.Invoke();
        }
        login = Toggle("Start Automatically When You Log In", "Tarven starts in the background and keeps the server running.", current.StartAtSignIn, value => Save(current with { StartAtSignIn = value }));
        login.IsEnabled = current.KeepRunning;
        var rows = new List<Control>
        {
            Choice("Run the Server", null, [(false, "Only while Tarven is open"), (true, "Also when Tarven is closed")], current.KeepRunning,
                value => Save(current with { KeepRunning = value })),
            login,
            Toggle("Keep This PC Awake While the Server Runs", null, current.KeepAwake, value => Save(current with { KeepAwake = value })),
        };
        var notes = new StackPanel { Spacing = 6, Margin = new Thickness(16, 8) };
        notes.Children.Add(AdminScope.Note("The server can't be reached while this PC is asleep or turned off. Open Tarven from the application launcher to return to its window. A notification-area icon is also shown where the desktop supports it."));
        if (HostingSettings.FirewallHint(session.Server!.Address.Port) is { } hint) notes.Children.Add(new SelectableTextBlock { Text = hint, Classes = { "subdued" }, FontSize = 12, TextWrapping = TextWrapping.Wrap });
        rows.Add(notes);
        rows.Add(problem);
        return section = Section("When the Server Runs", [.. rows]);
    }

    private void General(StackPanel page)
    {
        var prefs = Prefs;
        page.Children.Add(Section("Library",
            Choice("Default Start Screen", "The page Tarven opens with.",
                [("lastScreen", "Last Screen Used"), ("home", "Home"), ("library", "Library"), ("movies", "Movies"), ("series", "TV Shows"), ("collections", "Collections"), ("watchlist", "Watchlist"), ("recentlyAdded", "Recently Added")],
                prefs.StartScreen, value => prefs.StartScreen = value),
            Choice("Poster Size", null, [(PosterSize.Compact, "Compact"), (PosterSize.Standard, "Standard"), (PosterSize.Large, "Large")],
                prefs.PosterSize, value => { prefs.PosterSize = value; Refresh(); }),
            Toggle("Show Watched Titles in Rows", "Rows on Home also list titles you finished.", prefs.ShowWatchedInRows, value => { prefs.ShowWatchedInRows = value; Refresh(); })));
        page.Children.Add(Section("Motion and Appearance",
            Toggle("Reduce Motion", "Fewer animations when pages change.", prefs.ReduceMotion, value => prefs.ReduceMotion = value),
            Value("Appearance", "Dark Cinema")));
        var minutes = Choice("Rest After", null, [.. GeneralPreferences.RestMinuteChoices.Select(m => (m, $"{m} Minutes"))], prefs.RestMinutes, value => prefs.RestMinutes = value);
        minutes.IsEnabled = prefs.RestsWhenUnused;
        page.Children.Add(Section("Server",
            Toggle("Let the Server Rest When Unused",
                "When nothing plays and nobody uses Tarven, it lets go of a server on another computer that has power saving on.",
                prefs.RestsWhenUnused, value => { prefs.RestsWhenUnused = value; minutes.IsEnabled = value; }),
            minutes));
        if (shell?.Client?.SupportsWishes == true)
        {
            page.Children.Add(Section("Notifications",
                Toggle("Family Wish Notifications",
                    "Show desktop notifications when someone sends a wish or a wish is added to the library.",
                    prefs.WishNotificationsEnabled, value => prefs.WishNotificationsEnabled = value)));
        }
    }

    /// <summary>Settings › General › Home: which rows Home shows, their order, and Continue Watching's cleanup.</summary>
    private void HomeRows(StackPanel page)
    {
        var prefs = Prefs;
        var layout = prefs.HomeRows();
        var order = layout.Order.ToList();
        var rows = new List<Control>();
        void SaveHome(IReadOnlyList<HomeShelf> newOrder, IReadOnlySet<HomeShelf> hidden)
        {
            prefs.SaveHomeRows(new HomeRowsLayout(newOrder, hidden));
            Refresh();
            ShowSelected();
        }
        for (var index = 0; index < order.Count; index++)
        {
            var homeRow = order[index];
            var position = index;
            var title = HomeRowsLayout.Title(homeRow);
            var up = new Button { Content = "↑", IsEnabled = position > 0, Classes = { "cardAction" } };
            AutomationProperties.SetName(up, $"Move {title} Up");
            up.Click += (_, _) => SaveHome(MoveRow(order, position, position - 1), layout.Hidden);
            var down = new Button { Content = "↓", IsEnabled = position < order.Count - 1, Classes = { "cardAction" } };
            AutomationProperties.SetName(down, $"Move {title} Down");
            down.Click += (_, _) => SaveHome(MoveRow(order, position, position + 1), layout.Hidden);
            var show = new ToggleSwitch { IsChecked = !layout.Hidden.Contains(homeRow), OnContent = "", OffContent = "" };
            AutomationProperties.SetName(show, "Show " + title + " on Home");
            show.IsCheckedChanged += (_, _) =>
            {
                var hidden = new HashSet<HomeShelf>(layout.Hidden);
                if (show.IsChecked == true) hidden.Remove(homeRow);
                else hidden.Add(homeRow);
                SaveHome(order, hidden);
            };
            rows.Add(new DockPanel
            {
                Margin = new Thickness(16, 6),
                Children =
                {
                    new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, Children = { up, down, show } }.Also(p => DockPanel.SetDock(p, Dock.Right)),
                    new TextBlock { Text = title, VerticalAlignment = VerticalAlignment.Center },
                },
            });
        }
        rows.Add(Choice("Remove from Continue Watching After", "A title nobody played for this long leaves the row. Its progress stays, and it comes back when you play it.",
            [.. HomeRowsLayout.ContinueWatchingMonthChoices.Select(months => (months, months switch { 0 => "Never", 1 => "1 Month", _ => $"{months} Months" }))],
            prefs.ContinueWatchingMonths, value => { prefs.ContinueWatchingMonths = value; Refresh(); }));
        page.Children.Add(Section("Home", [.. rows]));
        page.Children.Add(Action("Reset Home to Defaults", () =>
        {
            prefs.ResetHomeRows();
            Refresh();
            ShowSelected();
        }));
    }

    /// <summary>The order with the row at <paramref name="from"/> moved to <paramref name="to"/>.</summary>
    internal static List<HomeShelf> MoveRow(IReadOnlyList<HomeShelf> order, int from, int to)
    {
        var list = order.ToList();
        if (from < 0 || from >= list.Count || to < 0 || to >= list.Count) return list;
        var row = list[from];
        list.RemoveAt(from);
        list.Insert(to, row);
        return list;
    }

    private void Sidebar(StackPanel page)
    {
        var prefs = Prefs;
        var layout = prefs.Sidebar();
        // The start page is chosen once, under General › Default Start Screen.
        var rows = new List<Control>();
        var order = layout.Order.ToList();
        var pageRows = new List<Control>();
        for (var index = 0; index < order.Count; index++)
        {
            var destination = order[index];
            var position = index;
            var visible = !layout.Hidden.Contains(destination);
            // Drag the handle to move a page; with the keyboard, Alt+Up and Alt+Down move it.
            var handle = new Border
            {
                Width = 24,
                Background = Brushes.Transparent,
                Cursor = new Cursor(StandardCursorType.SizeNorthSouth),
                Focusable = true,
                Child = new TextBlock { Text = "≡", FontSize = 20, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, Classes = { "subdued" } },
            };
            ToolTip.SetTip(handle, "Drag to move");
            AutomationProperties.SetName(handle, "Move " + destination.Title() + " (drag, or Alt+Up and Alt+Down)");
            handle.KeyDown += (_, e) =>
            {
                if (e.KeyModifiers != KeyModifiers.Alt || e.Key is not (Key.Up or Key.Down)) return;
                e.Handled = true;
                SaveSidebar(MoveTo(order, position, position + (e.Key == Key.Up ? -1 : 1)), layout.Hidden);
            };
            var show = new ToggleSwitch { IsChecked = visible, OnContent = "", OffContent = "" };
            AutomationProperties.SetName(show, "Show " + destination.Title());
            show.IsCheckedChanged += (_, _) =>
            {
                var hidden = new HashSet<LibraryDestination>(layout.Hidden);
                if (show.IsChecked == true) hidden.Remove(destination);
                else hidden.Add(destination);
                // At least one page stays in the sidebar.
                if (order.All(hidden.Contains))
                {
                    show.IsChecked = true;
                    return;
                }
                SaveSidebar(order, hidden);
            };
            var row = new DockPanel
            {
                Margin = new Thickness(16, 6),
                Children =
                {
                    show.Also(p => DockPanel.SetDock(p, Dock.Right)),
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Spacing = 12,
                        Children =
                        {
                            handle,
                            new PathIcon { Data = Application.Current?.FindResource("Icon" + destination) as Geometry, Width = 18, Height = 18, Foreground = Application.Current?.FindResource("TarvenAccentBrush") as IBrush },
                            new TextBlock { Text = destination.Title(), VerticalAlignment = VerticalAlignment.Center },
                        },
                    },
                },
            };
            pageRows.Add(row);
            rows.Add(row);
            Point? start = null;
            var target = position;
            handle.PointerPressed += (_, e) =>
            {
                if (!e.GetCurrentPoint(handle).Properties.IsLeftButtonPressed) return;
                start = e.GetPosition(page);
                target = position;
                e.Pointer.Capture(handle);
                row.ZIndex = 1;
                row.Opacity = 0.8;
                e.Handled = true;
            };
            handle.PointerMoved += (_, e) =>
            {
                if (start is not { } from) return;
                var offset = e.GetPosition(page).Y - from.Y;
                row.RenderTransform = new TranslateTransform(0, offset);
                target = DropIndex(pageRows, position, offset);
            };
            handle.PointerReleased += (_, e) =>
            {
                if (start is null) return;
                start = null;
                e.Pointer.Capture(null);
                row.RenderTransform = null;
                row.Opacity = 1;
                row.ZIndex = 0;
                if (target != position) SaveSidebar(MoveTo(order, position, target), layout.Hidden);
            };
            handle.PointerCaptureLost += (_, _) =>
            {
                start = null;
                row.RenderTransform = null;
                row.Opacity = 1;
                row.ZIndex = 0;
            };
        }
        page.Children.Add(Section(null, [.. rows]));
        page.Children.Add(Action("Reset Sidebar to Defaults", () =>
        {
            prefs.ResetSidebar();
            shell?.ReloadSidebar();
            ShowSelected();
        }));
    }

    /// <summary>The order with the page at <paramref name="from"/> moved to <paramref name="to"/>; the others keep theirs.</summary>
    internal static List<LibraryDestination> MoveTo(IReadOnlyList<LibraryDestination> order, int from, int to)
    {
        var moved = order.ToList();
        to = Math.Clamp(to, 0, moved.Count - 1);
        if (from < 0 || from >= moved.Count || from == to) return moved;
        var item = moved[from];
        moved.RemoveAt(from);
        moved.Insert(to, item);
        return moved;
    }

    /// <summary>Where a row dragged by <paramref name="offset"/> lands: past each neighbor whose middle it crossed.</summary>
    internal static int DropIndex(IReadOnlyList<Control> rows, int from, double offset)
    {
        var step = rows.Count > 1 ? Math.Max(1, rows[0].Bounds.Height + rows[0].Margin.Top + rows[0].Margin.Bottom) : 1;
        return Math.Clamp(from + (int)Math.Round(offset / step), 0, rows.Count - 1);
    }

    private void SaveSidebar(IReadOnlyList<LibraryDestination> order, IReadOnlySet<LibraryDestination> hidden)
    {
        Prefs.SaveSidebar(new SidebarLayout(order, hidden));
        shell?.ReloadSidebar();
        ShowSelected();
    }

    private void Activity(StackPanel page)
    {
        if (session.Library is not { } library)
        {
            page.Children.Add(new TextBlock { Text = "Open a profile to see its activity.", Classes = { "subdued" } });
            return;
        }
        var prefs = Prefs;
        var statistics = new ToggleButton { Content = "Statistics", Classes = { "chip" }, IsChecked = prefs.ActivityPage == "statistics" };
        var history = new ToggleButton { Content = "History", Classes = { "chip" }, IsChecked = prefs.ActivityPage == "history" };
        statistics.Click += (_, _) => { prefs.ActivityPage = "statistics"; ShowSelected(); };
        history.Click += (_, _) => { prefs.ActivityPage = "history"; ShowSelected(); };
        page.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { statistics, history } });
        var context = new LibraryContext(library, new SettingsNavigator(sheets));
        LibraryPageBase activity = prefs.ActivityPage == "history" ? new HistoryPage(context, showsTitle: false) : new StatisticsPage(context, showsTitle: false);
        activity.SidebarOverlap = -32;
        // The activity pages start at the settings page's own edge, like every other section, and
        // only reach further out on the right.
        activity.Margin = new Thickness(0, -16, -36, 0);
        page.Children.Add(activity);
    }

    /// <summary>Which part of the playback settings a page shows.</summary>
    private enum PlaybackPart
    {
        Playback,
        Subtitles,
        Downloads,
    }

    private void Playback(StackPanel page, PlaybackPart part)
    {
        var current = PlaybackPreferences.Load(Prefs.Store);
        void Save(PlaybackPreferences updated) => updated.Save(Prefs.Store);
        if (part == PlaybackPart.Subtitles)
        {
            Languages(page, current, Save);
            page.Children.Add(Section("Skipping Intros & Credits",
                Choice("Intros", "Your server finds where an episode's intro is. Show Skip Intro offers a button while it plays (Enter or S); Skip Automatically jumps past it once per episode, but never when you go back into it yourself.",
                    [(IntroSkipping.Off, "Don't Offer"), (IntroSkipping.Button, "Show Skip Intro"), (IntroSkipping.Automatic, "Skip Automatically")],
                    current.IntroSkipping, value => Save(PlaybackPreferences.Load(Prefs.Store) with { IntroSkipping = value })),
                Toggle("Offer Next Episode When Credits Begin", "Up Next appears when the credits begin, with the countdown above and Watch Credits. Turned off, or for episodes without known credits, it appears in the last seconds.",
                    current.UpNextAtCredits, value => Save(PlaybackPreferences.Load(Prefs.Store) with { UpNextAtCredits = value }))));
            return;
        }
        if (part == PlaybackPart.Downloads)
        {
            Downloads(page, current, Save);
            return;
        }
        page.Children.Add(Section("Playing",
            Toggle("Automatic Resume", "Continue where you stopped.", current.AutomaticResume, value => Save(PlaybackPreferences.Load(Prefs.Store) with { AutomaticResume = value })),
            Choice("Start Over If Barely Started", null, [(0, "Never"), (30, "First 30 Seconds"), (60, "First Minute"), (120, "First 2 Minutes")],
                current.ResumeThresholdSeconds, value => Save(PlaybackPreferences.Load(Prefs.Store) with { ResumeThresholdSeconds = value })),
            Toggle("Automatically Play Next Episode", null, current.AutoplayNextEpisode, value => Save(PlaybackPreferences.Load(Prefs.Store) with { AutoplayNextEpisode = value })),
            Choice("Up Next Countdown", null, [.. PlaybackPreferences.Countdowns.Select(s => (s, $"{s} Seconds"))],
                current.UpNextCountdownSeconds, value => Save(PlaybackPreferences.Load(Prefs.Store) with { UpNextCountdownSeconds = value })),
            Toggle("Play Suggestions Automatically", "When a movie or a series' last episode reaches its credits, your server suggests what to watch next, with Watch Now, Watch Credits and Done. Turned on, the suggestion starts by itself when the title ends; otherwise an end screen shows it with two more.",
                current.PlaySuggestionsAutomatically, value => Save(PlaybackPreferences.Load(Prefs.Store) with { PlaySuggestionsAutomatically = value })),
            Toggle("Prevent Sleep During Playback", "The screen stays on while a title plays.", current.PreventSleep, value => Save(PlaybackPreferences.Load(Prefs.Store) with { PreventSleep = value })),
            Toggle("Show Good Night When the Sleep Timer Ends", "Shows the Good Night screen for up to 5 minutes instead of closing the player right away.",
                current.ShowGoodNightOnSleepTimer, value => Save(PlaybackPreferences.Load(Prefs.Store) with { ShowGoodNightOnSleepTimer = value }))));
        if (shell?.Client?.Supports(Tarven.Contracts.ServerFeatures.CinemaTrailers) == true)
        {
            page.Children.Add(Section("Cinema Mode",
                Toggle("Cinema Mode", "A night at the cinema: before a film that starts from the beginning comes one of Tarven's made-up ads (nothing is for sale), trailers of films you haven't watched, and the curtain.",
                    current.CinemaMode, value => Save(PlaybackPreferences.Load(Prefs.Store) with { CinemaMode = value })),
                Toggle("Ads", "Tarven's own made-up ads.", current.CinemaAds, value => Save(PlaybackPreferences.Load(Prefs.Store) with { CinemaAds = value })),
                Choice("Trailers", "From the trailer files in your film folders.", [(0, "None"), (1, "1 Trailer"), (2, "2 Trailers"), (3, "3 Trailers")],
                    current.CinemaTrailers, value => Save(PlaybackPreferences.Load(Prefs.Store) with { CinemaTrailers = value }))));
        }
        if (shell?.Client?.SupportsAdaptiveStreaming == true)
        {
            page.Children.Add(Section("Streaming",
                Choice("Streaming Quality", "Original plays the file itself. The other choices let the server convert the title while it plays, in the quality your connection carries, which helps away from home.",
                    [.. StreamingQualities.All.Select(value => (value, StreamingQualities.Title(value)))],
                    current.StreamingQuality, value => Save(PlaybackPreferences.Load(Prefs.Store) with { StreamingQuality = value }))));
        }
        var volume = new Slider { Minimum = 0, Maximum = 1, Value = current.DefaultVolume, Width = 200 };
        volume.PropertyChanged += (_, e) =>
        {
            if (e.Property == RangeBase.ValueProperty) Save(PlaybackPreferences.Load(Prefs.Store) with { DefaultVolume = volume.Value });
        };
        var seek = new NumericUpDown { Minimum = 5, Maximum = 60, Increment = 5, Value = current.SeekIntervalSeconds, Width = 140, FormatString = "0 s" };
        seek.ValueChanged += (_, _) => Save(PlaybackPreferences.Load(Prefs.Store) with { SeekIntervalSeconds = (int)(seek.Value ?? 10) });
        var seekBack = new NumericUpDown { Minimum = 5, Maximum = 60, Increment = 5, Value = current.SeekBackSeconds, Width = 140, FormatString = "0 s" };
        seekBack.ValueChanged += (_, _) => Save(PlaybackPreferences.Load(Prefs.Store) with { SeekBackIntervalSeconds = (int)(seekBack.Value ?? 10) });
        var hours = Enumerable.Range(0, 24).Select(hour => (hour, $"{hour:00}:00")).ToList();
        page.Children.Add(Section("Sound and Controls",
            Choice("Dialogue Boost", "Emphasize speech locally.", [.. Enum.GetValues<DialogueBoost>().Select(value => (value, value.ToString()))],
                current.DialogueBoost, value => Save(PlaybackPreferences.Load(Prefs.Store) with { DialogueBoost = value })),
            Choice("Volume Leveling", "Reduce loud/quiet differences; Sleep applies stronger leveling.", [.. Enum.GetValues<VolumeLeveling>().Select(value => (value, value.ToString()))],
                current.EffectiveLeveling, value => Save(PlaybackPreferences.Load(Prefs.Store) with { VolumeLeveling = value, NightMode = value != VolumeLeveling.Off })),
            Toggle("Night Sound at Set Hours", "A title you start in these hours plays with Sleep leveling. Your Volume Leveling setting stays as it is.",
                current.NightSoundAtHours, value => { Save(PlaybackPreferences.Load(Prefs.Store) with { NightSoundAtHours = value }); ShowSelected(); }),
            Choice("Night Sound From", null, hours, current.NightSoundFrom, value => Save(PlaybackPreferences.Load(Prefs.Store) with { NightSoundFrom = value }))
                .Also(row => row.IsVisible = current.NightSoundAtHours),
            Choice("Night Sound Until", null, hours, current.NightSoundUntil, value => Save(PlaybackPreferences.Load(Prefs.Store) with { NightSoundUntil = value }))
                .Also(row => row.IsVisible = current.NightSoundAtHours),
            Choice("Default Playback Rate", null, [.. PlayerPolicy.Rates.Select(r => (r, r == 1 ? "Standard" : r.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture) + "×"))],
                current.DefaultRate, value => Save(PlaybackPreferences.Load(Prefs.Store) with { DefaultRate = value })),
            Row("Default Volume", null, volume),
            Choice("Hide Controls After", null, [.. PlaybackPreferences.HideDelays.Select(s => (s, $"{s} Seconds"))],
                current.ControlsHideDelaySeconds, value => Save(PlaybackPreferences.Load(Prefs.Store) with { ControlsHideDelaySeconds = value })),
            Row("Skip Back", "How far the Left key and the back button jump.", seekBack),
            Row("Skip Forward", "How far the Right key and the forward button jump.", seek),
            Toggle("Show Time Left", "The time right of the timeline shows what is left instead of the length. Clicking it in the player switches too.",
                current.ShowRemainingTime, value => Save(PlaybackPreferences.Load(Prefs.Store) with { ShowRemainingTime = value })),
            Toggle("Open Player in Full Screen", null, current.OpensFullScreen, value => Save(PlaybackPreferences.Load(Prefs.Store) with { OpensFullScreen = value }))));
        page.Children.Add(new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 10,
            Children =
            {
                Action("Forget Track Choices", () =>
                {
                    if (session.Profile is { } profile) new TrackMemory(Prefs.Store, profile.User.Id).Forget();
                }),
                Action("Restore Playback Defaults", () =>
                {
                    new PlaybackPreferences().Save(Prefs.Store);
                    ShowSelected();
                }),
            },
        });
    }

    /// <summary>The open profile's own name and picture; any profile may change them.</summary>
    private StackPanel OwnProfileEditor(ProfileSession profile, StoredServer server)
    {
        var name = new TextBox { Text = ProfileVisuals.ShownName(profile.User), Width = 260, MaxLength = 40, HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(name, "Your Name");
        var picture = new ProfilePicturePicker(profile.User.Id, () => string.IsNullOrWhiteSpace(name.Text) ? "?" : name.Text, profile.User.PictureKey, profile.User.PictureRevision);
        var problem = new TextBlock { Foreground = new SolidColorBrush(Color.Parse("#FF8A8A")), IsVisible = false, TextWrapping = TextWrapping.Wrap };
        var saved = new TextBlock { Text = "Saved", Classes = { "subdued" }, IsVisible = false, VerticalAlignment = VerticalAlignment.Center };
        name.TextChanged += (_, _) =>
        {
            picture.Refresh();
            saved.IsVisible = false;
        };
        var save = new Button { Content = "Save Changes", Classes = { "primary" } };
        AutomationProperties.SetName(save, "Save Name and Picture");
        save.Click += async (_, _) =>
        {
            problem.IsVisible = saved.IsVisible = false;
            var wanted = (name.Text ?? "").Trim();
            if (wanted.Length == 0)
            {
                problem.Text = "Enter a name.";
                problem.IsVisible = true;
                return;
            }
            save.IsEnabled = false;
            try
            {
                var user = session.Profile?.User ?? profile.User;
                if (wanted != ProfileVisuals.ShownName(user)) user = await session.Api.RenameOwnProfileAsync(server, profile, wanted, CancellationToken.None);
                if (picture.Photo is { } photo) user = await session.Api.UploadOwnPhotoAsync(server, profile, photo, CancellationToken.None);
                else if (picture.Changed) user = await session.Api.SetOwnPictureAsync(server, profile, ProfilePictures.IsBuiltin(picture.Key) ? picture.Key : null, CancellationToken.None);
                session.UpdateProfileUser(user);
                saved.IsVisible = true;
            }
            catch (TarvenApiException failure)
            {
                problem.Text = failure.Code == "username_in_use" ? "Another profile already uses this name." : failure.Message;
                problem.IsVisible = true;
            }
            finally
            {
                save.IsEnabled = true;
            }
        };
        var supported = session.Capabilities.Contains(ServerFeatures.ProfilePersonalization);
        name.IsEnabled = picture.IsEnabled = save.IsEnabled = supported;
        return new StackPanel
        {
            Spacing = 12,
            Margin = new Thickness(16, 12),
            Children =
            {
                new TextBlock
                {
                    Text = supported ? "Everyone sees this name and picture in “Who's watching?” on all devices."
                        : "Update the server to change names and pictures.",
                    Classes = { "subdued" },
                    TextWrapping = TextWrapping.Wrap,
                },
                name,
                picture,
                problem,
                new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { save, saved } },
            },
        };
    }

    /// <summary>Settings › Downloads: the quality of new downloads and what happens after watching.</summary>
    private void Downloads(StackPanel page, PlaybackPreferences current, Action<PlaybackPreferences> save)
    {
        var removeWatched = Toggle("Remove Watched Downloads", "A download you watched to the end leaves this computer when the player closes. What you watched reaches the server first, so nothing is lost.",
            current.RemoveWatchedDownloads, value => save(PlaybackPreferences.Load(Prefs.Store) with { RemoveWatchedDownloads = value }));
        if (shell?.Client?.Supports(Tarven.Contracts.ServerFeatures.ConvertedDownloads) == true)
        {
            page.Children.Add(Section("Downloads",
                Choice("Download Quality", "Original keeps the file itself. A smaller quality has the server convert a copy while it downloads, which saves space on this computer; a title that is already small keeps its original.",
                    ConvertedDownloads.Choices, current.DownloadQuality,
                    value => save(PlaybackPreferences.Load(Prefs.Store) with { DownloadQuality = value })),
                removeWatched));
        }
        else
        {
            page.Children.Add(Section("Downloads", removeWatched));
        }
    }

    /// <summary>Settings › Subtitles and Intros: the default languages and the subtitle look.</summary>
    private void Languages(StackPanel page, PlaybackPreferences current, Action<PlaybackPreferences> save)
    {
        var languages = PlaybackPreferences.LanguageChoices;
        page.Children.Add(Section("Languages",
            Choice("Default Audio Language", null, [("original", "Original"), .. languages], current.DefaultAudioLanguage,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { DefaultAudioLanguage = value })),
            Choice("Default Subtitle Language", null, [("off", "File Default"), .. languages], current.DefaultSubtitleLanguage,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { DefaultSubtitleLanguage = value })),
            Choice("Subtitle Size", "Applies from the next title you open.", SubtitleAppearance.Sizes, current.Subtitles.Size,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { SubtitleSize = value })),
            Choice("Subtitle Background", "Applies from the next title you open.", SubtitleAppearance.Backgrounds, current.Subtitles.Background,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { SubtitleBackground = value })),
            Choice("Subtitle Color", "Applies from the next title you open.", SubtitleAppearance.Colors, current.Subtitles.Color,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { SubtitleColor = value })),
            Choice("Subtitle Edge", "Applies from the next title you open.", SubtitleAppearance.Edges, current.Subtitles.Edge,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { SubtitleEdge = value })),
            Choice("Subtitle Position", "Raised keeps subtitles clear of text that is part of the picture. Applies from the next title you open.",
                SubtitleAppearance.Positions, current.Subtitles.Position,
                value => save(PlaybackPreferences.Load(Prefs.Store) with { SubtitlePosition = value }))));
    }

    private void Profiles(StackPanel page)
    {
        if (session.Profile is not { } profile || session.Server is not { } server)
        {
            page.Children.Add(new TextBlock { Text = "No profile is open.", Classes = { "subdued" } });
            return;
        }
        var role = profile.User.Role switch { UserRole.Owner => "Owner", UserRole.Admin => "Administrator", _ => "Profile" };
        page.Children.Add(Section("Current Profile", new DockPanel
        {
            Margin = new Thickness(16, 12),
            Children =
            {
                Action("Switch Profile", () => { Close(); _ = session.SwitchProfileAsync(); }).Also(b => DockPanel.SetDock(b, Dock.Right)),
                new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Spacing = 12,
                    Children =
                    {
                        new ProfileAvatar(profile.User, 44),
                        new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { new TextBlock { Text = ProfileVisuals.ShownName(profile.User), FontWeight = FontWeight.SemiBold }, new TextBlock { Text = role, Classes = { "subdued" } } } },
                    },
                },
            },
        }));
        page.Children.Add(Section("Name and Picture", OwnProfileEditor(profile, server)));
        var mandatory = profile.User.Role is UserRole.Owner or UserRole.Admin;
        var protectedNow = mandatory || profile.User.PinProtectionEnabled;
        var currentPin = new TextBox { PasswordChar = '•', PlaceholderText = "Current PIN", MaxLength = 8, Width = 260, HorizontalAlignment = HorizontalAlignment.Left, IsVisible = protectedNow };
        var newPin = new TextBox { PasswordChar = '•', PlaceholderText = "New PIN (4–8 digits)", MaxLength = 8, Width = 260, HorizontalAlignment = HorizontalAlignment.Left };
        var confirm = new TextBox { PasswordChar = '•', PlaceholderText = "Confirm New PIN", MaxLength = 8, Width = 260, HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(currentPin, "Current PIN");
        AutomationProperties.SetName(newPin, "New PIN");
        AutomationProperties.SetName(confirm, "Confirm New PIN");
        var problem = new TextBlock { Foreground = new SolidColorBrush(Color.Parse("#FF8A8A")), IsVisible = false, TextWrapping = TextWrapping.Wrap };
        async Task Apply(bool enabled)
        {
            problem.IsVisible = false;
            if (enabled && (!ProfilePin.IsValid(newPin.Text) || newPin.Text != confirm.Text))
            {
                problem.Text = !ProfilePin.IsValid(newPin.Text) ? "Enter a new PIN with four to eight digits." : "The new PINs do not match.";
                problem.IsVisible = true;
                return;
            }
            try
            {
                await session.Api.UpdateOwnPinAsync(server, profile, new UpdateOwnPinProtectionRequest(enabled,
                    protectedNow ? currentPin.Text : null, enabled ? newPin.Text : null), CancellationToken.None);
                // Like the Mac app, a PIN change locks the profile: it opens again with the new PIN.
                Close();
                await session.SwitchProfileAsync();
            }
            catch (TarvenApiException failure)
            {
                problem.Text = failure.Code == "invalid_profile_pin" ? "The current PIN is not correct." : failure.Message;
                problem.IsVisible = true;
            }
        }
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        var apply = new Button { Content = protectedNow ? "Change PIN & Lock Profile" : "Enable PIN & Lock Profile", Classes = { "primary" } };
        apply.Click += async (_, _) => await Apply(true);
        actions.Children.Add(apply);
        if (protectedNow && !mandatory)
        {
            var remove = new Button { Content = "Remove PIN Protection", Classes = { "chip" } };
            remove.Click += async (_, _) => await Apply(false);
            actions.Children.Add(remove);
        }
        page.Children.Add(Section("PIN", new StackPanel
        {
            Spacing = 10,
            Margin = new Thickness(16, 12),
            Children =
            {
                new TextBlock
                {
                    Text = mandatory ? "Owner and administrator profiles always need a PIN." : "A PIN keeps others from opening this profile.",
                    Classes = { "subdued" },
                    TextWrapping = TextWrapping.Wrap,
                },
                currentPin,
                newPin,
                confirm,
                problem,
                actions,
            },
        }));
    }

    private void Updates(StackPanel page)
    {
        page.Children.Add(Section(null,
            Value("Installed Version", AppInfo.DisplayVersion),
            Toggle("Check for Updates Automatically", "Once a day, Tarven looks for a newer version.",
                Prefs.Store.Read<bool?>("automaticUpdateChecks") ?? true, value => Prefs.Store.Write("automaticUpdateChecks", value))));
        var status = new TextBlock { TextWrapping = TextWrapping.Wrap, Classes = { "subdued" } };
        // The release's notes as text, not as Markdown marks (audit Linux S2).
        var notes = new StackPanel { Spacing = 6 };
        var progress = new ProgressBar { Minimum = 0, Maximum = 1, Height = 6, MaxWidth = 360, HorizontalAlignment = HorizontalAlignment.Left, IsVisible = false };
        string? shownNotes = null;
        var check = new Button { Content = "Check for Updates", Classes = { "cardAction" } };
        var install = new Button { Content = "Download & Install…", Classes = { "primary" }, IsVisible = false };
        if (services.Updater is { } updater)
        {
            void RefreshUpdate()
            {
                status.Text = updater.Status;
                progress.IsVisible = updater.DownloadProgress is not null;
                progress.Value = updater.DownloadProgress ?? 0;
                if (updater.Available?.Notes != shownNotes)
                {
                    shownNotes = updater.Available?.Notes;
                    notes.Children.Clear();
                    foreach (var block in Tarven.Linux.Core.Updates.ReleaseNotesText.Blocks(shownNotes))
                    {
                        notes.Children.Add(block.Kind switch
                        {
                            Tarven.Linux.Core.Updates.ReleaseNotesBlockKind.Heading => new TextBlock { Text = block.Text, FontWeight = FontWeight.SemiBold, Margin = new Thickness(0, 6, 0, 0), TextWrapping = TextWrapping.Wrap },
                            Tarven.Linux.Core.Updates.ReleaseNotesBlockKind.Bullet => new TextBlock { Text = "•  " + block.Text, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(8, 0, 0, 0) },
                            _ => new TextBlock { Text = block.Text, TextWrapping = TextWrapping.Wrap, Classes = { "subdued" } },
                        });
                    }
                }
                notes.IsVisible = notes.Children.Count > 0;
                check.IsEnabled = !updater.IsBusy && !updater.RestartRequired;
                install.IsEnabled = !updater.IsBusy;
                install.IsVisible = updater.Available is not null || updater.RestartRequired;
                install.Content = !updater.RestartRequired ? "Download & Install…" : updater.CanRestart ? "Restart Tarven" : "Quit Tarven";
            }
            System.ComponentModel.PropertyChangedEventHandler changed = (_, _) => Dispatcher.UIThread.Post(RefreshUpdate);
            updater.PropertyChanged += changed;
            detachUpdater = () => updater.PropertyChanged -= changed;
            RefreshUpdate();
            check.Click += async (_, _) => await updater.CheckAsync(userInitiated: true);
            install.Click += async (_, _) =>
            {
                if (updater.RestartRequired)
                {
                    if (updater.CanRestart && RestartAfterUpdate is { } restart) restart();
                    else QuitAfterUpdate?.Invoke();
                    return;
                }
                if (updater.Available is not { } release || !await sheets.ConfirmAsync("Install Tarven " + release.Version + "?",
                    "Tarven downloads the package and checks its SHA-256 checksum. Your package manager then asks for authorization. Playback and this computer's server stop before installation; your library and settings stay. Afterwards Tarven starts again.", "Install Update", false)) return;
                if (InstallUpdate is { } action) await action();
                else await updater.InstallAsync();
            };
        }
        else
        {
            status.Text = "Updates are unavailable in this test session.";
            check.IsEnabled = false;
        }
        page.Children.Add(status);
        page.Children.Add(progress);
        page.Children.Add(notes);
        page.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { check, install } });
        if (services.Updater is { } betaUpdater)
        {
            var beta = Toggle("Beta updates", "Get test versions before everyone else. They may have bugs. Turn this off to stay on the stable version from the next stable release on.",
                betaUpdater.BetaUpdatesEnabled, value => { betaUpdater.SetBetaUpdates(value); ShowSelected(); });
            beta.IsEnabled = !betaUpdater.IsBusy && !betaUpdater.RestartRequired;
            page.Children.Add(Section("Beta", beta));
        }
        // The public repository is the only update source now; the temporary test feed is gone.
        if (services.Updater is { PublicUpdateTestEnabled: true } feedUpdater && !feedUpdater.IsBusy && !feedUpdater.RestartRequired)
            feedUpdater.SetPublicUpdateTest(false);
    }

    /// <summary>Version, what changed, where the source lives, the license and the open-source parts.</summary>
    private void About(StackPanel page)
    {
        page.Children.Add(new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 16,
            Children =
            {
                new PathIcon { Data = Application.Current?.FindResource("IconTarven") as Geometry, Width = 48, Height = 48 },
                new StackPanel
                {
                    VerticalAlignment = VerticalAlignment.Center,
                    Spacing = 2,
                    Children =
                    {
                        new TextBlock { Text = "Tarven for Linux", FontSize = 18, FontWeight = FontWeight.SemiBold },
                        new TextBlock { Text = $"Version {AppInfo.DisplayVersion}", Classes = { "subdued" } },
                    },
                },
            },
        });
        var changes = new StackPanel { Spacing = 8 };
        if (AppInfo.WhatsNew.Count == 0)
        {
            // A beta's notes are only on its release page; the changelog lists stable versions
            // (audit Linux S3: About said "No notes" for every beta).
            changes.Children.Add(new TextBlock { Text = "This version's notes are on its release page.", Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap });
            var notesPage = CardButton("Open Release Notes");
            notesPage.Click += async (_, _) =>
            {
                if (TopLevel.GetTopLevel(this)?.Launcher is { } launcher)
                    await launcher.LaunchUriAsync(new Uri($"{AppInfo.RepositoryUrl}/releases/tag/linux-app-{AppInfo.CurrentVersion.ToString(3)}-{AppInfo.Build}"));
            };
            changes.Children.Add(notesPage);
        }
        foreach (var change in AppInfo.WhatsNew)
            changes.Children.Add(new DockPanel
            {
                Children =
                {
                    new TextBlock { Text = "•", Margin = new Thickness(0, 0, 8, 0), Classes = { "subdued" } }.Also(t => DockPanel.SetDock(t, Dock.Left)),
                    new TextBlock { Text = change, TextWrapping = TextWrapping.Wrap },
                },
            });
        page.Children.Add(Section("What's New in This Version", Padded(changes)));
        page.Children.Add(Section("Tarven Tour", Padded(
            Subdued("What Tarven does, in short pages, each with a way to its settings. F1 opens it from anywhere."),
            CardButton("Show Tour").Also(button => button.Click += (_, _) =>
            {
                Close();
                TourRequested?.Invoke();
            }))));
        // Seeing the introduction again is for trying it out in the test edition; the real app
        // shows it once, at setup (as on the Mac, iPhone, iPad and Apple TV).
        if (AppInfo.IsTestEdition)
        {
            var introduction = CardButton("Show Introduction");
            introduction.Click += (_, _) =>
            {
                Close();
                IntroductionRequested?.Invoke();
            };
            page.Children.Add(Section("Getting Started", Padded(
                Subdued("See again how Tarven works."),
                new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { introduction } })));
            var reset = CardButton("Reset App Data");
            reset.Click += async (_, _) =>
            {
                if (!await sheets.ConfirmAsync("Erase Tarven Test's data?",
                    "Tarven Test forgets its server, profile and settings, stops and erases its own test server, and starts again at the beginning. The real Tarven app and your media stay untouched.",
                    "Reset App Data", destructive: true)) return;
                Close();
                ResetRequested?.Invoke();
            };
            page.Children.Add(Section("Test Tools", Padded(
                Subdued("Only in Tarven Test. Run the setup again and again without touching the real app."),
                reset)));
        }
        var github = CardButton("Open on GitHub");
        github.Click += async (_, _) =>
        {
            if (TopLevel.GetTopLevel(this)?.Launcher is { } launcher) await launcher.LaunchUriAsync(new Uri(AppInfo.RepositoryUrl));
        };
        page.Children.Add(Section("Source Code", Padded(
            Subdued("Tarven is open source. Its code, releases and full change history are on GitHub."),
            new SelectableTextBlock { Text = AppInfo.RepositoryUrl, FontSize = 12 },
            github)));
        var privacy = CardButton("Privacy Policy");
        privacy.Click += async (_, _) =>
        {
            if (TopLevel.GetTopLevel(this)?.Launcher is { } launcher) await launcher.LaunchUriAsync(new Uri(AppInfo.PrivacyPolicyUrl));
        };
        page.Children.Add(Section("Legal", Padded(
            new TextBlock { Text = AppInfo.Copyright + ". Released under the MIT License.", TextWrapping = TextWrapping.Wrap },
            privacy,
            Subdued("Built with .NET (MIT), Avalonia (MIT), LibVLCSharp and VLC (LGPL 2.1 or later), Tmds.DBus (MIT) and Haukcode.Mdns. The installed package carries their license texts."),
            Subdued("Movie and series details and pictures can come from TMDB when the server's owner turns it on; subtitles can come from OpenSubtitles. This product uses the TMDB API but is not endorsed or certified by TMDB, and Tarven is not endorsed by OpenSubtitles."))));
    }

    private static TextBlock Subdued(string text) => new() { Text = text, TextWrapping = TextWrapping.Wrap, Classes = { "subdued" } };

    /// <summary>Settings › Server: this computer's connection to the server, and disconnecting.</summary>
    private void Connection(StackPanel page)
    {
        if (session.Server is not { } server)
        {
            page.Children.Add(new TextBlock { Text = "Tarven is not connected to a server.", Classes = { "subdued" } });
            return;
        }
        page.Children.Add(Section("Server Connection",
            Value("Server", server.Name),
            Value("Address", server.Address.Authority),
            Value("Fingerprint", ServerIdentity.Display(server.Fingerprint)),
            Value("Signed In", session.Profile is { } signedIn ? ProfileVisuals.ShownName(signedIn.User) : "Paired Device")));
        var disconnect = new Button { Content = "Disconnect This PC…", Classes = { "destructive" } };
        disconnect.Click += async (_, _) =>
        {
            if (!await sheets.ConfirmAsync("Disconnect this PC?", $"Tarven forgets {server.Name} on this computer and removes the pairing on the server. Connect again with a new pairing code.", "Disconnect", destructive: true)) return;
            Close();
            await session.DisconnectAsync();
        };
        page.Children.Add(disconnect);
    }

    private bool Owner => session.Library is not null && session.Profile?.User.Role == UserRole.Owner;

    private void Refresh() => shell?.RebuildPages();

    /// <summary>Activity inside Settings stays in Settings; titles are opened from the library pages.</summary>
    private sealed class SettingsNavigator(SheetHost sheets) : ILibraryNavigator
    {

        public void OpenDetail(CatalogItemSummary item)
        {
        }

        public void OpenCollection(CollectionSummary collection)
        {
        }

        public void OpenPerson(string name, string? personKey)
        {
        }

        public void Back()
        {
        }

        public void Play(CatalogItemSummary item, bool fromLastPosition)
        {
        }

        public void EditCollection(CollectionSummary? collection, CatalogItemSummary? preselected)
        {
        }

        public Task<bool> ConfirmAsync(string title, string message, string confirmLabel, bool destructive) =>
            sheets.ConfirmAsync(title, message, confirmLabel, destructive);
    }
}
