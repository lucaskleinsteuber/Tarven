using Tarven.Contracts;
using Tarven.Linux.Controls;
using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Playback;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;

namespace Tarven.Linux.Library;

/// <summary>
/// Home, as on the Mac: the full-bleed hero (the server's recommendation) beneath the sidebar, then
/// Continue Watching (which resumes), three genre rows, Favorites, Collections and Recently Added.
/// </summary>
public sealed class HomePage(LibraryContext context) : LibraryPageBase(context)
{
    public const double HeroHeight = 420;

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        Context.Store.PropertyChanged += OnStorePropertyChanged;
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        Context.Store.PropertyChanged -= OnStorePropertyChanged;
        base.OnDetachedFromVisualTree(e);
    }

    // A failed first load only sets IsLoading and Error and raises no Changed, so without this the
    // spinner stayed after the request had long given up.
    private void OnStorePropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (Context.Store.Home is null && e.PropertyName is nameof(LibraryStore.IsLoading) or nameof(LibraryStore.Error)) Rebuild();
    }

    /// <summary>Whether the page was built while the first load was still running (it shows the spinner).</summary>
    private bool builtWhileLoading;

    // A first load that failed while Home was not shown changes no revision, only IsLoading.
    protected override bool IsStale => base.IsStale || (Context.Store.Home is null && builtWhileLoading != Context.Store.IsLoading);

    protected override Control Build()
    {
        var store = Context.Store;
        builtWhileLoading = store.IsLoading;
        if (store.Home is not { } home)
        {
            if (store.IsLoading) return new Tarven.Linux.Controls.Spinner { Margin = Inset(160), HorizontalAlignment = HorizontalAlignment.Center };
            var retry = new Button { Content = "Try Again", Classes = { "primary" } };
            retry.Click += (_, _) => _ = store.RefreshAsync();
            return EmptyState("Server Unavailable", store.Error ?? "Tarven could not load your library.", retry);
        }
        var prefs = store.Preferences;
        IReadOnlyList<CatalogItemSummary> Visible(IEnumerable<CatalogItemSummary> items) =>
            LibraryPresentation.Visible(items, keepWatched: false, prefs.ShowWatchedInRows, prefs.HideOfflineTitles);
        var page = new StackPanel { Spacing = 30, Margin = new Thickness(0, 0, 0, 48) };
        // Home arrives before the whole catalog: its own rows count, so a catalog still loading does
        // not show "Your Library Is Ready" for a moment. Recently added lists any title there is.
        var hasContent = home.Recommendation is not null || home.ContinueWatching.Count > 0 || home.RecentlyAdded.Count > 0
            || home.Favorites.Count > 0 || store.Catalog.Count > 0;
        if (!hasContent)
        {
            page.Children.Add(EmptyState("Your Library Is Ready",
                store.EmptyLibraryText("Add a folder with movies or TV shows on the server to fill it.")));
            return page;
        }
        if (home.Recommendation is { } hero) page.Children.Add(Hero(hero));
        else page.Children.Add(new Panel { Height = 64 });
        if (store.Client.SupportsMonthlyWrapped && WrappedStory.MonthIsNew(DateTime.Now) && WrappedStory.HomeMonthlyWrappedReady(home, store.Catalog))
            page.Children.Add(MonthlyWrappedButton.Create(Context, Inset()));
        var posterWidth = prefs.PosterWidth;
        // Settings › General › Customize Home chooses the rows and their order.
        foreach (var homeRow in prefs.HomeRows().VisibleRows)
        {
            switch (homeRow)
            {
                case HomeShelf.ContinueWatching:
                    var continuing = HomeRowsLayout.RecentlyContinued(home.ContinueWatching, prefs.ContinueWatchingMonths, DateTimeOffset.Now);
                    if (continuing.Count > 0)
                    {
                        page.Children.Add(Section("Continue Watching",
                            Shelf("Continue Watching", continuing, item => MediaCards.Landscape(Context, item, 320, "CONTINUE WATCHING", plays: true)),
                            continuing.Count));
                    }
                    break;
                case HomeShelf.BecauseYouWatched:
                    // "Because You Watched …": the server's suggestions after the latest watched titles (2.11.0).
                    foreach (var rail in home.BecauseYouWatched ?? [])
                    {
                        var suggested = Visible([.. rail.Suggestions.Select(suggestion => suggestion.Item)]);
                        var heading = $"Because You Watched {rail.SourceTitle}";
                        if (suggested.Count > 0)
                            page.Children.Add(Section(heading, Shelf(heading, suggested, item => MediaCards.Poster(Context, item, posterWidth)), suggested.Count));
                    }
                    break;
                case HomeShelf.Genres:
                    foreach (var row in LibraryPresentation.GenreRows(Visible(store.Catalog.Where(item => item.Kind is MediaKind.Movie or MediaKind.Series))))
                    {
                        page.Children.Add(Section(row.Title, Shelf(row.Title, row.Items, item => MediaCards.Poster(Context, item, posterWidth)), row.Items.Count));
                    }
                    break;
                case HomeShelf.Favorites:
                    var favorites = Visible(home.Favorites);
                    if (favorites.Count > 0)
                        page.Children.Add(Section("Favorites", Shelf("Favorites", favorites, item => MediaCards.Poster(Context, item, posterWidth)), favorites.Count));
                    break;
                case HomeShelf.Collections:
                    if (home.Collections.Count > 0)
                        page.Children.Add(Section("Collections", Shelf("Collections", home.Collections, c => MediaCards.Collection(Context, c)), home.Collections.Count));
                    break;
                case HomeShelf.RecentlyAdded:
                    var recent = Visible(home.RecentlyAdded);
                    if (recent.Count > 0)
                        page.Children.Add(Section("Recently Added", Shelf("Recently Added", recent, item => MediaCards.Poster(Context, item, posterWidth)), recent.Count));
                    break;
            }
        }
        return page;
    }

    private Grid Hero(CatalogItemSummary item)
    {
        var resumes = LibraryPresentation.ProgressFraction(item) is not null;
        var open = new Button
        {
            Classes = { "primary" },
            Content = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Spacing = 8,
                Children =
                {
                    new PathIcon { Data = Application.Current?.FindResource(resumes ? "IconPlay" : "IconArrowRight") as Geometry, Width = 14, Height = 14 },
                    new TextBlock { Text = resumes ? "Continue" : "Open", VerticalAlignment = VerticalAlignment.Center },
                },
            },
        };
        open.Click += (_, _) => Context.OpenDetail(item);
        var text = new StackPanel
        {
            Spacing = 12,
            MaxWidth = 660,
            Margin = new Thickness(Leading, 0, PagePadding, 48),
            VerticalAlignment = VerticalAlignment.Bottom,
            HorizontalAlignment = HorizontalAlignment.Left,
            Children =
            {
                // Home's hero is the server's suggestion; a quiet label says so (owner, 30.11.2026).
                new TextBlock { Text = "Suggested for You", FontSize = 12, FontWeight = FontWeight.SemiBold, Foreground = new SolidColorBrush(Color.FromArgb(0x9E, 0xFF, 0xFF, 0xFF)) },
                new TextBlock { Text = LibraryPresentation.Eyebrow(item), Classes = { "eyebrow" }, Foreground = new SolidColorBrush(Color.FromArgb(0xD9, 0xFF, 0xFF, 0xFF)) },
                new TextBlock { Text = item.Title, Classes = { "heroTitle" }, TextWrapping = TextWrapping.Wrap, Foreground = Brushes.White },
                new TextBlock { Text = string.Join("  ·  ", item.Genres.Take(3)), FontWeight = FontWeight.SemiBold, Foreground = Brushes.White },
                new TextBlock { Text = item.Overview ?? "", TextWrapping = TextWrapping.Wrap, MaxLines = 2, TextTrimming = TextTrimming.WordEllipsis, Foreground = new SolidColorBrush(Color.FromArgb(0xE6, 0xFF, 0xFF, 0xFF)), LineHeight = 21 },
                open,
            },
        };
        return new Grid
        {
            Height = HeroHeight,
            Children =
            {
                // The picture starts at the sidebar's edge, so nothing in it hides beneath the sidebar.
                new ArtworkImage(Context.Store, LibraryPresentation.LandscapeArtwork(item), 1920) { Margin = new Thickness(SidebarOverlap, 0, 0, 0) },
                new Border { Background = HeroShade(0), Margin = new Thickness(SidebarOverlap, 0, 0, 0) },
                new Border { Background = HeroShade(1) },
                text,
            },
        };
    }

    /// <summary>Two shades keep the text legible: one from the left, one fading into the canvas below.</summary>
    internal static LinearGradientBrush HeroShade(int which) => which == 0
        ? new LinearGradientBrush
        {
            StartPoint = new RelativePoint(0, 0.5, RelativeUnit.Relative),
            EndPoint = new RelativePoint(0.75, 0.5, RelativeUnit.Relative),
            // The picture's left edge fades into the canvas beside the sidebar.
            GradientStops = { new GradientStop(Color.FromArgb(255, 32, 35, 38), 0), new GradientStop(Color.FromArgb(0xB3, 0x10, 0x12, 0x15), 0.1), new GradientStop(Color.FromArgb(0, 0x10, 0x12, 0x15), 1) },
        }
        : new LinearGradientBrush
        {
            StartPoint = new RelativePoint(0.5, 0.45, RelativeUnit.Relative),
            EndPoint = new RelativePoint(0.5, 1, RelativeUnit.Relative),
            GradientStops = { new GradientStop(Color.FromArgb(0, 32, 35, 38), 0), new GradientStop(Color.FromArgb(255, 32, 35, 38), 1) },
        };
}
