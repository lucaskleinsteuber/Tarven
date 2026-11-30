namespace Tarven.Contracts;

/// <summary>
/// The choices that follow a profile to every app ("profile-preferences-v1"). Ids are the Mac
/// app's: sidebar places are home, library, collections, watchlist, people, wishes,
/// recentlyAdded, tvShows, movies, history, statistics and downloads; Home's rows are
/// continueWatching, becauseYouWatched, genres, favorites, collections and recentlyAdded. An app
/// keeps ids it doesn't know when it writes. Null means "not chosen": the app's default applies.
/// </summary>
public sealed record ProfilePreferences(
    IReadOnlyList<string>? SidebarOrder = null,
    IReadOnlyList<string>? SidebarHidden = null,
    IReadOnlyList<string>? HomeRowOrder = null,
    IReadOnlyList<string>? HomeRowsHidden = null,
    int? ContinueWatchingMonths = null,
    string? StartScreen = null,
    bool? ShowWatchedInRows = null,
    bool? HideOfflineTitles = null);

public sealed record ProfilePreferencesResponse(ProfilePreferences Preferences, DateTimeOffset? UpdatedAt);
