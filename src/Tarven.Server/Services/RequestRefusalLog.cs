using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Routing;
using Microsoft.EntityFrameworkCore;
using Tarven.Server.Data;

namespace Tarven.Server.Services;

/// <summary>
/// One warning in the server log when the server refuses a device (401 or 403): which device,
/// which kind of request and why, for example "The profile session ended: 12 hours passed without
/// use." An app that keeps asking the same way writes one line per five minutes with a count, so
/// a device left open overnight cannot fill the journal. No tokens, passwords or media paths.
/// </summary>
public sealed partial class RequestRefusalLog(ILogger<RequestRefusalLog> logger, TimeProvider clock)
{
    public static readonly TimeSpan Quiet = TimeSpan.FromMinutes(5);
    /// <summary>The server's own code and sentence for a refusal it answered itself.</summary>
    public const string ReasonItem = "Tarven.RefusalReason";
    private const int MaximumKeys = 256;
    private readonly object gate = new();
    private readonly Dictionary<string, (DateTimeOffset LoggedAt, int Skipped)> recent = [];

    public async Task ReportAsync(HttpContext context)
    {
        var status = context.Response.StatusCode;
        if (status is not (401 or 403)) return;
        var client = ClientIdentity.From(context);
        var reason = Reason(context, status);
        var who = client.InstallationId ?? client.IpAddress ?? "unknown";
        var skipped = Admit($"{who}|{status}|{reason}");
        if (skipped < 0) return;
        var device = await DeviceNameAsync(context, client.InstallationId);
        var endpoint = (context.GetEndpoint() as RouteEndpoint)?.RoutePattern.RawText ?? "an unknown address";
        var repeats = skipped > 0 ? $" ({skipped} more like it in the last minutes)" : "";
        LogRefusal(logger, context.Request.Method, endpoint, device ?? "a device", client.Platform ?? "unknown app",
            client.IpAddress ?? "unknown address", status, reason, repeats);
    }

    [LoggerMessage(LogLevel.Warning, "Refused {Method} {Endpoint} from {Device} ({Platform}, {Address}), {Status}: {Reason}{Repeats}")]
    private static partial void LogRefusal(ILogger logger, string method, string endpoint, string device, string platform,
        string address, int status, string reason, string repeats);

    /// <summary>
    /// -1 while the same refusal was logged in the last five minutes (it is counted instead),
    /// else how many were held back since the last line.
    /// </summary>
    internal int Admit(string key)
    {
        var now = clock.GetUtcNow();
        lock (gate)
        {
            if (recent.TryGetValue(key, out var last) && now - last.LoggedAt < Quiet)
            {
                recent[key] = last with { Skipped = last.Skipped + 1 };
                return -1;
            }
            if (recent.Count >= MaximumKeys)
                foreach (var stale in recent.Where(pair => now - pair.Value.LoggedAt >= Quiet).Select(pair => pair.Key).ToArray())
                    recent.Remove(stale);
            if (recent.Count >= MaximumKeys) recent.Remove(recent.MinBy(pair => pair.Value.LoggedAt).Key);
            recent[key] = (now, 0);
            return last.Skipped;
        }
    }

    internal static string Reason(HttpContext context, int status)
    {
        if (context.Items[ReasonItem] is string answered) return answered;
        if (status == 403)
        {
            return context.User.FindFirst("tarven_credential_kind")?.Value == "device"
                ? "a device without an open profile asked for something only a profile may do"
                : "this profile may not do that";
        }
        var failure = context.Features.Get<IAuthenticateResultFeature>()?.AuthenticateResult?.Failure?.Message;
        if (failure is not null) return failure.TrimEnd('.');
        return context.Request.Headers.Authorization.Count == 0 && Authentication.WebCookies.Credential(context.Request) is null
            ? "the request carried no credential"
            : "the credential was not accepted";
    }

    internal static async Task<string?> DeviceNameAsync(HttpContext context, string? installation)
    {
        if (installation is null) return null;
        try
        {
            var database = context.RequestServices.GetRequiredService<TarvenDbContext>();
            var name = await database.DeviceSessions.AsNoTracking()
                .Where(session => session.InstallationId == installation)
                .OrderByDescending(session => session.LastSeenAt)
                .Select(session => session.DeviceName)
                .FirstOrDefaultAsync(CancellationToken.None);
            return name is null ? null : $"\"{name}\"";
        }
        catch (Exception failure) when (failure is InvalidOperationException or Microsoft.Data.Sqlite.SqliteException)
        {
            return null;
        }
    }
}
