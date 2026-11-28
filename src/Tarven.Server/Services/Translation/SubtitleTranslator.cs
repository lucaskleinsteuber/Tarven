using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Tarven.Server.Services.Speech;

namespace Tarven.Server.Services.Translation;

/// <summary>
/// Translates subtitles line by line with a chat model: about twenty numbered subtitles at a time,
/// and the answer must give every number back. A batch that comes back wrong is split and asked
/// again; a single subtitle that still fails keeps its original words. The times always come from
/// the original, so the translation fits exactly where the subtitles were.
/// </summary>
public static partial class SubtitleTranslator
{
    public const int BatchSize = 20;
    private const string LineBreak = " | ";

    public static string Language(string? code)
    {
        if (string.IsNullOrWhiteSpace(code)) return "the original language";
        try { return CultureInfo.GetCultureInfo(code).EnglishName; }
        catch (CultureNotFoundException) { return code; }
    }

    public static string Instructions(string? source, string target) =>
        $"You translate film and TV subtitles from {Language(source)} into {Language(target)}. " +
        "Each input line is one subtitle and starts with its number. Answer with exactly one line per subtitle, " +
        "starting with the same number and a colon, in the same order, and nothing else. Keep \" | \" where a " +
        "subtitle has a line break. Translate naturally and briefly, as subtitles are written; keep names as they are.";

    public static string Numbered(IReadOnlyList<SubtitleCue> cues, int first)
    {
        var text = new StringBuilder();
        for (var index = 0; index < cues.Count; index++)
            text.Append(CultureInfo.InvariantCulture, $"{first + index}: {string.Join(LineBreak, cues[index].Lines)}\n");
        return text.ToString();
    }

    /// <summary>The translated subtitles numbered <paramref name="first"/> onwards, or null when the answer doesn't fit.</summary>
    public static IReadOnlyList<IReadOnlyList<string>>? Parse(string answer, int first, int count)
    {
        var found = new Dictionary<int, string>();
        foreach (var raw in (answer ?? "").Split('\n'))
        {
            var match = LinePattern().Match(raw);
            if (!match.Success || !int.TryParse(match.Groups[1].Value, CultureInfo.InvariantCulture, out var number)) continue;
            var text = match.Groups[2].Value.Trim();
            if (number >= first && number < first + count && text.Length > 0) found.TryAdd(number, text);
        }
        if (found.Count != count) return null;
        return [.. Enumerable.Range(first, count).Select(number => (IReadOnlyList<string>)SplitLines(found[number]))];
    }

    private static string[] SplitLines(string text)
    {
        var lines = text.Split('|', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        return lines.Length <= 2 ? lines : [lines[0], string.Join(' ', lines[1..])];
    }

    /// <summary>
    /// Translates all <paramref name="cues"/>. <paramref name="ask"/> sends instructions and numbered
    /// lines and returns the answer; <paramref name="beforeBatch"/> runs before each request (waiting
    /// while someone watches); <paramref name="progress"/> gets the share done.
    /// </summary>
    public static async Task<IReadOnlyList<SubtitleCue>> TranslateAsync(IReadOnlyList<SubtitleCue> cues, string? source, string target,
        Func<string, string, CancellationToken, Task<string>> ask, Func<CancellationToken, Task> beforeBatch, Action<double> progress,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(cues);
        ArgumentNullException.ThrowIfNull(ask);
        ArgumentNullException.ThrowIfNull(beforeBatch);
        ArgumentNullException.ThrowIfNull(progress);
        var instructions = Instructions(source, target);
        var result = new List<SubtitleCue>(cues.Count);
        for (var start = 0; start < cues.Count; start += BatchSize)
        {
            var batch = cues.Skip(start).Take(BatchSize).ToList();
            result.AddRange(await TranslateBatchAsync(batch, start + 1, instructions, ask, beforeBatch, attempt: 0, cancellationToken));
            progress((double)result.Count / cues.Count);
        }
        return result;
    }

    private static async Task<IReadOnlyList<SubtitleCue>> TranslateBatchAsync(List<SubtitleCue> batch, int first, string instructions,
        Func<string, string, CancellationToken, Task<string>> ask, Func<CancellationToken, Task> beforeBatch, int attempt, CancellationToken cancellationToken)
    {
        await beforeBatch(cancellationToken);
        var answer = await ask(instructions, Numbered(batch, first), cancellationToken);
        if (Parse(answer, first, batch.Count) is { } lines)
            return [.. batch.Select((cue, index) => cue with { Lines = lines[index] })];
        if (batch.Count > 1)
        {
            var half = batch.Count / 2;
            var left = await TranslateBatchAsync(batch[..half], first, instructions, ask, beforeBatch, 0, cancellationToken);
            var right = await TranslateBatchAsync(batch[half..], first + half, instructions, ask, beforeBatch, 0, cancellationToken);
            return [.. left, .. right];
        }
        // One subtitle the model can't answer properly is asked once more, then kept as it was.
        return attempt == 0
            ? await TranslateBatchAsync(batch, first, instructions, ask, beforeBatch, 1, cancellationToken)
            : batch;
    }

    [GeneratedRegex(@"^\s*(\d+)\s*[:.)\]]\s*(.*)$")]
    private static partial Regex LinePattern();
}
