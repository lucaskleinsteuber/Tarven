using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Core.Settings;
using Xunit;

namespace Tarven.Linux.Tests;

public sealed class ComfortFeatureTests
{
    [Fact]
    public void StillWatchingIsAskedAfterTwoUnattendedTitles()
    {
        Assert.Equal(2, StillWatching.After);
        Assert.False(StillWatching.Due(1));
        Assert.True(StillWatching.Due(2));
    }

    [Fact]
    public void SubtitleTimingMovesInHalfSecondsAndIsKeptPerTitle()
    {
        Assert.Equal(0.5, SubtitleTimingNudge.Moved(0, 0.5));
        Assert.Equal(0, SubtitleTimingNudge.Moved(0.5, -0.5));
        Assert.Equal(30, SubtitleTimingNudge.Moved(29.8, 0.5));
        Assert.Equal(-30, SubtitleTimingNudge.Moved(-30, -0.5));
        Assert.Equal("Subtitles on time", SubtitleTimingNudge.Label(0));
        Assert.Equal("Subtitles 1.5 s later", SubtitleTimingNudge.Label(1.5));
        Assert.Equal("Subtitles 0.5 s earlier", SubtitleTimingNudge.Label(-0.5));
        var store = new MemorySettingsStore();
        var title = Guid.NewGuid();
        SubtitleTimingNudge.Store(store, title, 1);
        Assert.Equal(1, SubtitleTimingNudge.Stored(store, title));
        SubtitleTimingNudge.Store(store, title, 0);
        Assert.Equal(0, SubtitleTimingNudge.Stored(store, title));
        Assert.Null(store.Read<object>(SubtitleTimingNudge.StorageKey));
    }

    [Fact]
    public void RecentSearchesKeepTheNewestFiveEachOncePerProfile()
    {
        IReadOnlyList<string> searches = [];
        foreach (var query in new[] { "Dune", "x", " Alien ", "dune", "Up", "Heat", "Jaws", "Big" }) searches = RecentSearches.Remembering(query, searches);
        Assert.Equal(["Big", "Jaws", "Heat", "Up", "dune"], searches);
        var store = new MemorySettingsStore();
        var user = Guid.NewGuid();
        RecentSearches.Remember(store, user, "Alien");
        Assert.Equal(["Alien"], RecentSearches.Stored(store, user));
        Assert.Empty(RecentSearches.Stored(store, Guid.NewGuid()));
        RecentSearches.Clear(store, user);
        Assert.Empty(RecentSearches.Stored(store, user));
    }
}
