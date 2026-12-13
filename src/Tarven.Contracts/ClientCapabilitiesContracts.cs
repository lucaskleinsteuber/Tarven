namespace Tarven.Contracts;

public static class ServerFeatures
{
    /// <summary>Catalog lists accept pages of up to this many entries ("catalog-pages-500-v1").</summary>
    public const int MaximumCatalogPageSize = 500;

    public static IReadOnlyList<string> All { get; } = Array.AsReadOnly(new[]
    {
        "library-state-v1", "server-readiness-v1", "device-authorization-v1", "artwork-variants-v1",
        "catalog-pages-500-v1", PreviewStreams, WebApp, ProfilePersonalization, AgeLimits,
        WebPairingCode, CinemaTrailers, YearWrapped, MonthlyWrapped, MediaSegments, ServerSpeech, Suggestions,
        ScreenTime, Wishes, Security, ServerPerformance, PowerNow, FileChecks, People, SetupCode,
        SubtitleTranslation, SpeechOwnModel, DeviceRequests, ServerHardware, HouseholdLanguages, SetupAssistant, AiHelper,
        ProfilePreferences, FolderBrowser, AiTasks, LinuxNetwork, ProfileSessionsRenew,
        ScanSummaryDetails, LocalBackupRestore,
    });

    /// <summary>
    /// Completed library scans list up to 20 newly added titles (`addedTitles`) and storage
    /// locations report how many files need review (`pendingReviewFiles`) ("scan-summary-details-v1").
    /// </summary>
    public const string ScanSummaryDetails = "scan-summary-details-v1";

    /// <summary>
    /// `GET /api/v1/server/backups?details=true` reports backup health and next scheduled run, and
    /// `POST /api/v1/server/backups/{name}/restore` stages and restarts into a local database
    /// backup ("local-backup-restore-v1").
    /// </summary>
    public const string LocalBackupRestore = "local-backup-restore-v1";

    /// <summary>
    /// A profile session stays open while it is used ("profile-sessions-renew-v1"): it ends
    /// 12 hours after the profile's last request, when the device ends it or when the server
    /// stops. The expiry in the unlock response is only the first deadline, so apps don't close
    /// the profile on their own clock; they choose a profile again when the server answers 401.
    /// </summary>
    public const string ProfileSessionsRenew = "profile-sessions-renew-v1";

    /// <summary>
    /// The folder browser shows whether each folder can be read and about how many videos it holds,
    /// and GET /api/v1/libraries/folders/drives lists the server's drives with their size and free
    /// space ("folder-browser-v1"). Nothing is written; hidden folders and files' contents stay out.
    /// </summary>
    public const string FolderBrowser = "folder-browser-v1";

    /// <summary>
    /// Sidebar and Home choices follow the profile to every app ("profile-preferences-v1"):
    /// GET and PUT /api/v1/profile/preferences, a small document with known fields only, written
    /// by the profile itself. A field left out (null) keeps what is stored.
    /// </summary>
    public const string ProfilePreferences = "profile-preferences-v1";

    /// <summary>
    /// A Mac or Linux PC with Tarven does the server's speech recognition and translation
    /// ("ai-helper-v1"): GET/PUT /api/v1/server/ai for the owner; the helper app sends
    /// /api/v1/ai/helper/heartbeat, long-polls /poll, fetches /work/{id}/audio and posts /work/{id}/result.
    /// </summary>
    public const string AiHelper = "ai-helper-v1";

    /// <summary>
    /// AI subtitles for a season or a whole series, a task list with progress and rules for new
    /// titles ("ai-tasks-v1"): GET/POST /api/v1/server/ai/tasks, POST …/tasks/pause and …/resume,
    /// DELETE /api/v1/server/ai/tasks/{mediaId}?kind=, translation quality Fast or Accurate,
    /// GET/PUT /api/v1/server/ai/rules.
    /// </summary>
    public const string AiTasks = "ai-tasks-v1";

    /// <summary>
    /// A Linux package server changes its name, home network access, port and tarven.local from an
    /// app ("linux-network-v1"): POST /api/v1/server/operations/network tries them and
    /// /operations/{id}/confirm keeps them, as on a Mac host; the server's addresses are in
    /// GET /api/v1/server/addresses.
    /// </summary>
    public const string LinuxNetwork = "linux-network-v1";

    /// <summary>
    /// The household's audio and subtitle languages ("household-languages-v1"):
    /// GET /api/v1/household/languages for every signed-in device, PUT /api/v1/server/languages
    /// for the owner. A new app starts with them.
    /// </summary>
    public const string HouseholdLanguages = "household-languages-v1";

    /// <summary>
    /// The browser's setup assistant can choose power, updates (Beta Versions:
    /// PUT /api/v1/server/updates/channel), languages and where AI subtitles run ("setup-assistant-v1").
    /// </summary>
    public const string SetupAssistant = "setup-assistant-v1";

    /// <summary>
    /// The owner sees what the server runs on and which speech and translation models suit it
    /// ("server-hardware-v1"): Hardware, Advice, and each model's Fit and Estimate.
    /// </summary>
    public const string ServerHardware = "server-hardware-v1";

    /// <summary>
    /// Devices waiting to be let in are listed for the owner ("device-requests-v1"):
    /// GET /api/v1/server/device-pairings, then approve or deny by id. A new app asks and the owner
    /// allows it in the browser or another app, comparing the code the device shows.
    /// </summary>
    public const string DeviceRequests = "device-requests-v1";

    /// <summary>
    /// Subtitles translated on the server ("subtitle-translation-v1", docs/develop/CLIENT_PROTOCOL.md):
    /// a small Qwen model through llama.cpp, the owner's own model file, or an own service in the
    /// home network. Saved as "German · Translated".
    /// </summary>
    public const string SubtitleTranslation = "subtitle-translation-v1";

    /// <summary>
    /// Speech recognition with the owner's own whisper.cpp model file or own service in the home
    /// network, and the Large v3 Turbo model ("speech-own-model-v1").
    /// </summary>
    public const string SpeechOwnModel = "speech-own-model-v1";

    /// <summary>
    /// Intro and credits times found by the server come with the playback ticket and can be
    /// corrected ("media-segments-v2", docs/develop/CLIENT_PROTOCOL.md). "media-segments-v1" was removed in
    /// 1.7.9 and is never reported again.
    /// </summary>
    public const string MediaSegments = "media-segments-v2";

    /// <summary>A profile's year as slides with cheeky lines ("year-wrapped-v1", docs/develop/CLIENT_PROTOCOL.md).</summary>
    public const string YearWrapped = "year-wrapped-v1";

    /// <summary>
    /// Wrapped for one month, ready from the 2nd of the following month ("monthly-wrapped-v1",
    /// docs/develop/CLIENT_PROTOCOL.md).
    /// </summary>
    public const string MonthlyWrapped = "monthly-wrapped-v1";

    /// <summary>
    /// The browser app signs in with the pairing code from the main device, like every other
    /// client ("web-pairing-code-v1").
    /// </summary>
    public const string WebPairingCode = "web-pairing-code-v1";

    /// <summary>
    /// Trailers of films the profile has not watched yet, for a film's pre-show in cinema mode
    /// ("cinema-trailers-v1", docs/develop/CLIENT_PROTOCOL.md).
    /// </summary>
    public const string CinemaTrailers = "cinema-trailers-v1";

    /// <summary>
    /// Subtitles from speech and Sync to Speech on the server with whisper.cpp ("server-speech-v1"):
    /// GET /api/v1/media/{id}/speech says whether it is installed and has a model.
    /// </summary>
    public const string ServerSpeech = "server-speech-v1";

    /// <summary>
    /// Suggestions of what to watch next ("suggestions-v1"): GET /api/v1/media/{id}/suggestions and
    /// Home's "Because You Watched" rails, each suggestion with its reason.
    /// </summary>
    public const string Suggestions = "suggestions-v1";

    /// <summary>Display names and profile pictures ("profile-personalization-v1").</summary>
    public const string ProfilePersonalization = "profile-personalization-v1";

    /// <summary>Children's profiles limited by FSK age, with per-title exceptions ("age-limits-v1").</summary>
    public const string AgeLimits = "age-limits-v1";

    /// <summary>Bedtime, a daily limit and "one more episode" for children's profiles ("screen-time-v1", docs/server/SCREEN_TIME.md).</summary>
    public const string ScreenTime = "screen-time-v1";

    /// <summary>Security log, new-device alerts, the block list and Face ID / Touch ID for management ("security-v1").</summary>
    public const string Security = "security-v1";

    /// <summary>Response times and slow queries measured by the server ("server-performance-v1").</summary>
    public const string ServerPerformance = "server-performance-v1";

    /// <summary>
    /// Sleep, Turn Off or Stop Now for the owner in Settings › Power ("power-now-v1"):
    /// `GET /api/v1/server/power/now` lists what this server can do, `POST` does it. Servers from
    /// 2.16.0 to 2.22 offered the same under "automation-v1" (Smart Home, since removed).
    /// </summary>
    public const string PowerNow = "power-now-v1";

    /// <summary>
    /// A new server can be set up from an iPhone or iPad with the setup code from the server
    /// computer ("setup-code-v1"): `POST /api/v1/setup/code` creates the owner and answers with the
    /// device credential, as pairing does. The browser uses the same code through its own route.
    /// </summary>
    public const string SetupCode = "setup-code-v1";

    /// <summary>
    /// The file watch: the server reads every file in the background, finds damaged, unreadable or
    /// silently changed files and reports the drives' health in Library Health ("file-checks-v1",
    /// since server 2.19.0).
    /// </summary>
    public const string FileChecks = "file-checks-v1";

    /// <summary>
    /// People ("people-v1", since server 2.22.0): `GET /api/v1/people` lists the people of the
    /// library with search, and a person's page adds their life and biography from TMDB and the
    /// titles they are known for that the library doesn't have, each ready to wish for.
    /// </summary>
    public const string People = "people-v1";

    /// <summary>Family wishlist ("wishes-v1", docs/server/WISHES.md).</summary>
    public const string Wishes = "wishes-v1";

    /// <summary>
    /// User-created collections, smart lists, franchises, and collection management ("collections-v2").
    /// </summary>
    public const string CollectionsV2 = "collections-v2";

    /// <summary>
    /// Box Sets: collection descriptions, custom/mosaic artwork, sort modes, season and episode members, box progress, next-to-play, provider and editability ("collections-v3").
    /// </summary>
    public const string CollectionsV3 = "collections-v3";

    /// <summary>
    /// Stream reads marked "X-Tarven-Stream-Purpose: preview" have their own concurrency and
    /// request budget, so clients may prepare timeline previews on several decoders.
    /// </summary>
    public const string PreviewStreams = "preview-streams-v1";

    /// <summary>The server serves the browser app and its cookie sign-in (docs/apps/WEB_APP.md).</summary>
    public const string WebApp = "web-app-v1";

    /// <summary>
    /// The server provides a shared per-profile watchlist and navigable cast and crew person pages.
    /// </summary>
    public const string WatchlistAndPeople = "watchlist-people-v1";

    /// <summary>
    /// The server can convert a title live into fragmented MP4 (docs/develop/CLIENT_PROTOCOL.md). It is
    /// only reported when the server found a working ffmpeg, so it is not part of <see cref="All"/>.
    /// </summary>
    public const string LiveConversion = "live-conversion-v1";

    /// <summary>
    /// The server can extract small timeline preview stills and optionally store bounded strips in
    /// its data folder when configured. Reported when the server found a working ffmpeg.
    /// </summary>
    public const string ScrubPreviews = "scrub-previews-v1";

    /// <summary>
    /// A sound track can be read as 16 kHz mono PCM and subtitles written from it saved
    /// (docs/develop/CLIENT_PROTOCOL.md). Reported when the server's ffmpeg can write plain PCM.
    /// </summary>
    public const string SpeechSubtitles = "speech-subtitles-v1";

    /// <summary>
    /// Subtitles a device moved to fit the speech can be saved as a "Synced" copy
    /// (docs/develop/CLIENT_PROTOCOL.md). Reported together with <see cref="SpeechSubtitles"/>.
    /// </summary>
    public const string SubtitleSync = "subtitle-sync-v1";

    /// <summary>
    /// A title can be streamed over HLS in several qualities, converted live and kept in memory
    /// only (docs/develop/CLIENT_PROTOCOL.md). Reported when the server's ffmpeg can encode pictures.
    /// </summary>
    public const string AdaptiveStreaming = "adaptive-streaming-v1";

    /// <summary>
    /// Smaller downloads: the app chooses a quality and the server converts the copy live from the
    /// adaptive-streaming qualities ("converted-downloads-v1", since server 2.20.0). Only the app
    /// keeps it; the server stores nothing.
    /// </summary>
    public const string ConvertedDownloads = "converted-downloads-v1";

    /// <summary>The features this server reports: <see cref="All"/> and those its host provides.</summary>
    public static IReadOnlyList<string> Reported(bool liveConversion, bool speechAudio = false, bool adaptiveStreaming = false)
    {
        if (!liveConversion) return Array.AsReadOnly([.. All, WatchlistAndPeople, CollectionsV2, CollectionsV3]);
        List<string> features = [.. All, WatchlistAndPeople, CollectionsV2, CollectionsV3, LiveConversion, ScrubPreviews];
        if (speechAudio) features.AddRange([SpeechSubtitles, SubtitleSync]);
        if (adaptiveStreaming) features.AddRange([AdaptiveStreaming, ConvertedDownloads]);
        return features.AsReadOnly();
    }
}

public sealed record ClientCapabilitiesResponse(
    int FormatVersion,
    string MinimumClientVersion,
    bool ProfilePins,
    bool OptionalProfilePins,
    bool AtomicProfileEditing,
    bool AutomaticManagementApprovals,
    bool SceneNotes,
    bool TitleAccess,
    IReadOnlyList<string> Capabilities);

/// <summary>Where devices reach the server ("linux-network-v1"): its HTTPS addresses at home, over Tailscale and by name.</summary>
public sealed record ServerAddressesResponse(IReadOnlyList<string> Addresses);

