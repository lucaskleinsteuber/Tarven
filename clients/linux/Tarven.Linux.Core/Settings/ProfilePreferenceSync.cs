using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Library;

namespace Tarven.Linux.Core.Settings;

/// <summary>
/// Sidebar and Home choices that follow the profile to every app ("profile-preferences-v1", owner,
/// 30.11.2026), with the Mac app's ids. Places and rows this PC doesn't know stay as other apps set them.
/// </summary>
public static class ProfilePreferenceSync
{
    /// <summary>This PC's choices as the profile keeps them.</summary>
    public static ProfilePreferences Local(GeneralPreferences preferences)
    {
        var sidebar = preferences.Sidebar();
        var rows = preferences.HomeRows();
        return new ProfilePreferences(
            [.. sidebar.Order.Select(d => d.Identifier())],
            [.. sidebar.Order.Where(sidebar.Hidden.Contains).Select(d => d.Identifier())],
            [.. rows.Order.Select(HomeRowsLayout.Identifier)],
            [.. rows.Order.Where(rows.Hidden.Contains).Select(HomeRowsLayout.Identifier)],
            preferences.ContinueWatchingMonths,
            preferences.StartScreen,
            preferences.ShowWatchedInRows,
            preferences.HideOfflineTitles);
    }

    /// <summary>Puts the profile's choices into this PC's settings; unknown ids are left out.</summary>
    public static void Apply(ProfilePreferences remote, GeneralPreferences preferences)
    {
        var sidebar = preferences.Sidebar();
        var order = remote.SidebarOrder is { } ids ? SidebarLayout.ParseOrder(string.Join(',', ids)) : sidebar.Order;
        var hidden = remote.SidebarHidden is { } hiddenIds
            ? SidebarLayout.DefaultOrder.Where(d => hiddenIds.Contains(d.Identifier())).ToHashSet()
            : sidebar.Hidden;
        var nextSidebar = new SidebarLayout(order, hidden);
        if (!nextSidebar.Order.SequenceEqual(sidebar.Order) || !nextSidebar.Hidden.SetEquals(sidebar.Hidden)) preferences.SaveSidebar(nextSidebar);
        var rows = preferences.HomeRows();
        var rowOrder = remote.HomeRowOrder is { } rowIds ? HomeRowsLayout.ParseOrder(string.Join(',', rowIds)) : rows.Order;
        var rowsHidden = remote.HomeRowsHidden is { } hiddenRows ? HomeRowsLayout.ParseHidden(string.Join(',', hiddenRows)) : rows.Hidden;
        if (!rowOrder.SequenceEqual(rows.Order) || !rowsHidden.SetEquals(rows.Hidden)) preferences.SaveHomeRows(new HomeRowsLayout(rowOrder, rowsHidden));
        if (remote.ContinueWatchingMonths is { } months && HomeRowsLayout.ContinueWatchingMonthChoices.Contains(months) && preferences.ContinueWatchingMonths != months)
            preferences.ContinueWatchingMonths = months;
        if (remote.StartScreen is { } start && KnownStartScreens.Contains(start) && preferences.StartScreen != start) preferences.StartScreen = start;
        if (remote.ShowWatchedInRows is { } watched && preferences.ShowWatchedInRows != watched) preferences.ShowWatchedInRows = watched;
        if (remote.HideOfflineTitles is { } offline && preferences.HideOfflineTitles != offline) preferences.HideOfflineTitles = offline;
    }

    private static readonly string[] KnownStartScreens = ["lastScreen", "home", "library", "movies", "series", "continueWatching", "collections", "watchlist", "recentlyAdded"];

    /// <summary>What a change on this PC writes: only what changed, with other apps' ids kept.</summary>
    public static ProfilePreferences Change(ProfilePreferences old, ProfilePreferences now, ProfilePreferences stored)
    {
        var places = SidebarLayout.DefaultOrder.Select(d => d.Identifier()).ToHashSet();
        var rows = Enum.GetValues<HomeShelf>().Select(HomeRowsLayout.Identifier).ToHashSet();
        static bool Differs(IReadOnlyList<string>? a, IReadOnlyList<string>? b) => !(a ?? []).SequenceEqual(b ?? []);
        return new ProfilePreferences(
            Differs(old.SidebarOrder, now.SidebarOrder) ? Merged(now.SidebarOrder ?? [], stored.SidebarOrder, places) : null,
            Differs(old.SidebarHidden, now.SidebarHidden) ? [.. (stored.SidebarHidden ?? []).Where(id => !places.Contains(id)), .. now.SidebarHidden ?? []] : null,
            Differs(old.HomeRowOrder, now.HomeRowOrder) ? Merged(now.HomeRowOrder ?? [], stored.HomeRowOrder, rows) : null,
            Differs(old.HomeRowsHidden, now.HomeRowsHidden) ? [.. (stored.HomeRowsHidden ?? []).Where(id => !rows.Contains(id)), .. now.HomeRowsHidden ?? []] : null,
            old.ContinueWatchingMonths != now.ContinueWatchingMonths ? now.ContinueWatchingMonths : null,
            old.StartScreen != now.StartScreen ? now.StartScreen : null,
            old.ShowWatchedInRows != now.ShowWatchedInRows ? now.ShowWatchedInRows : null,
            old.HideOfflineTitles != now.HideOfflineTitles ? now.HideOfflineTitles : null);
    }

    public static bool IsEmpty(ProfilePreferences change) => change == new ProfilePreferences();

    /// <summary>This PC's order in the slots its ids had; other apps' ids stay where they were.</summary>
    public static List<string> Merged(IReadOnlyList<string> mine, IReadOnlyList<string>? stored, IReadOnlySet<string> known)
    {
        var queue = new Queue<string>(mine);
        var result = new List<string>();
        foreach (var id in stored is { Count: > 0 } ? stored : mine)
        {
            if (!known.Contains(id)) result.Add(id);
            else if (queue.Count > 0) result.Add(queue.Dequeue());
        }
        result.AddRange(queue);
        return [.. result.Distinct(StringComparer.Ordinal)];
    }
}

/// <summary>Reads the profile's choices when its library opens and writes changes made in Settings.</summary>
public sealed class ProfilePreferenceSyncer(GeneralPreferences preferences)
{
    private LibraryClient? client;
    private ProfilePreferences stored = new();
    private ProfilePreferences lastLocal = new();
    private bool applying;
    private int pending;
    private Task writing = Task.CompletedTask;

    public async Task StartAsync(LibraryClient library, CancellationToken cancellation)
    {
        Stop();
        if (!library.Supports(ServerFeatures.ProfilePreferences)) return;
        client = library;
        try
        {
            stored = (await TarvenApi.InBackgroundAsync(() => library.ProfilePreferencesAsync(cancellation))).Preferences;
            applying = true;
            ProfilePreferenceSync.Apply(stored, preferences);
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException or TaskCanceledException)
        {
            // An older or busy server: this PC's own choices stay.
        }
        finally
        {
            applying = false;
        }
        lastLocal = ProfilePreferenceSync.Local(preferences);
        preferences.Changed += OnChanged;
    }

    public void Stop()
    {
        preferences.Changed -= OnChanged;
        Interlocked.Increment(ref pending);
        client = null;
        stored = new ProfilePreferences();
    }

    private void OnChanged()
    {
        if (applying || client is null) return;
        // A burst of changes (moving a row twice) is written once, after the last of them.
        var mine = Interlocked.Increment(ref pending);
        _ = Task.Delay(500).ContinueWith(_ =>
        {
            if (mine == Volatile.Read(ref pending)) writing = WriteAfter(writing);
        }, TaskScheduler.Default);
    }

    private async Task WriteAfter(Task previous)
    {
        await previous;
        if (client is not { } library) return;
        var now = ProfilePreferenceSync.Local(preferences);
        var change = ProfilePreferenceSync.Change(lastLocal, now, stored);
        lastLocal = now;
        if (ProfilePreferenceSync.IsEmpty(change)) return;
        try
        {
            stored = (await TarvenApi.InBackgroundAsync(() => library.SaveProfilePreferencesAsync(change, CancellationToken.None))).Preferences;
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException or TaskCanceledException)
        {
            // Kept on this PC; the next change tries again.
        }
    }
}
