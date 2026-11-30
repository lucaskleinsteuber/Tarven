using System.Collections.Concurrent;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services.AiTools;
using Tarven.Server.Services.Speech;
using Microsoft.EntityFrameworkCore;

namespace Tarven.Server.Services.Translation;

/// <summary>
/// Translated subtitles on the server ("subtitle-translation-v1"): one title at a time in the
/// background, at low priority, pausing while anyone watches. A subtitle track is read into memory,
/// its text goes to the translation engine (Tarven's own llama.cpp with the downloaded model, or the
/// owner's own service in the home network) and only the finished subtitles are stored, as
/// "German · Translated" beside the downloaded ones. The original track stays as it is.
/// </summary>
public sealed partial class SubtitleTranslationService : BackgroundService
{
    private readonly IServiceScopeFactory scopes;
    private readonly LiveConversionService live;
    private readonly ActiveStreamRegistry streams;
    private readonly SubtitleTrackText tracks;
    private readonly TranslationModelStore models;
    private readonly AiServiceSettingsStore settings;
    private readonly OpenAiCompatibleClient client;
    private readonly ITranslationEngineHost host;
    private readonly AiHelperHub helpers;
    private readonly AiWorkPause? pause;
    private readonly ILogger<SubtitleTranslationService> logger;
    private readonly ConcurrentDictionary<Guid, Job> jobs = new();
    private readonly ConcurrentQueue<Guid> queue = new();
    private readonly SemaphoreSlim signal = new(0, int.MaxValue);

    public SubtitleTranslationService(IServiceScopeFactory scopes, LiveConversionService live, ActiveStreamRegistry streams, SubtitleTrackText tracks,
        TranslationModelStore models, AiServiceSettingsStore settings, OpenAiCompatibleClient client, ITranslationEngineHost host,
        ILogger<SubtitleTranslationService> logger, AiHelperHub helpers, AiWorkPause? pause = null)
    {
        this.pause = pause;
        this.helpers = helpers;
        this.scopes = scopes;
        this.live = live;
        this.streams = streams;
        this.tracks = tracks;
        this.models = models;
        this.settings = settings;
        this.client = client;
        this.host = host;
        this.logger = logger;
    }

    private sealed class Job(Guid mediaId, string title, StartTranslationRequest request)
    {
        public Guid MediaId { get; } = mediaId;
        public string Title { get; } = title;
        public StartTranslationRequest Request { get; } = request;
        public CancellationTokenSource Cancellation { get; } = new();
        public TranslationJobState State { get; set; } = TranslationJobState.Waiting;
        public double Progress { get; set; }
        public bool Paused { get; set; }
        public string? Message { get; set; }
        public Guid? SubtitleId { get; set; }

        public TranslationJobStatus Status() => new(MediaId, Title, Request.SubtitleIndex, Request.TargetLanguage, State,
            Math.Clamp(Progress, 0, 1), Paused, Message, SubtitleId);

        public bool Finished => State is TranslationJobState.Done or TranslationJobState.Failed or TranslationJobState.Cancelled;
    }

    private AiServiceConfiguration Service => settings.Load(AiServiceSettingsStore.Translation);

    /// <summary>Whether this server can translate at all: llama.cpp beside it, the owner's own service, or an AI helper.</summary>
    public bool Available => host.Available || Service.UsesService || OnHelper;

    /// <summary>Whether a translation can start now; with an AI helper it waits for the helper.</summary>
    public bool Ready => Service.UsesService || OnHelper || ServerCan;

    private bool OnHelper => helpers.UsesHelper(AiHelperHub.Translation);

    private bool ServerCan => host.Available && models.Current is not null;

    public bool HasActiveJobs => jobs.Values.Any(job => !job.Finished);

    public IReadOnlyList<TranslationJobStatus> Jobs => [.. jobs.Values.Select(job => job.Status()).OrderBy(job => job.Title, StringComparer.CurrentCulture)];

    public TranslationJobStatus? Status(Guid mediaId) => jobs.TryGetValue(mediaId, out var job) ? job.Status() : null;

    public async Task<TranslationJobStatus> StartAsync(Guid mediaId, StartTranslationRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (!Available)
            throw new MetadataException("translation_unavailable", "Translation (llama.cpp) isn't installed on this server.", StatusCodes.Status409Conflict);
        if (!Ready)
            throw new MetadataException("translation_model_missing", "Download a translation model in the server settings first.", StatusCodes.Status409Conflict);
        if (!SidecarSubtitles.TryParseLanguage((request.TargetLanguage ?? string.Empty).Trim(), out var target))
            throw new MetadataException("invalid_subtitle_language", "Choose the language to translate into.", StatusCodes.Status400BadRequest);
        string? source = null;
        if (!string.IsNullOrWhiteSpace(request.SourceLanguage) && SidecarSubtitles.TryParseLanguage(request.SourceLanguage.Trim(), out var parsed)) source = parsed;
        if (source == target)
            throw new MetadataException("translation_same_language", "These subtitles are already in that language.", StatusCodes.Status400BadRequest);
        await using var scope = scopes.CreateAsyncScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var media = await database.MediaItems.AsNoTracking().Include(item => item.Metadata).Include(item => item.Parent).ThenInclude(parent => parent!.Metadata)
            .FirstOrDefaultAsync(item => item.Id == mediaId, cancellationToken)
            ?? throw new MetadataException("media_not_found", "The title was not found.", StatusCodes.Status404NotFound);
        if (media.Kind is not (MediaKind.Movie or MediaKind.Episode))
            throw new MetadataException("translation_not_playable", "Subtitles are translated for a movie or an episode.", StatusCodes.Status400BadRequest);
        if (jobs.TryGetValue(mediaId, out var running) && !running.Finished)
            throw new MetadataException("translation_job_running", "The server is already translating subtitles of this title.", StatusCodes.Status409Conflict);
        var job = new Job(mediaId, Describe(media), request with { TargetLanguage = target, SourceLanguage = source });
        jobs[mediaId] = job;
        queue.Enqueue(mediaId);
        signal.Release();
        return job.Status();
    }

    public bool Cancel(Guid mediaId)
    {
        if (!jobs.TryGetValue(mediaId, out var job)) return false;
        if (job.Finished)
        {
            jobs.TryRemove(mediaId, out _);
            return true;
        }
        job.State = TranslationJobState.Cancelled;
        job.Message = "Stopped.";
        job.Cancellation.Cancel();
        return true;
    }

    private static string Describe(MediaItem media)
    {
        static string Name(MediaItem item) => item.OverrideTitle ?? item.Metadata?.ManualTitle ?? item.Metadata?.ProviderTitle ?? item.DetectedTitle;
        var title = Name(media);
        if (media.Kind != MediaKind.Episode) return title;
        var series = media.Parent is { } parent ? Name(parent) : null;
        return series is null ? title
            : FormattableString.Invariant($"{series} · S{media.SeasonNumber ?? 0:00}E{media.EpisodeNumber ?? 0:00}");
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await signal.WaitAsync(stoppingToken);
                await RunNextAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception) when (exception is not OperationCanceledException)
            {
                LogLoopFailed(logger, exception);
                try { await Task.Delay(TimeSpan.FromSeconds(30), stoppingToken); }
                catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { break; }
            }
        }
    }

    /// <summary>Runs the queued jobs to their end; tests call it directly.</summary>
    internal async Task RunNextAsync(CancellationToken cancellationToken)
    {
        while (queue.TryDequeue(out var mediaId))
        {
            if (jobs.TryGetValue(mediaId, out var job) && !job.Finished) await RunAsync(job, cancellationToken);
        }
    }

    private async Task RunAsync(Job job, CancellationToken stoppingToken)
    {
        using var work = ServerWorkSignal.Begin(scopes, keepAwake: true);
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(stoppingToken, job.Cancellation.Token);
        var token = linked.Token;
        IRunningEngine? engine = null;
        try
        {
            job.State = TranslationJobState.Translating;
            var cues = await ReadCuesAsync(job, token);
            var service = Service;
            Uri address;
            string? model = null;
            string? key = null;
            Func<string, string, CancellationToken, Task<string>>? ask = null;
            if (service.UsesService)
            {
                address = service.Address!;
                model = service.Model;
                key = service.ApiKey;
            }
            else if (OnHelper && await helpers.WaitForHelperAsync(AiHelperHub.Translation, () => ServerCan,
                waiting => { job.Message = waiting; job.State = waiting is null ? TranslationJobState.Translating : TranslationJobState.Waiting; }, token))
            {
                // A Mac or Linux PC with Tarven translates; the server only hands it the lines.
                address = new Uri("http://127.0.0.1/");
                ask = (system, user, cancel) => helpers.ChatAsync(system, user, cancel);
            }
            else
            {
                var current = models.Current ?? throw new SpeechJobException("Download a translation model in the server settings first.");
                await WaitWhilePlaybackAsync(job, null, token);
                engine = await host.StartAsync(current.Path, token);
                address = engine.Address;
            }
            var translated = await SubtitleTranslator.TranslateAsync(cues, job.Request.SourceLanguage, job.Request.TargetLanguage,
                ask ?? ((system, user, cancel) => AskAsync(address, model, key, system, user, cancel)),
                cancel => WaitWhilePlaybackAsync(job, engine, cancel),
                share => job.Progress = Math.Min(0.99, share), token, job.Request.Quality);
            if (engine is not null)
            {
                await engine.DisposeAsync();
                engine = null;
            }
            job.Progress = 1;
            job.State = TranslationJobState.Saving;
            await using var scope = scopes.CreateAsyncScope();
            var saved = await scope.ServiceProvider.GetRequiredService<SubtitleDownloadService>().AddWrittenAsync(job.MediaId, job.Request.TargetLanguage,
                SubtitleCueBuilder.SubRip(translated), SubtitleDownloadService.TranslatedProviderName, token);
            job.SubtitleId = saved.Id;
            job.Message = $"{translated.Count} subtitles translated into {SubtitleTranslator.Language(job.Request.TargetLanguage)}.";
            job.State = TranslationJobState.Done;
        }
        catch (OperationCanceledException) when (job.Cancellation.IsCancellationRequested)
        {
            job.State = TranslationJobState.Cancelled;
            job.Message = "Stopped.";
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception failure) when (failure is SpeechJobException or AiServiceException)
        {
            job.State = TranslationJobState.Failed;
            job.Message = failure.Message;
        }
        catch (Exception failure) when (failure is HttpRequestException or TimeoutException or TaskCanceledException or System.Text.Json.JsonException)
        {
            job.State = TranslationJobState.Failed;
            job.Message = Service.UsesService
                ? "Your translation service didn't answer. Check that it runs and is in your home network."
                : "The translation engine didn't answer. Try again, or choose a smaller model.";
            LogFailed(logger, job.MediaId, failure.GetType().Name);
        }
        catch (Exception failure) when (failure is PlaybackException or MetadataException or InvalidOperationException or IOException)
        {
            job.State = TranslationJobState.Failed;
            job.Message = failure is MetadataException or PlaybackException or InvalidOperationException ? failure.Message : "The server couldn't translate these subtitles.";
            LogFailed(logger, job.MediaId, failure.GetType().Name);
        }
        finally
        {
            job.Paused = false;
            if (engine is not null) await engine.DisposeAsync();
        }
    }

    private async Task<string> AskAsync(Uri address, string? model, string? key, string system, string user, CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(OpenAiCompatibleClient.RequestTimeout);
        return await client.ChatAsync(address, model, key, system, user, timeout.Token);
    }

    private async Task<IReadOnlyList<SubtitleCue>> ReadCuesAsync(Job job, CancellationToken token)
    {
        var tools = await live.ToolsAsync() ?? throw new SpeechJobException("ffmpeg isn't installed on this server.");
        await using var scope = scopes.CreateAsyncScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var media = await database.MediaItems.AsNoTracking().Include(item => item.LibraryRoot).FirstOrDefaultAsync(item => item.Id == job.MediaId, token)
            ?? throw new SpeechJobException("The title was not found.");
        OpenMediaFile file;
        try { file = MediaFileAccess.OpenRead(media); }
        catch (PlaybackException) { throw new SpeechJobException("The video file is offline."); }
        await using var stream = file.Stream;
        var text = await tracks.ReadAsync(tools, file, Path.GetFullPath(media.SourcePath), media.Id, job.Request.SubtitleIndex, token);
        var cues = SubtitleText.Cues(System.Text.Encoding.UTF8.GetString(text));
        return cues.Count == 0 ? throw new SpeechJobException("These subtitles have no text to translate.") : cues;
    }

    // Pause All waits the same way as someone watching does.
    private bool BusyWithPlayback() => streams.PlaybackCount > 0 || live.RunningForPlayback > 0 || pause?.Paused == true;

    /// <summary>Waits while anyone watches; the built-in engine is stopped meanwhile so it takes no CPU.</summary>
    private async Task WaitWhilePlaybackAsync(Job job, IRunningEngine? engine, CancellationToken token)
    {
        var paused = false;
        try
        {
            while (BusyWithPlayback())
            {
                if (!paused) paused = engine?.Pause(true) ?? true;
                job.Paused = true;
                await Task.Delay(TimeSpan.FromSeconds(5), token);
            }
        }
        finally
        {
            if (paused) engine?.Pause(false);
            job.Paused = false;
        }
    }

    [LoggerMessage(Level = LogLevel.Warning, Message = "Translation for {MediaId} failed: {Error}")]
    private static partial void LogFailed(ILogger logger, Guid mediaId, string error);

    [LoggerMessage(Level = LogLevel.Warning, Message = "Subtitle translation paused after an unexpected failure.")]
    private static partial void LogLoopFailed(ILogger logger, Exception exception);
}
