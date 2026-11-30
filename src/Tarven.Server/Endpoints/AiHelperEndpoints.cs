using Tarven.Contracts;
using Tarven.Server.Authentication;
using Tarven.Server.Services;
using Tarven.Server.Services.AiTools;

namespace Tarven.Server.Endpoints;

/// <summary>
/// The AI helper ("ai-helper-v1"): the owner chooses where AI subtitles run, and a Mac or Linux PC
/// with Tarven fetches the work over its own signed-in connection.
/// </summary>
public static class AiHelperEndpoints
{
    private static readonly TimeSpan LongestPoll = TimeSpan.FromSeconds(25);

    public static void MapAiHelper(this WebApplication app)
    {
        var owner = app.MapGroup("/api/v1/server/ai").RequireAuthorization("Owner");
        owner.MapGet(string.Empty, (AiHelperHub hub) => hub.Read());
        owner.MapPut(string.Empty, (UpdateAiPlaceRequest request, AiHelperHub hub) => hub.Update(request));

        // AI subtitles as tasks ("ai-tasks-v1"): administrators queue titles, seasons and series
        // like they start one title's speech or translation; the owner sets the rules.
        var tasks = app.MapGroup("/api/v1/server/ai/tasks").RequireAuthorization("Administrator");
        tasks.MapGet(string.Empty, (AiTaskService service) => service.List());
        tasks.MapPost("/pause", (AiTaskService service) => service.SetPaused(true));
        tasks.MapPost("/resume", (AiTaskService service) => service.SetPaused(false));
        tasks.MapPost(string.Empty, async (StartAiTaskRequest request, AiTaskService service, CancellationToken token) =>
        {
            try
            {
                return Results.Ok(await service.StartAsync(request, token));
            }
            catch (MetadataException exception)
            {
                return Results.Json(new ApiProblem(exception.Code, exception.Message), statusCode: exception.StatusCode);
            }
        });
        tasks.MapDelete("/{mediaId:guid}", (Guid mediaId, string? kind, AiTaskService service) =>
            !Enum.TryParse<AiTaskKind>(kind, ignoreCase: true, out var parsed) || !Enum.IsDefined(parsed)
                ? Results.Json(new ApiProblem("invalid_ai_task_kind", "Say which task: speech or translate."), statusCode: StatusCodes.Status400BadRequest)
                : service.Cancel(mediaId, parsed) ? Results.NoContent() : Results.NotFound());
        owner.MapGet("/rules", (AiTaskService service) => service.ReadRules());
        owner.MapPut("/rules", async (AiTaskRules request, AiTaskService service, CancellationToken token) =>
        {
            try
            {
                return Results.Ok(await service.UpdateRulesAsync(request, token));
            }
            catch (MetadataException exception)
            {
                return Results.Json(new ApiProblem(exception.Code, exception.Message), statusCode: exception.StatusCode);
            }
        });

        // The helper app itself: its device session is who it is, with or without an unlocked profile
        // (the Mac helper uses the device credential); the hub checks the session belongs to the owner.
        var helper = app.MapGroup("/api/v1/ai/helper").RequireAuthorization("SignedIn");
        helper.MapPost("/heartbeat", (AiHelperHeartbeat beat, AiHelperHub hub, HttpContext context) =>
            hub.HeartbeatAsync(context.User.RequireSessionId(), ClientIdentity.From(context).Platform, beat, context.RequestAborted));
        helper.MapPost("/poll", async (AiHelperHub hub, HttpContext context, int? waitSeconds) =>
        {
            context.Response.Headers.CacheControl = "no-store";
            var wait = TimeSpan.FromSeconds(Math.Clamp(waitSeconds ?? 25, 0, (int)LongestPoll.TotalSeconds));
            return await hub.PollAsync(context.User.RequireSessionId(), wait, context.RequestAborted) is { } work
                ? Results.Ok(work) : Results.NoContent();
        });
        helper.MapGet("/work/{id:guid}/audio", (Guid id, AiHelperHub hub, HttpContext context) =>
        {
            context.Response.Headers.CacheControl = "no-store";
            if (hub.Audio(context.User.RequireSessionId(), id) is not { } samples) return Results.NotFound();
            // 16 kHz mono 16-bit PCM, little-endian, straight from memory: nothing is written anywhere.
            var bytes = new byte[samples.Length * 2];
            Buffer.BlockCopy(samples, 0, bytes, 0, bytes.Length);
            if (!BitConverter.IsLittleEndian)
                for (var index = 0; index < bytes.Length; index += 2) (bytes[index], bytes[index + 1]) = (bytes[index + 1], bytes[index]);
            return Results.Bytes(bytes, "application/octet-stream");
        });
        helper.MapPost("/work/{id:guid}/result", (Guid id, AiHelperResult result, AiHelperHub hub, HttpContext context) =>
            hub.Complete(context.User.RequireSessionId(), id, result) ? Results.NoContent() : Results.NotFound());
    }
}
