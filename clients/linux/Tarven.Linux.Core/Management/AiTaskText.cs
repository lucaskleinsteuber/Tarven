using System.Globalization;
using Tarven.Contracts;

namespace Tarven.Linux.Core.Management;

/// <summary>How AI subtitle tasks ("ai-tasks-v1") read in Settings › AI Subtitles, as on the Mac.</summary>
public static class AiTaskText
{
    public static bool Active(AiTaskItem item) => item.State is "waiting" or "working" or "saving";

    public static string Worker(string value) => value == "server" ? "This server" : value;

    /// <summary>"Speech → German" or "Translate → German".</summary>
    public static string What(AiTaskItem item) =>
        $"{(item.Kind == AiTaskKind.Speech ? "Speech" : "Translate")} → {SubtitleLanguages.Name(item.Language)}";

    public static string State(AiTaskItem item) => item.State switch
    {
        "waiting" => item.PausedBecause is null ? "Waiting" : "Paused",
        "working" => item.PausedBecause is null
            ? string.Create(CultureInfo.InvariantCulture, $"{(int)Math.Round(Math.Clamp(item.Progress, 0, 1) * 100)} %") : "Paused",
        "saving" => "Saving",
        "done" => "Done",
        "inSync" => "Already Fits",
        "failed" => "Failed",
        "cancelled" => "Stopped",
        "skipped" => "Left Out",
        _ => item.State,
    };

    /// <summary>Why a task waits, or what the server said.</summary>
    public static string? Detail(AiTaskItem item)
    {
        if (Active(item) && item.PausedBecause == "owner") return "Waits until you choose Resume.";
        if (Active(item) && (item.PausedBecause == "playback" || item.PausedForPlayback)) return "Waits while someone watches.";
        return item.Message;
    }

    /// <summary>A rule in words: "Translate English subtitles into German for new movies and episodes".</summary>
    public static string Rule(AiTaskRule rule)
    {
        var titles = rule.Movies && rule.Episodes ? "new movies and episodes" : rule.Movies ? "new movies" : "new episodes";
        var language = SubtitleLanguages.Name(rule.Language);
        if (rule.Kind == AiTaskKind.Speech) return $"Write {language} subtitles from speech for {titles}";
        var source = rule.SourceLanguage is { } code ? SubtitleLanguages.Name(code) : "other";
        return $"Translate {source} subtitles into {language} for {titles}{(rule.Quality == TranslationQuality.Accurate ? ", accurately" : "")}";
    }

    /// <summary>The sheet's first "Into" or spoken language: this computer's language where Tarven offers it, else English.</summary>
    public static string PreferredLanguage(string? uiLanguage = null)
    {
        var code = uiLanguage ?? CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
        return Playback.PlaybackPreferences.LanguageChoices.Any(choice => choice.Code == code) ? code : "en";
    }

    /// <summary>English into English would refuse to start: "Into" moves to the first other language, as on the Mac.</summary>
    public static string TranslationTarget(string language, string from) =>
        language != from ? language : Playback.PlaybackPreferences.LanguageChoices.First(choice => choice.Code != from).Code;

    /// <summary>What a title menu's sheet sends to POST /api/v1/server/ai/tasks.</summary>
    public static StartAiTaskRequest StartRequest(Guid mediaId, AiTaskKind kind, string language, int? seasonNumber,
        bool anySource, string source, bool includeTitlesWithSubtitles, TranslationQuality quality) =>
        new(mediaId, kind, language, seasonNumber,
            kind == AiTaskKind.Translate && !anySource ? source : null,
            includeTitlesWithSubtitles,
            kind == AiTaskKind.Translate ? quality : TranslationQuality.Fast);

    /// <summary>Start waits for two different languages unless any language may be translated.</summary>
    public static bool CanStart(AiTaskKind kind, bool anySource, string source, string language) =>
        kind != AiTaskKind.Translate || anySource || source != language;

    /// <summary>What the sheet says once the server queued the work.</summary>
    public static string Queued(StartAiTaskResponse response)
    {
        ArgumentNullException.ThrowIfNull(response);
        if (response.Queued == 1) return "Queued. Follow it in Settings › AI Subtitles.";
        if (response.Queued > 1) return $"{response.Queued} titles queued. Follow them in Settings › AI Subtitles.";
        var reasons = response.Skipped.Select(skip => skip.Reason).Where(reason => !string.IsNullOrWhiteSpace(reason)).Distinct().Take(2).ToList();
        return reasons.Count == 0 ? "Nothing was queued." : $"Nothing was queued: {string.Join(" ", reasons)}";
    }
}
