using Tarven.Contracts;
using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Core.Settings;
using Xunit;

namespace Tarven.Linux.Tests;

/// <summary>The settings of 28.11.2026, as on the Mac and in the browser.</summary>
public sealed class SettingsRoundTests
{
    [Fact]
    public void SkipBackStartsFromTheOldSingleStep()
    {
        var store = new MemorySettingsStore();
        store.Write(PlaybackPreferences.Key, new { seekIntervalSeconds = 30 });
        var loaded = PlaybackPreferences.Load(store);
        Assert.Equal(30, loaded.SeekBackSeconds);
        Assert.Equal(10, new PlaybackPreferences(SeekIntervalSeconds: 30, SeekBackIntervalSeconds: 10).Normalized().SeekBackSeconds);
        Assert.Equal(60, new PlaybackPreferences(SeekBackIntervalSeconds: 99).Normalized().SeekBackSeconds);
        Assert.Equal(SubtitleAppearance.White, loaded.SubtitleColor);
        Assert.False(loaded.NightSoundAtHours || loaded.OpensFullScreen || loaded.ShowRemainingTime);
    }

    [Fact]
    public void TheDefaultSubtitleLookAddsNothingAndEachChoiceItsOption()
    {
        Assert.Empty(new SubtitleAppearance().VlcOptions);
        Assert.Contains("--sub-text-scale=180", new SubtitleAppearance(SubtitleAppearance.ExtraLarge).VlcOptions);
        Assert.Equal([$"--freetype-color={0xFFE34D}"], new SubtitleAppearance(Color: SubtitleAppearance.Yellow).VlcOptions);
        Assert.Equal(["--freetype-outline-thickness=0", "--freetype-shadow-opacity=0"], new SubtitleAppearance(Edge: SubtitleAppearance.NoEdge).VlcOptions);
        Assert.Contains("--freetype-shadow-opacity=255", new SubtitleAppearance(Edge: SubtitleAppearance.Shadow).VlcOptions);
        Assert.Equal(["--sub-margin=110"], new SubtitleAppearance(Position: SubtitleAppearance.Raised).VlcOptions);
        Assert.Equal(new SubtitleAppearance(), new SubtitleAppearance("huge", "pink", "pink", "glow", "top").Normalized() with { Background = SubtitleAppearance.Transparent });
    }

    [Theory]
    [InlineData("pol", "pl")]
    [InlineData("swe", "sv")]
    [InlineData("nob", "no")]
    [InlineData("kor", "ko")]
    [InlineData("chi", "zh")]
    [InlineData("ara", "ar")]
    [InlineData("tr-TR", "tr")]
    public void TheNewLanguagesMatchTheCodesFilesUse(string code, string language)
    {
        Assert.True(TrackMemory.Same(code, language));
        Assert.Contains(language, PlaybackPreferences.Languages);
        Assert.Equal(language, new PlaybackPreferences(DefaultSubtitleLanguage: language).Normalized().DefaultSubtitleLanguage);
    }

    [Fact]
    public void HomeRowsFollowTheChosenOrderAndLeaveOutHiddenOnes()
    {
        Assert.Equal(HomeRowsLayout.DefaultOrder, HomeRowsLayout.ParseOrder(null));
        Assert.Equal([HomeShelf.Favorites, HomeShelf.ContinueWatching], HomeRowsLayout.ParseOrder("favorites,nonsense,favorites").Take(2));
        var prefs = new GeneralPreferences(new MemorySettingsStore());
        prefs.SaveHomeRows(new HomeRowsLayout(HomeRowsLayout.ParseOrder("recentlyAdded"), new HashSet<HomeShelf> { HomeShelf.Genres, HomeShelf.Favorites }));
        Assert.Equal([HomeShelf.RecentlyAdded, HomeShelf.ContinueWatching, HomeShelf.BecauseYouWatched, HomeShelf.Collections], prefs.HomeRows().VisibleRows);
        prefs.ContinueWatchingMonths = 2;
        Assert.Equal(0, prefs.ContinueWatchingMonths);
        prefs.ContinueWatchingMonths = 3;
        prefs.ResetHomeRows();
        Assert.Equal(HomeRowsLayout.DefaultOrder, prefs.HomeRows().VisibleRows);
        Assert.Equal(0, prefs.ContinueWatchingMonths);
        Assert.Equal([HomeShelf.Genres, HomeShelf.ContinueWatching], Tarven.Linux.Settings.SettingsView.MoveRow(HomeRowsLayout.DefaultOrder, 2, 0).Take(2));
    }

    [Fact]
    public void ContinueWatchingCanLeaveOutTitlesNobodyPlayedForMonths()
    {
        var now = new DateTimeOffset(2026, 11, 28, 12, 0, 0, TimeSpan.Zero);
        var fresh = Item(now.AddDays(-8));
        var old = Item(now.AddDays(-180));
        var undated = Item(null);
        Assert.Equal(3, HomeRowsLayout.RecentlyContinued([fresh, old, undated], 0, now).Count);
        Assert.Equal([fresh.Id, undated.Id], HomeRowsLayout.RecentlyContinued([fresh, old, undated], 3, now).Select(item => item.Id));
    }

    [Fact]
    public void TheNightHoursReachAcrossMidnightAndOnlyChangeTheStartingLeveling()
    {
        Assert.True(NightSound.Within(23, 22, 7));
        Assert.True(NightSound.Within(3, 22, 7));
        Assert.False(NightSound.Within(7, 22, 7));
        Assert.True(NightSound.Within(14, 13, 15));
        Assert.False(NightSound.Within(5, 5, 5));
        var night = new PlaybackPreferences(VolumeLeveling: VolumeLeveling.Standard, NightSoundAtHours: true);
        Assert.Equal(VolumeLeveling.Sleep, night.StartingLeveling(new DateTime(2026, 11, 28, 23, 30, 0)));
        Assert.Equal(VolumeLeveling.Standard, night.StartingLeveling(new DateTime(2026, 11, 28, 12, 0, 0)));
        Assert.Equal(VolumeLeveling.Standard, (night with { NightSoundAtHours = false }).StartingLeveling(new DateTime(2026, 11, 28, 23, 30, 0)));
    }

    [Fact]
    public void TheTimeRightOfTheTimelineIsTheLengthOrWhatIsLeft()
    {
        Assert.Equal("1:00:00", PlayerPolicy.EndLabel(60_000, 3_600_000, remaining: false));
        Assert.Equal("−59:00", PlayerPolicy.EndLabel(60_000, 3_600_000, remaining: true));
        Assert.Equal("0:00", PlayerPolicy.EndLabel(0, 0, remaining: true));
    }

    private static CatalogItemSummary Item(DateTimeOffset? lastPlayed)
    {
        var id = Guid.NewGuid();
        return new(id, MediaKind.Movie, "Invented", null, 2001, null, [], null, null, MediaAvailability.Available, false,
            new PlaybackProgressResponse(id, 60_000, 600_000, false, lastPlayed, null, 1), DateTimeOffset.UtcNow);
    }
}
