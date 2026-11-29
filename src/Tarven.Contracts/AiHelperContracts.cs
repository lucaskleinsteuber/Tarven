namespace Tarven.Contracts;

/// <summary>
/// Where the server's AI subtitles run ("ai-helper-v1"): on the server itself, or on a Mac or
/// Linux PC with Tarven (the AI helper), which fetches the work over its own connection. The
/// owner's own service (<see cref="AiServiceSettings"/>) comes before both when it is chosen.
/// </summary>
public static class AiPlaces
{
    public const string Server = "server";
    public const string Helper = "helper";
}

/// <summary>Settings › Server › AI for the owner.</summary>
/// <param name="SpeechPlace">"server" or "helper".</param>
/// <param name="TranslationPlace">"server" or "helper".</param>
/// <param name="HelperDeviceId">The one device that does the work; null lets any helper that is on do it.</param>
/// <param name="ServerFallback">If the helper hasn't been there for a day, the server does the work itself.</param>
/// <param name="Helpers">The Mac and Linux PCs that offered to help.</param>
public sealed record AiPlaceSettings(
    string SpeechPlace,
    string TranslationPlace,
    Guid? HelperDeviceId,
    bool ServerFallback,
    IReadOnlyList<AiHelperDevice> Helpers);

public sealed record UpdateAiPlaceRequest(string SpeechPlace, string TranslationPlace, Guid? HelperDeviceId, bool ServerFallback);

/// <summary>A Mac or Linux PC that offered to do AI work, and what it has.</summary>
/// <param name="DeviceId">Its device session, as in Settings › Profiles and Devices.</param>
/// <param name="Online">It asked for work in the last two minutes.</param>
/// <param name="SpeechModels">Speech models it has downloaded ("small", "large-v3-turbo-q5_0").</param>
/// <param name="TranslationModels">Translation models it has downloaded ("qwen3.5-4b").</param>
/// <param name="Acceleration">"metal" for an Apple graphics chip, else "cpu".</param>
public sealed record AiHelperDevice(
    Guid DeviceId,
    string Name,
    string? Platform,
    DateTimeOffset LastSeenAt,
    bool Online,
    IReadOnlyList<string> SpeechModels,
    IReadOnlyList<string> TranslationModels,
    string? Acceleration);

/// <summary>What a helper app sends while it is willing to work.</summary>
/// <param name="Accepting">False while it shouldn't work now (on battery, or turned off), so the server waits.</param>
public sealed record AiHelperHeartbeat(
    IReadOnlyList<string> SpeechModels,
    IReadOnlyList<string> TranslationModels,
    bool Accepting,
    string? Acceleration = null);

/// <summary>A model a helper may download, exactly as the server would: the same pinned file.</summary>
public sealed record AiHelperModel(string Kind, string Name, string Label, Uri Source, long Bytes, string Sha256, string Description);

/// <summary>The server's answer to a heartbeat.</summary>
/// <param name="Chosen">Whether this device may take work now.</param>
/// <param name="Wanted">The models the server's settings ask for ("speech", "translation").</param>
public sealed record AiHelperStatus(bool Chosen, IReadOnlyList<string> Wanted, IReadOnlyList<AiHelperModel> Catalog);

/// <summary>
/// One piece of work for a helper. "chat": translate with <see cref="System"/> and <see cref="User"/>
/// (an OpenAI-style chat). "speech": the sound is fetched from …/work/{id}/audio as 16 kHz mono
/// 16-bit PCM, little-endian, and the words come back with their times.
/// </summary>
public sealed record AiHelperWork(Guid Id, string Kind, string? System, string? User, string? Language, int? Samples);

public sealed record AiHelperWord(string Text, double Start, double End);

/// <summary>The answer to a piece of work: the reply text, the heard words, or why it failed.</summary>
public sealed record AiHelperResult(string? Content, IReadOnlyList<AiHelperWord>? Words, string? Error);
