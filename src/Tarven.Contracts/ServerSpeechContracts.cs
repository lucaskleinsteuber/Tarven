namespace Tarven.Contracts;

/// <summary>A speech model the server can download for its recognizer (whisper.cpp).</summary>
/// <param name="Name">"base", "small", "medium", "large-v3-turbo-q5_0", a translation model, or "own".</param>
/// <param name="Bytes">Its size on disk once downloaded.</param>
/// <param name="Fit">With "server-hardware-v1": "recommended" (the best this machine does well),
/// "fits" or "tooBig" (needs more memory than it has); null on older servers.</param>
/// <param name="Estimate">With "server-hardware-v1": a rough time per episode on this machine, such
/// as "About 10 minutes per episode"; an estimate from its processor, not a measurement.</param>
public sealed record SpeechModelChoice(string Name, string Label, long Bytes, string Description,
    string? Fit = null, string? Estimate = null);

/// <summary>
/// What the server runs on, for choosing a model and where AI work runs ("server-hardware-v1").
/// Only shown to the owner.
/// </summary>
/// <param name="Machine">"macApp" or "linuxApp" (a Mac or Linux PC hosting Tarven in its app),
/// "linuxServer" (the Linux package), "docker" or "server".</param>
/// <param name="MemoryBytes">The memory the server may use (a container's limit in Docker).</param>
/// <param name="Acceleration">"metal" when the models run on an Apple graphics chip, else "cpu".</param>
/// <param name="Summary">For showing, such as "Home server · 4 cores · 8 GB · processor only".</param>
public sealed record ServerHardwareInfo(string Machine, int Cores, long MemoryBytes, string Acceleration, string Summary);

/// <summary>The model download in progress.</summary>
public sealed record SpeechModelDownload(string Name, long ReceivedBytes, long TotalBytes);

/// <summary>
/// Settings › Server › Speech Recognition for the owner ("server-speech-v1"). Without a recognizer
/// (<see cref="Available"/> false) or a model, subtitles from speech aren't offered by the server.
/// </summary>
/// <param name="Available">Whether whisper.cpp is installed beside the server.</param>
/// <param name="Model">The downloaded model's name, or null.</param>
/// <param name="ModelBytes">The downloaded model's size, 0 without one.</param>
public sealed record ServerSpeechSettings(
    bool Available,
    string? Model,
    long ModelBytes,
    SpeechModelDownload? Downloading,
    string? DownloadError,
    IReadOnlyList<SpeechModelChoice> Models,
    IReadOnlyList<SpeechJobStatus> Jobs,
    AiServiceSettings? Service = null,
    bool Ready = false,
    ServerHardwareInfo? Hardware = null,
    string? Advice = null);

/// <param name="Address">With "speech-own-model-v1": the owner's own whisper.cpp model file to download instead.</param>
public sealed record DownloadSpeechModelRequest(string Name, string? Address = null);

/// <summary>What a speech job does: write subtitles from speech, or move existing ones onto it.</summary>
public enum SpeechJobKind
{
    Create,
    Sync,
}

public enum SpeechJobState
{
    Waiting,
    Listening,
    Saving,
    /// <summary>Saved; <see cref="SpeechJobStatus.SubtitleId"/> names the new subtitles.</summary>
    Done,
    /// <summary>Syncing found the subtitles already fit; nothing was saved.</summary>
    AlreadyInSync,
    Failed,
    Cancelled,
}

/// <summary>
/// One title's speech job.
/// </summary>
/// <param name="Language">The spoken language (two letters) the subtitles are written in.</param>
/// <param name="SubtitleIndex">For syncing: the subtitle track (as in the stream's list) that is moved.</param>
/// <param name="Progress">Share of the sound heard, 0 to 1.</param>
/// <param name="Message">What happened, such as "Moved 2.4 s later. Fits 88 % of the speech (was 31 %)."</param>
public sealed record SpeechJobStatus(
    Guid MediaId,
    string Title,
    SpeechJobKind Kind,
    string Language,
    int? SubtitleIndex,
    SpeechJobState State,
    double Progress,
    bool PausedForPlayback,
    string? Message,
    Guid? SubtitleId);

/// <summary>A title's speech state: whether the server can listen, and its job if it has one.</summary>
public sealed record MediaSpeechResponse(bool Available, bool ModelReady, SpeechJobStatus? Job);

/// <param name="AudioIndex">The sound track to listen to; null takes the default one.</param>
public sealed record StartSpeechJobRequest(SpeechJobKind Kind, string Language, int? AudioIndex = null, int? SubtitleIndex = null);
