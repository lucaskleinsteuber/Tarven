using Tarven.Contracts;

namespace Tarven.Linux.Core.Library;

/// <summary>Home's rows (Settings › General › Customize Home), in today's default order.</summary>
public enum HomeShelf
{
    ContinueWatching,
    BecauseYouWatched,
    Genres,
    Favorites,
    Collections,
    RecentlyAdded,
}

/// <summary>Which rows Home shows and in what order, as on the Mac and in the browser.</summary>
public sealed record HomeRowsLayout(IReadOnlyList<HomeShelf> Order, IReadOnlySet<HomeShelf> Hidden)
{
    public static readonly IReadOnlyList<HomeShelf> DefaultOrder = Enum.GetValues<HomeShelf>();
    public static HomeRowsLayout Default { get; } = new(DefaultOrder, new HashSet<HomeShelf>());
    public static readonly int[] ContinueWatchingMonthChoices = [0, 1, 3, 6];

    public static string Identifier(HomeShelf row) => row switch
    {
        HomeShelf.ContinueWatching => "continueWatching",
        HomeShelf.BecauseYouWatched => "becauseYouWatched",
        HomeShelf.Genres => "genres",
        HomeShelf.Favorites => "favorites",
        HomeShelf.Collections => "collections",
        _ => "recentlyAdded",
    };

    public static string Title(HomeShelf row) => row switch
    {
        HomeShelf.ContinueWatching => "Continue Watching",
        HomeShelf.BecauseYouWatched => "Because You Watched",
        HomeShelf.Genres => "Genres",
        HomeShelf.Favorites => "Favorites",
        HomeShelf.Collections => "Collections",
        _ => "Recently Added",
    };

    public static HomeShelf? FromIdentifier(string? identifier) =>
        DefaultOrder.Cast<HomeShelf?>().FirstOrDefault(row => Identifier(row!.Value) == identifier);

    /// <summary>A saved comma-separated list: unknown or repeated rows are skipped, missing ones go last.</summary>
    public static IReadOnlyList<HomeShelf> ParseOrder(string? saved)
    {
        var order = new List<HomeShelf>();
        foreach (var identifier in (saved ?? "").Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries))
        {
            if (FromIdentifier(identifier) is { } row && !order.Contains(row)) order.Add(row);
        }
        order.AddRange(DefaultOrder.Where(row => !order.Contains(row)));
        return order;
    }

    public static IReadOnlySet<HomeShelf> ParseHidden(string? saved) =>
        (saved ?? "").Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
            .Select(FromIdentifier).OfType<HomeShelf>().ToHashSet();

    public static string Format(IEnumerable<HomeShelf> rows) => string.Join(',', rows.Select(Identifier));

    public IReadOnlyList<HomeShelf> VisibleRows => Order.Where(row => !Hidden.Contains(row)).ToList();

    /// <summary>Continue Watching without titles nobody played for <paramref name="months"/> 30-day months; undated ones stay.</summary>
    public static IReadOnlyList<CatalogItemSummary> RecentlyContinued(IReadOnlyList<CatalogItemSummary> items, int months, DateTimeOffset now)
    {
        if (months <= 0) return items;
        var oldest = now.AddDays(-30 * months);
        return items.Where(item => (item.Progress?.LastPlayedAt ?? item.Progress?.UpdatedAt) is not { } played || played >= oldest).ToList();
    }
}
