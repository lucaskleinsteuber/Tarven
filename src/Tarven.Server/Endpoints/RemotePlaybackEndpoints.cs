using Tarven.Contracts;

namespace Tarven.Server.Endpoints;

/// <summary>
/// Play On was removed (owner, 30.11.2026): nobody used it. Apps from before still report what
/// they play and ask for commands; both are answered quietly, so those apps neither show errors
/// nor ask again at once. Nothing is kept.
/// </summary>
public static class RemotePlaybackEndpoints
{
    private const int LongestWaitMilliseconds = 25_000;

    public static void MapRemotePlayback(this WebApplication app)
    {
        var group = app.MapGroup("/api/v1/devices").RequireAuthorization();
        group.MapPost("/player/heartbeat", (PlayerHeartbeatRequest _, TimeProvider clock) =>
            Results.Ok(new PlayerHeartbeatResponse(true, clock.GetUtcNow())));
        group.MapGet("/player/commands", async (string deviceId, int? waitMs, CancellationToken token) =>
        {
            try
            {
                await Task.Delay(Math.Clamp(waitMs ?? 0, 0, LongestWaitMilliseconds), token);
            }
            catch (OperationCanceledException)
            {
                // The app left; nothing waits for it.
            }
            return Results.Ok(Array.Empty<RemotePlaybackCommand>());
        });
    }
}
