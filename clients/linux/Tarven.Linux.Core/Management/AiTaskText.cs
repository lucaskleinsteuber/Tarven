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
}
