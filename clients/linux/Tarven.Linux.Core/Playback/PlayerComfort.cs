using System.Globalization;
using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.Playback;

/// <summary>
/// "Still watching?", as in every Tarven app: after this many titles that started by themselves
/// while nobody touched the player, the next one waits for an answer. A viewer who fell asleep keeps
/// their place, and the server can rest.
/// </summary>
public static class StillWatching
{
    public const int After = 2;

    public static bool Due(int unattendedTitles) => unattendedTitles >= After;
}

/// <summary>
/// Subtitles › Earlier or Later: half a second per step, at most 30 seconds either way, kept on this
/// PC for each title (the newest 200).
/// </summary>
public static class SubtitleTimingNudge
{
    public const double Step = 0.5;
    public const double Limit = 30;
    public const string StorageKey = "subtitleTimings";
    public const int MaximumKept = 200;

    public static double Moved(double current, double step) =>
        Math.Clamp(Math.Round((current + step) * 10) / 10, -Limit, Limit);

    /// <summary>"Subtitles 1.5 s later", "Subtitles 0.5 s earlier" or "Subtitles on time".</summary>
    public static string Label(double seconds) => seconds == 0
        ? "Subtitles on time"
        : $"Subtitles {Math.Abs(seconds).ToString("0.0", CultureInfo.InvariantCulture)} s {(seconds > 0 ? "later" : "earlier")}";

    public static double Stored(ISettingsStore store, Guid mediaId) =>
        Read(store).FirstOrDefault(entry => entry.MediaId == mediaId)?.Seconds ?? 0;

    public static void Store(ISettingsStore store, Guid mediaId, double seconds)
    {
        var entries = Read(store).Where(entry => entry.MediaId != mediaId).ToList();
        if (seconds != 0) entries.Add(new Entry(mediaId, seconds));
        if (entries.Count == 0) store.Remove(StorageKey);
        else store.Write(StorageKey, entries.TakeLast(MaximumKept).ToList());
    }

    private static List<Entry> Read(ISettingsStore store) => store.Read<List<Entry>>(StorageKey) ?? [];

    public sealed record Entry(Guid MediaId, double Seconds);
}
