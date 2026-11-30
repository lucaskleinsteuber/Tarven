using Tarven.Contracts;
using Tarven.Linux.Core;
using Tarven.Linux.Core.Settings;
using Xunit;

namespace Tarven.Linux.Tests;

public sealed class ProfilePreferenceSyncTests
{
    [Fact]
    public void TheProfilesChoicesReplaceThisPcsOwn()
    {
        var preferences = new GeneralPreferences(new MemorySettingsStore());
        ProfilePreferenceSync.Apply(new ProfilePreferences(SidebarHidden: ["movies", "browserOnly"], ContinueWatchingMonths: 3, StartScreen: "series", ShowWatchedInRows: false), preferences);
        Assert.Contains(LibraryDestination.Movies, preferences.Sidebar().Hidden);
        Assert.DoesNotContain(LibraryDestination.History, preferences.Sidebar().Hidden);
        Assert.Equal(3, preferences.ContinueWatchingMonths);
        Assert.Equal("series", preferences.StartScreen);
        Assert.False(preferences.ShowWatchedInRows);
    }

    [Fact]
    public void AChangeWritesOnlyWhatChangedAndKeepsOtherAppsPlaces()
    {
        var old = new ProfilePreferences(SidebarOrder: ["home", "library"], SidebarHidden: ["history"], StartScreen: "lastScreen");
        var now = old with { SidebarHidden = ["history", "statistics"] };
        var change = ProfilePreferenceSync.Change(old, now, new ProfilePreferences(SidebarHidden: ["history", "browserOnly"]));
        Assert.Equal(["browserOnly", "history", "statistics"], change.SidebarHidden);
        Assert.Null(change.SidebarOrder);
        Assert.Null(change.StartScreen);
        Assert.Equal(["library", "elsewhere", "home"], ProfilePreferenceSync.Merged(["library", "home"], ["home", "elsewhere", "library"], new HashSet<string> { "home", "library" }));
        Assert.True(ProfilePreferenceSync.IsEmpty(ProfilePreferenceSync.Change(now, now, new ProfilePreferences())));
    }

    [Fact]
    public void WritingASettingIsReported()
    {
        var preferences = new GeneralPreferences(new MemorySettingsStore());
        var changes = 0;
        preferences.Changed += () => changes++;
        preferences.ShowWatchedInRows = false;
        Assert.Equal(1, changes);
    }
}
