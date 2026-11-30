namespace Tarven.Contracts;

/// <summary>Which engine does the work: the one Tarven ships, or the owner's own service in the home network.</summary>
public enum AiEngineMode
{
    BuiltIn,
    Service,
}

/// <summary>
/// The owner's own AI service for speech or translation ("speech-own-model-v1",
/// "subtitle-translation-v1"): an OpenAI-compatible address in the home network such as Ollama,
/// LM Studio or llama.cpp's server. The key is kept on the server and never sent back.
/// </summary>
/// <param name="Model">The model name the service is asked for, such as "qwen3.5:2b".</param>
public sealed record AiServiceSettings(AiEngineMode Mode, string? Address, string? Model, bool HasKey);

/// <param name="ApiKey">A new key; null keeps the saved one.</param>
/// <param name="RemoveKey">Forget the saved key.</param>
public sealed record UpdateAiServiceRequest(AiEngineMode Mode, string? Address, string? Model, string? ApiKey = null, bool RemoveKey = false);

/// <summary>
/// Settings › Server › Translation for the owner: the built-in model (llama.cpp with a small Qwen),
/// an own model file, or an own service.
/// </summary>
/// <param name="Available">Whether llama.cpp is installed beside the server.</param>
/// <param name="Model">The downloaded model's name ("own" for a model from the owner's address), or null.</param>
/// <param name="Ready">Whether a translation can start now.</param>
/// <param name="Hardware">With "server-hardware-v1": what the server runs on.</param>
/// <param name="Advice">With "server-hardware-v1": a hint when this machine is slow for it, such as
/// suggesting a Mac or Linux PC with Tarven; null when it does well.</param>
public sealed record ServerTranslationSettings(
    bool Available,
    string? Model,
    long ModelBytes,
    SpeechModelDownload? Downloading,
    string? DownloadError,
    IReadOnlyList<SpeechModelChoice> Models,
    AiServiceSettings Service,
    bool Ready,
    IReadOnlyList<TranslationJobStatus> Jobs,
    ServerHardwareInfo? Hardware = null,
    string? Advice = null);

/// <summary>A built-in model by <paramref name="Name"/>, or the owner's own model file from <paramref name="Address"/>.</summary>
public sealed record DownloadModelRequest(string? Name, string? Address = null);

public enum TranslationJobState
{
    Waiting,
    Translating,
    Saving,
    Done,
    Failed,
    Cancelled,
}

/// <param name="SubtitleIndex">The subtitle track (as in the stream's list) that is translated.</param>
/// <param name="TargetLanguage">Two letters, such as "de".</param>
/// <param name="Progress">Share of the lines translated, 0 to 1.</param>
public sealed record TranslationJobStatus(
    Guid MediaId,
    string Title,
    int SubtitleIndex,
    string TargetLanguage,
    TranslationJobState State,
    double Progress,
    bool PausedForPlayback,
    string? Message,
    Guid? SubtitleId);

public sealed record MediaTranslationResponse(bool Available, bool Ready, TranslationJobStatus? Job);

/// <summary>
/// How carefully subtitles are translated ("ai-tasks-v1"): Fast asks for about twenty at a time;
/// Accurate asks for eight at a time and shows the model the subtitles just before them, so names
/// and forms of address stay the same, at about half the speed.
/// </summary>
public enum TranslationQuality
{
    Fast,
    Accurate,
}

/// <param name="SourceLanguage">The track's language when the file doesn't say; null lets the model tell.</param>
public sealed record StartTranslationRequest(int SubtitleIndex, string TargetLanguage, string? SourceLanguage = null,
    TranslationQuality Quality = TranslationQuality.Fast);
