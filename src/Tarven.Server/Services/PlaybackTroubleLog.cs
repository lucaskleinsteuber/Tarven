using System.Text.RegularExpressions;
using Tarven.Server.Authentication;
using Microsoft.AspNetCore.Routing;

namespace Tarven.Server.Services;

/// <summary>
/// Notices when playback keeps failing on one device: three refused or failed playback requests in
/// a row (the playback plan, a stream ticket, the stream itself or its HLS parts), each within ten
/// minutes of the last and with no successful one between them. Then the server log gets one warning naming the device and
/// the last reason, and Settings › Server lists "playback_failing" under recent problems, so the
/// owner knows what happened without restarting the server. Repeats at most every 30 minutes per
/// device while it keeps failing. No tokens, titles or media paths.
/// </summary>
public sealed partial class PlaybackTroubleLog(ILogger<PlaybackTroubleLog> logger, ServerDiagnosticsStore diagnostics, TimeProvider clock)
{
    public const int FailuresInARow = 3;
    public static readonly TimeSpan Window = TimeSpan.FromMinutes(10);
    public static readonly TimeSpan Quiet = TimeSpan.FromMinutes(30);
    private const int MaximumDevices = 256;
    private readonly object gate = new();
    private readonly Dictionary<string, Streak> streaks = [];

    private sealed class Streak
    {
        public DateTimeOffset LastAt;
        public int Count;
        public DateTimeOffset? WarnedAt;
    }

    /// <summary>The paths a player needs to start and keep playing.</summary>
    public static bool IsPlaybackPath(PathString path)
    {
        var value = path.Value;
        if (value is null) return false;
        if (value.StartsWith("/api/v1/streams", StringComparison.Ordinal))
            return !value.Contains("/speech-audio", StringComparison.Ordinal) && !value.Contains("/subtitles", StringComparison.Ordinal);
        return value.StartsWith("/api/v1/media/", StringComparison.Ordinal) && PlanPath().IsMatch(value);
    }

    [GeneratedRegex("^/api/v1/media/[0-9a-fA-F-]{36}/playback-plan$")]
    private static partial Regex PlanPath();

    public async Task ObserveAsync(HttpContext context)
    {
        if (!IsPlaybackPath(context.Request.Path)) return;
        var status = context.Response.StatusCode;
        // A player that cancels a request or asks past the end of a file has not failed; a busy
        // conversion answers 503 with Retry-After on purpose and the player tries again.
        if (status is 304 or 416 or 499 || (status == 503 && context.Response.Headers.RetryAfter.Count > 0)) return;
        var client = ClientIdentity.From(context);
        var who = client.InstallationId ?? client.IpAddress ?? "unknown";
        var count = Count(who, status < 400);
        if (count is null) return;
        var device = await RequestRefusalLog.DeviceNameAsync(context, client.InstallationId);
        var endpoint = (context.GetEndpoint() as RouteEndpoint)?.RoutePattern.RawText ?? context.Request.Path.Value ?? "";
        LogPlaybackFailing(logger, device ?? "a device", client.Platform ?? "unknown app", client.IpAddress ?? "unknown address",
            count.Value, status, context.Request.Method, endpoint, Reason(context, status));
        diagnostics.Record("playback_failing", "warning",
            context.User.Identity?.IsAuthenticated == true ? context.User.RequireUserId() : null, status);
    }

    [LoggerMessage(LogLevel.Warning, "Playback keeps failing on {Device} ({Platform}, {Address}): {Count} playback requests in a row failed, the last {Status} for {Method} {Endpoint}: {Reason}")]
    private static partial void LogPlaybackFailing(ILogger logger, string device, string platform, string address, int count,
        int status, string method, string endpoint, string reason);

    /// <summary>
    /// Counts one playback answer of a device. Returns the failures in a row when a warning is due,
    /// else null. A success ends the streak.
    /// </summary>
    internal int? Count(string device, bool succeeded)
    {
        var now = clock.GetUtcNow();
        lock (gate)
        {
            if (succeeded)
            {
                streaks.Remove(device);
                return null;
            }
            if (!streaks.TryGetValue(device, out var streak) || now - streak.LastAt > Window)
            {
                if (streaks.Count >= MaximumDevices && streak is null)
                    streaks.Remove(streaks.MinBy(pair => pair.Value.LastAt).Key);
                streak = new Streak { WarnedAt = streak?.WarnedAt };
                streaks[device] = streak;
            }
            streak.Count++;
            streak.LastAt = now;
            if (streak.Count < FailuresInARow) return null;
            if (streak.WarnedAt is { } warned && now - warned < Quiet) return null;
            streak.WarnedAt = now;
            return streak.Count;
        }
    }

    private static string Reason(HttpContext context, int status)
    {
        if (context.Items[RequestRefusalLog.ReasonItem] is string answered) return answered;
        if (status is 401 or 403) return RequestRefusalLog.Reason(context, status);
        return status switch
        {
            404 => "the title, file or stream ticket was not found",
            410 => "the stream ticket has ended",
            >= 500 => "an error on the server",
            _ => "the server refused the request",
        };
    }
}
