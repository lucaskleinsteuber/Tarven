using System.Text.Json;
using System.Text.Json.Serialization;
using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.Playback;

/// <summary>Settings › Playback, with the Mac app's defaults and allowed values (PlaybackEngine.swift).</summary>
public sealed record PlaybackPreferences(
    bool AutomaticResume = true,
    bool AutoplayNextEpisode = true,
    int UpNextCountdownSeconds = 20,
    int ResumeThresholdSeconds = 0,
    bool PreventSleep = true,
    bool NightMode = false,
    double DefaultRate = 1,
    double DefaultVolume = 1,
    int ControlsHideDelaySeconds = 2,
    int SeekIntervalSeconds = 10,
    string DefaultAudioLanguage = "original",
    string DefaultSubtitleLanguage = "off",
    DialogueBoost DialogueBoost = DialogueBoost.Off,
    VolumeLeveling? VolumeLeveling = null,
    bool FillsScreen = false,
    StreamingQuality StreamingQuality = StreamingQuality.Original,
    IntroSkipping IntroSkipping = IntroSkipping.Button,
    bool UpNextAtCredits = true,
    bool CinemaMode = false,
    bool CinemaAds = true,
    int CinemaTrailers = 2,
    bool PlaySuggestionsAutomatically = false,
    bool ShowGoodNightOnSleepTimer = false,
    string DownloadQuality = ConvertedDownloads.Ask,
    // Settings › Playback › Remove Watched Downloads (off unless turned on).
    bool RemoveWatchedDownloads = false,
    string SubtitleSize = SubtitleAppearance.Medium,
    string SubtitleBackground = SubtitleAppearance.Transparent,
    string SubtitleColor = SubtitleAppearance.White,
    string SubtitleEdge = SubtitleAppearance.Outline,
    string SubtitlePosition = SubtitleAppearance.Bottom,
    // Skip Back has its own step since 28.11.2026; saved settings without it use Skip Forward's.
    int? SeekBackIntervalSeconds = null,
    bool ShowRemainingTime = false,
    bool OpensFullScreen = false,
    // A title started in these hours plays with Sleep leveling; the setting itself stays.
    bool NightSoundAtHours = false,
    int NightSoundFrom = 22,
    int NightSoundUntil = 7,
    double IntroLandingLeadSeconds = 1.0,
    int IntroSkipDelaySeconds = 0,
    bool SoftIntroSkip = true)
{
    [JsonIgnore]
    public VolumeLeveling EffectiveLeveling => VolumeLeveling ?? (NightMode ? Playback.VolumeLeveling.Standard : Playback.VolumeLeveling.Off);
    [JsonIgnore]
    public AudioProcessing AudioProcessing => new(DialogueBoost, EffectiveLeveling);
    [JsonIgnore]
    public SubtitleAppearance Subtitles => new SubtitleAppearance(SubtitleSize, SubtitleBackground, SubtitleColor, SubtitleEdge, SubtitlePosition).Normalized();
    [JsonIgnore]
    public int SeekBackSeconds => SeekBackIntervalSeconds ?? SeekIntervalSeconds;

    /// <summary>The leveling a title starts with: Sleep in the night hours when that is on, else the setting.</summary>
    public VolumeLeveling StartingLeveling(DateTime now) =>
        NightSoundAtHours && NightSound.Within(now.Hour, NightSoundFrom, NightSoundUntil) ? Playback.VolumeLeveling.Sleep : EffectiveLeveling;

    public const string Key = "playback.preferences.v1";
    public static readonly int[] Countdowns = [5, 10, 15, 20, 30];
    public static readonly int[] ResumeThresholds = [0, 30, 60, 120];
    public static readonly int[] HideDelays = [2, 3, 5, 8];
    public static readonly (double Seconds, string Label)[] IntroLandingChoices =
    [
        (0.0, "Right at the End"),
        (0.5, "½ Second Before"),
        (1.0, "1 Second Before"),
        (2.0, "2 Seconds Before"),
        (3.0, "3 Seconds Before"),
    ];
    public static readonly (int Seconds, string Label)[] IntroDelayChoices =
    [
        (0, "The Intro Begins"),
        (1, "1 Second of It"),
        (2, "2 Seconds of It"),
        (3, "3 Seconds of It"),
        (5, "5 Seconds of It"),
    ];
    /// <summary>The default audio and subtitle languages, with their English names, as in every Tarven app.</summary>
    public static readonly (string Code, string Label)[] LanguageChoices =
    [
        ("en", "English"), ("de", "German"), ("fr", "French"), ("es", "Spanish"), ("it", "Italian"),
        ("nl", "Dutch"), ("pt", "Portuguese"), ("pl", "Polish"), ("sv", "Swedish"), ("da", "Danish"),
        ("no", "Norwegian"), ("fi", "Finnish"), ("tr", "Turkish"), ("ru", "Russian"), ("ja", "Japanese"),
        ("ko", "Korean"), ("zh", "Chinese"), ("ar", "Arabic"),
    ];
    public static readonly string[] Languages = [.. LanguageChoices.Select(choice => choice.Code)];

    /// <summary>Values outside the allowed choices fall back to the defaults, as on the Mac.</summary>
    public PlaybackPreferences Normalized()
    {
        var defaults = new PlaybackPreferences();
        return this with
        {
            DialogueBoost = Enum.IsDefined(DialogueBoost) ? DialogueBoost : Playback.DialogueBoost.Off,
            StreamingQuality = Enum.IsDefined(StreamingQuality) ? StreamingQuality : Playback.StreamingQuality.Original,
            IntroSkipping = Enum.IsDefined(IntroSkipping) ? IntroSkipping : Playback.IntroSkipping.Button,
            CinemaTrailers = Math.Clamp(CinemaTrailers, 0, 3),
            VolumeLeveling = Enum.IsDefined(EffectiveLeveling) ? EffectiveLeveling : Playback.VolumeLeveling.Off,
            NightMode = Enum.IsDefined(EffectiveLeveling) && EffectiveLeveling != Playback.VolumeLeveling.Off,
            UpNextCountdownSeconds = Countdowns.Contains(UpNextCountdownSeconds) ? UpNextCountdownSeconds : defaults.UpNextCountdownSeconds,
            ResumeThresholdSeconds = ResumeThresholds.Contains(ResumeThresholdSeconds) ? ResumeThresholdSeconds : 0,
            DefaultRate = PlayerPolicy.Rates.Contains(DefaultRate) ? DefaultRate : 1,
            DefaultVolume = Math.Clamp(DefaultVolume, 0, 1),
            ControlsHideDelaySeconds = HideDelays.Contains(ControlsHideDelaySeconds) ? ControlsHideDelaySeconds : 2,
            SeekIntervalSeconds = Math.Clamp(SeekIntervalSeconds / 5 * 5, 5, 60),
            SeekBackIntervalSeconds = Math.Clamp(SeekBackSeconds / 5 * 5, 5, 60),
            NightSoundFrom = Math.Clamp(NightSoundFrom, 0, 23),
            NightSoundUntil = Math.Clamp(NightSoundUntil, 0, 23),
            DefaultAudioLanguage = DefaultAudioLanguage == "original" || Languages.Contains(DefaultAudioLanguage) ? DefaultAudioLanguage : "original",
            DefaultSubtitleLanguage = DefaultSubtitleLanguage == "off" || Languages.Contains(DefaultSubtitleLanguage) ? DefaultSubtitleLanguage : "off",
            DownloadQuality = ConvertedDownloads.Choices.Any(choice => choice.Value == DownloadQuality) ? DownloadQuality : ConvertedDownloads.Ask,
            SubtitleSize = Subtitles.Size,
            SubtitleBackground = Subtitles.Background,
            SubtitleColor = Subtitles.Color,
            SubtitleEdge = Subtitles.Edge,
            SubtitlePosition = Subtitles.Position,
            IntroLandingLeadSeconds = double.IsFinite(IntroLandingLeadSeconds) ? Math.Clamp(IntroLandingLeadSeconds, 0, 5) : 1.0,
            IntroSkipDelaySeconds = Math.Clamp(IntroSkipDelaySeconds, 0, 10),
        };
    }

    public static PlaybackPreferences Load(ISettingsStore store)
    {
        try
        {
            return (store.Read<PlaybackPreferences>(Key) ?? new PlaybackPreferences()).Normalized();
        }
        catch (JsonException)
        {
            return new PlaybackPreferences();
        }
    }

    public void Save(ISettingsStore store) => store.Write(Key, Normalized());
}

/// <summary>
/// Remembered audio and subtitle choices, per profile, as on the Mac: the series' own choice first,
/// then the last choice made anywhere, then the default language. At most 300 series are kept.
/// </summary>
public sealed class TrackMemory(ISettingsStore store, Guid profileId)
{
    public const int MaximumSeries = 300;

    private string AudioKey => $"playback.preferredAudioTrack.{profileId}";

    private string SubtitleKey => $"playback.preferredSubtitleTrack.{profileId}";

    private string SeriesKey => $"playback.seriesTrackChoices.{profileId}.v1";

    public TrackChoice? LastAudio => store.Read<TrackChoice>(AudioKey);

    public TrackChoice? LastSubtitle => store.Read<TrackChoice>(SubtitleKey);

    public SeriesChoice? ForSeries(Guid? seriesId) =>
        seriesId is { } id ? store.Read<List<SeriesChoice>>(SeriesKey)?.FirstOrDefault(choice => choice.SeriesId == id) : null;

    public void RememberAudio(MediaTrack track, Guid? seriesId)
    {
        var choice = new TrackChoice(track.Language, track.Name, Off: false);
        store.Write(AudioKey, choice);
        UpdateSeries(seriesId, current => current with { Audio = choice });
    }

    public void RememberSubtitle(MediaTrack? track, Guid? seriesId)
    {
        var choice = track is null ? new TrackChoice(null, null, Off: true) : new TrackChoice(track.Language, track.Name, Off: false);
        store.Write(SubtitleKey, choice);
        UpdateSeries(seriesId, current => current with { Subtitle = choice });
    }

    /// <summary>"Forget Track Choices" in Settings › Playback.</summary>
    public void Forget()
    {
        store.Remove(AudioKey);
        store.Remove(SubtitleKey);
        store.Remove(SeriesKey);
    }

    private void UpdateSeries(Guid? seriesId, Func<SeriesChoice, SeriesChoice> change)
    {
        if (seriesId is not { } id) return;
        var list = store.Read<List<SeriesChoice>>(SeriesKey) ?? [];
        var existing = list.FirstOrDefault(choice => choice.SeriesId == id) ?? new SeriesChoice(id, null, null);
        list.RemoveAll(choice => choice.SeriesId == id);
        list.Insert(0, change(existing));
        if (list.Count > MaximumSeries) list.RemoveRange(MaximumSeries, list.Count - MaximumSeries);
        store.Write(SeriesKey, list);
    }

    /// <summary>
    /// The track to choose: exact language and name first, then language only. Without any memory,
    /// the default language applies ("original" keeps the file's default audio, "off" no subtitles).
    /// </summary>
    public static MediaTrack? Pick(IReadOnlyList<MediaTrack> tracks, TrackChoice? remembered, string defaultLanguage)
    {
        if (remembered is { Off: true }) return null;
        if (remembered is { } choice)
        {
            var exact = tracks.FirstOrDefault(t => Same(t.Language, choice.Language) && t.Name == choice.Name);
            if (exact is not null) return exact;
            var language = tracks.Where(t => !t.IsForced).FirstOrDefault(t => choice.Language is not null && Same(t.Language, choice.Language));
            if (language is not null) return language;
        }
        if (defaultLanguage is "original" or "off") return null;
        return tracks.Where(t => !t.IsForced).FirstOrDefault(t => Same(t.Language, defaultLanguage));
    }

    /// <summary>Language codes from VLC ("eng", "ger") and settings ("en", "de") compare equal.</summary>
    public static bool Same(string? left, string? right) => left is not null && right is not null && Normalize(left) == Normalize(right);

    public static string Normalize(string code) => code.Trim().ToLowerInvariant() switch
    {
        "eng" or "en" or "english" => "en",
        "deu" or "ger" or "de" or "german" or "deutsch" => "de",
        "fra" or "fre" or "fr" or "french" => "fr",
        "spa" or "es" or "spanish" => "es",
        "ita" or "it" or "italian" => "it",
        "jpn" or "ja" or "japanese" => "ja",
        "nld" or "dut" or "nl" or "dutch" => "nl",
        "por" or "pt" or "portuguese" => "pt",
        "pol" or "pl" or "polish" => "pl",
        "swe" or "sv" or "swedish" => "sv",
        "dan" or "da" or "danish" => "da",
        "nor" or "nob" or "nno" or "nb" or "nn" or "no" or "norwegian" => "no",
        "fin" or "fi" or "finnish" => "fi",
        "tur" or "tr" or "turkish" => "tr",
        "rus" or "ru" or "russian" => "ru",
        "kor" or "ko" or "korean" => "ko",
        "zho" or "chi" or "zh" or "chinese" => "zh",
        "ara" or "ar" or "arabic" => "ar",
        var other => other.Split('-', '_')[0],
    };
}

/// <summary>Night Sound at Set Hours: whether an hour lies in the night window, across midnight too.</summary>
public static class NightSound
{
    /// <summary>Equal hours mean never.</summary>
    public static bool Within(int hour, int from, int until) =>
        from != until && (from < until ? hour >= from && hour < until : hour >= from || hour < until);
}

/// <summary>What the player does while an episode's intro plays (Mac: IntroSkipping).</summary>
public enum IntroSkipping
{
    /// <summary>Nothing is offered; the intro plays.</summary>
    Off,
    /// <summary>A Skip Intro button is offered while the intro plays.</summary>
    Button,
    /// <summary>The intro is skipped without asking, once per episode.</summary>
    Automatic,
}

public sealed record TrackChoice(string? Language, string? Name, bool Off);

public sealed record SeriesChoice(Guid SeriesId, TrackChoice? Audio, TrackChoice? Subtitle);
