using System.Globalization;
using Tarven.Contracts;

namespace Tarven.Linux.Core.Management;

/// <summary>How a speech job on the server reads in the app.</summary>
public static class SpeechText
{
    public static bool Running(SpeechJobStatus? job) => job?.State is SpeechJobState.Waiting or SpeechJobState.Listening or SpeechJobState.Saving;

    public static string Line(SpeechJobStatus? job)
    {
        if (job is null) return "";
        var percent = Math.Round(job.Progress * 100).ToString(CultureInfo.InvariantCulture) + " %";
        return job.State switch
        {
            SpeechJobState.Waiting => "Waiting for the server…",
            SpeechJobState.Listening => job.PausedForPlayback ? $"Paused while someone watches · {percent} heard" : $"Listening… {percent} heard",
            SpeechJobState.Saving => "Saving the subtitles…",
            SpeechJobState.Done => job.Message ?? "Saved.",
            SpeechJobState.AlreadyInSync => job.Message ?? "These subtitles already fit the speech.",
            SpeechJobState.Failed => job.Message ?? "The server couldn't listen to this title.",
            _ => "Stopped.",
        };
    }

    public static string Bytes(long value) => value >= 1_000_000_000
        ? (value / 1e9).ToString("0.0", CultureInfo.InvariantCulture) + " GB"
        : Math.Round(value / 1e6).ToString(CultureInfo.InvariantCulture) + " MB";
}

/// <summary>
/// How a speech or translation model reads in the server's choices ("server-hardware-v1"): the one
/// that suits this server is marked "Recommended here", each has a rough time per episode, and one
/// that needs more memory than the server has is a warning.
/// </summary>
public static class ModelChoiceText
{
    public const string RecommendedHere = "Recommended here";

    public static bool IsRecommended(SpeechModelChoice model) => model.Fit == "recommended";

    public static bool IsTooBig(SpeechModelChoice model) => model.Fit == "tooBig";

    /// <summary>"Large Turbo · Recommended here · About 10 minutes per episode".</summary>
    public static string Heading(SpeechModelChoice model)
    {
        var parts = new List<string> { model.Label };
        if (IsRecommended(model)) parts.Add(RecommendedHere);
        if (!string.IsNullOrWhiteSpace(model.Estimate)) parts.Add(model.Estimate);
        return string.Join(" · ", parts);
    }

    /// <summary>The warning for a model too big for this server, or null.</summary>
    public static string? Warning(SpeechModelChoice model) => IsTooBig(model)
        ? "Needs more memory than this server has. It may not load or be very slow."
        : null;

    /// <summary>The model to preselect: the recommended one, else <paramref name="fallback"/>.</summary>
    public static string Preselected(IReadOnlyList<SpeechModelChoice> models, string fallback) =>
        models.FirstOrDefault(IsRecommended)?.Name ?? fallback;
}
