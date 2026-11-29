using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.Playback;

/// <summary>
/// The household's languages chosen while the server was set up ("household-languages-v1"): this
/// PC starts with them once, when it has no playback language of its own yet. A choice made later
/// in Settings › Playback is never replaced.
/// </summary>
public static class HouseholdLanguageDefaults
{
    public const string AppliedKey = "playback.householdLanguagesApplied";

    /// <summary>The server's choice in this app's terms: "original" or two letters; "off" or two letters.</summary>
    public static (string Audio, string Subtitles) Map(HouseholdLanguages languages)
    {
        var audio = languages.Audio is { } spoken && PlaybackPreferences.Languages.Contains(spoken.ToLowerInvariant())
            ? spoken.ToLowerInvariant() : "original";
        // Automatic (null) has no own setting here: the file's default subtitles show, as with "off".
        var subtitles = languages.Subtitles is { } shown && PlaybackPreferences.Languages.Contains(shown.ToLowerInvariant())
            ? shown.ToLowerInvariant() : "off";
        return (audio, subtitles);
    }

    /// <summary>This app's languages for the server, as the setup's Languages step saves them.</summary>
    public static HouseholdLanguages FromPreferences(string audio, string subtitles) =>
        new(audio == "original" ? null : audio, subtitles);

    /// <summary>Only once, and only while no language was chosen here.</summary>
    public static bool ShouldApply(ISettingsStore store)
    {
        if (store.Read<bool?>(AppliedKey) == true) return false;
        var saved = PlaybackPreferences.Load(store);
        return saved.DefaultAudioLanguage == "original" && saved.DefaultSubtitleLanguage == "off";
    }

    /// <summary>Applies the household's languages when <see cref="ShouldApply"/>; true when something changed.</summary>
    public static bool Apply(ISettingsStore store, HouseholdLanguages languages)
    {
        if (!ShouldApply(store)) return false;
        var (audio, subtitles) = Map(languages);
        store.Write(AppliedKey, true);
        var current = PlaybackPreferences.Load(store);
        if (current.DefaultAudioLanguage == audio && current.DefaultSubtitleLanguage == subtitles) return false;
        (current with { DefaultAudioLanguage = audio, DefaultSubtitleLanguage = subtitles }).Save(store);
        return true;
    }

    /// <summary>The owner chose the household's languages on this PC: it uses them too, from now on.</summary>
    public static void Adopt(ISettingsStore store, HouseholdLanguages languages)
    {
        var (audio, subtitles) = Map(languages);
        (PlaybackPreferences.Load(store) with { DefaultAudioLanguage = audio, DefaultSubtitleLanguage = subtitles }).Save(store);
        store.Write(AppliedKey, true);
    }

    /// <summary>Reads the household's languages after connecting, when the server has them and this PC has none yet.</summary>
    public static async Task<bool> ApplyAsync(LibraryClient client, ISettingsStore store, CancellationToken cancellation)
    {
        if (!client.Supports(ServerFeatures.HouseholdLanguages) || !ShouldApply(store)) return false;
        try
        {
            var languages = await TarvenApi.InBackgroundAsync(() => client.HouseholdLanguagesAsync(cancellation));
            return Apply(store, languages);
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException or TaskCanceledException)
        {
            return false;
        }
    }
}
