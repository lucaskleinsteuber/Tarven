namespace Tarven.Contracts;

/// <summary>What an AI task does with a title: write subtitles from its speech, or translate subtitles it has.</summary>
public enum AiTaskKind
{
    Speech,
    Translate,
}

/// <summary>
/// AI subtitles for a movie, an episode, a season or a whole series ("ai-tasks-v1", owner,
/// 30.11.2026: "I want to give it tasks"). The server looks at each title and queues it for
/// speech recognition or translation; titles that already have subtitles in the language are left
/// out unless <paramref name="IncludeTitlesWithSubtitles"/> is set.
/// </summary>
/// <param name="MediaId">A movie, an episode or a series.</param>
/// <param name="SeasonNumber">For a series: only this season.</param>
/// <param name="Language">The spoken language (Speech) or the language to translate into (Translate), two letters.</param>
/// <param name="SourceLanguage">Translate: the subtitles to translate from; null takes English, then any other.</param>
public sealed record StartAiTaskRequest(
    Guid MediaId,
    AiTaskKind Kind,
    string Language,
    int? SeasonNumber = null,
    string? SourceLanguage = null,
    bool IncludeTitlesWithSubtitles = false,
    TranslationQuality Quality = TranslationQuality.Fast);

/// <param name="Queued">Titles queued now.</param>
/// <param name="Skipped">Titles left out, with why (already has subtitles, no subtitles to translate, already queued).</param>
public sealed record StartAiTaskResponse(int Queued, IReadOnlyList<AiTaskSkip> Skipped);

public sealed record AiTaskSkip(string Title, string Reason);

/// <summary>One title's AI work, as the task list shows it.</summary>
/// <param name="State">waiting, working, saving, done, inSync, failed, cancelled or skipped.</param>
/// <param name="Progress">0 to 1.</param>
/// <param name="PausedBecause">While paused: "playback" (someone watches) or "owner" (Pause All).</param>
public sealed record AiTaskItem(
    Guid MediaId,
    string Title,
    AiTaskKind Kind,
    string Language,
    string State,
    double Progress,
    bool PausedForPlayback,
    string? Message,
    string? PausedBecause = null);

/// <summary>
/// The task list: everything queued, working and recently finished, and who does the work.
/// </summary>
/// <param name="Worker">The computer doing the work now: "server", or the AI helper's name.</param>
/// <param name="Preparing">Titles the server is still looking at before queuing them.</param>
/// <param name="Paused">Pause All is on: nothing is worked on until Resume.</param>
public sealed record AiTasksResponse(IReadOnlyList<AiTaskItem> Items, string SpeechWorker, string TranslationWorker, int Preparing,
    bool Paused = false);

/// <summary>
/// A rule for new titles: when a movie or episode arrives, the server queues this task for it
/// (unless it already has subtitles in the language).
/// </summary>
public sealed record AiTaskRule(AiTaskKind Kind, string Language, string? SourceLanguage, bool Movies, bool Episodes,
    TranslationQuality Quality = TranslationQuality.Fast);

public sealed record AiTaskRules(IReadOnlyList<AiTaskRule> Rules);
