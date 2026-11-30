using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services;
using Tarven.Server.Services.AiTools;
using Tarven.Server.Services.Translation;
using Microsoft.EntityFrameworkCore;

namespace Tarven.Server.Endpoints;

/// <summary>
/// Translated subtitles ("subtitle-translation-v1", docs/develop/CLIENT_PROTOCOL.md): the owner chooses the
/// engine and downloads or removes its model; administrators start, follow and stop a title's job.
/// </summary>
public static class ServerTranslationEndpoints
{
    public static void MapServerTranslation(this WebApplication app)
    {
        var server = app.MapGroup("/api/v1/server/translation").RequireAuthorization("Owner");
        server.MapGet(string.Empty, (SubtitleTranslationService jobs, TranslationModelStore models, AiServiceSettingsStore settings) =>
            Results.Ok(Settings(jobs, models, settings)));
        server.MapPost("/model", (DownloadModelRequest request, SubtitleTranslationService jobs, TranslationModelStore models, AiServiceSettingsStore settings) =>
        {
            if (jobs.HasActiveJobs)
                return Results.Json(new ApiProblem("translation_job_running", "Stop active translations before changing the model."), statusCode: StatusCodes.Status409Conflict);
            if (!string.IsNullOrWhiteSpace(request.Address))
            {
                if (!HomeNetworkGuard.TryParse(request.Address, out var address))
                    return Results.Json(new ApiProblem("invalid_model_address", "Enter the model file's address, starting with https://."), statusCode: StatusCodes.Status400BadRequest);
                models.StartOwnDownload(address);
            }
            else if (TranslationModelStore.Pinned.Any(model => model.Name == request.Name))
            {
                models.StartDownload(request.Name!);
            }
            else
            {
                return Results.Json(new ApiProblem("invalid_translation_model", "Choose one of the offered models."), statusCode: StatusCodes.Status400BadRequest);
            }
            return Results.Ok(Settings(jobs, models, settings));
        });
        server.MapDelete("/model", (SubtitleTranslationService jobs, TranslationModelStore models, AiServiceSettingsStore settings) =>
        {
            if (jobs.HasActiveJobs)
                return Results.Json(new ApiProblem("translation_job_running", "Stop active translations before removing the model."), statusCode: StatusCodes.Status409Conflict);
            try { models.Remove(); }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
            {
                return Results.Json(new ApiProblem("translation_model_remove_failed", "The translation model could not be removed right now."), statusCode: StatusCodes.Status500InternalServerError);
            }
            return Results.Ok(Settings(jobs, models, settings));
        });
        server.MapPut("/service", async (UpdateAiServiceRequest request, SubtitleTranslationService jobs, TranslationModelStore models,
            AiServiceSettingsStore settings, CancellationToken token) =>
        {
            try
            {
                await settings.SaveAsync(AiServiceSettingsStore.Translation, request, token);
                return Results.Ok(Settings(jobs, models, settings));
            }
            catch (MetadataException exception)
            {
                return Results.Json(new ApiProblem(exception.Code, exception.Message), statusCode: exception.StatusCode);
            }
        });

        var media = app.MapGroup("/api/v1/media/{mediaId:guid}/translation").RequireAuthorization("Administrator");
        media.MapGet(string.Empty, async (Guid mediaId, TarvenDbContext database, SubtitleTranslationService jobs, CancellationToken token) =>
        {
            if (!await database.MediaItems.AsNoTracking().AnyAsync(item => item.Id == mediaId, token))
                return Results.Json(new ApiProblem("media_not_found", "The media item was not found."), statusCode: StatusCodes.Status404NotFound);
            return Results.Ok(new MediaTranslationResponse(jobs.Available, jobs.Ready, jobs.Status(mediaId)));
        });
        media.MapPost(string.Empty, async (Guid mediaId, StartTranslationRequest request, SubtitleTranslationService jobs, CancellationToken token) =>
        {
            try
            {
                return Results.Ok(new MediaTranslationResponse(jobs.Available, jobs.Ready, await jobs.StartAsync(mediaId, request, token)));
            }
            catch (MetadataException exception)
            {
                return Results.Json(new ApiProblem(exception.Code, exception.Message), statusCode: exception.StatusCode);
            }
        });
        media.MapDelete(string.Empty, (Guid mediaId, SubtitleTranslationService jobs) =>
            jobs.Cancel(mediaId) ? Results.Ok(new MediaTranslationResponse(jobs.Available, jobs.Ready, jobs.Status(mediaId))) : Results.NotFound());
    }

    private static ServerTranslationSettings Settings(SubtitleTranslationService jobs, TranslationModelStore models, AiServiceSettingsStore settings)
    {
        var current = models.Current;
        var hardware = settings.Hardware;
        return new ServerTranslationSettings(jobs.Available, current?.Name, current?.Bytes ?? 0, models.Download, models.DownloadError,
            AiModelAdvice.Annotate(TranslationModelStore.Choices, hardware), settings.Load(AiServiceSettingsStore.Translation).Public,
            jobs.Ready, jobs.Jobs, hardware, AiModelAdvice.Advice(TranslationModelStore.Choices, hardware, "translating subtitles"));
    }
}
