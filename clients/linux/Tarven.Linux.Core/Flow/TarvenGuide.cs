namespace Tarven.Linux.Core.Flow;

/// <summary>One page of the tour: an icon, a title, a few sentences and the settings page it talks about.</summary>
/// <param name="Settings">The name of the settings page (a <c>SettingsCategory</c>), or null.</param>
public sealed record TarvenGuidePage(string Id, string Icon, string Title, string Text, string? Settings);

/// <summary>
/// The tour (owner, 30.11.2026): what Tarven does, in short pages. Offered once after the first
/// connection and any time with F1.
/// </summary>
public static class TarvenGuide
{
    public static IReadOnlyList<TarvenGuidePage> Pages(bool owner, bool downloads = true)
    {
        List<TarvenGuidePage> pages =
        [
            new("home", "IconHome", "Home and Continue Watching",
                "Home shows what you were watching, what is new and what Tarven suggests. Continue Watching picks up where you stopped, on every device.", "Home"),
            new("library", "IconLibrary", "Library, Collections and Wishes",
                "Browse movies and shows, filter and sort them. Collections keep series of films together, and Wishes let everyone ask for what is missing.", null),
            new("playback", "IconPlay", "Playing",
                "Skip Intro jumps past openings. Subtitles and sound are in the player's menu, Night Sound keeps voices clear at night, and after two episodes nobody touched Tarven asks “Still watching?”.", "Playback"),
            new("profiles", "IconPeople", "Profiles, PINs and Screen Time",
                "Everyone gets a profile with their own progress, favorites and watchlist. A PIN keeps a profile private, and children's profiles can have a bedtime and a daily limit.", "Profile"),
        ];
        if (downloads)
            pages.Add(new("downloads", "IconDownloads", "Downloads",
                "Download a title to watch it without the server, on a train or a plane. Downloads stay on this computer until you remove them.", "Downloads"));
        pages.Add(new("settings", "IconSettings", "Settings",
            "Every page in Settings says what it is for, and Search finds any setting by its name.", "General"));
        if (owner)
            pages.Add(new("server", "IconServer", "Your Server",
                "As the owner you choose the Storage Locations Tarven reads, how it writes subtitles and finds intros, its Backups, and when it sleeps to save power.", "Library"));
        return pages;
    }
}
