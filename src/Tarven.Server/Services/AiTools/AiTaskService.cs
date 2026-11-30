using System.Collections.Concurrent;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services.Speech;
using Tarven.Server.Services.Translation;

namespace Tarven.Server.Services.AiTools;

/// <summary>
/// AI subtitles as tasks ("ai-tasks-v1", owner, 30.11.2026: "I want to give it tasks, with a
/// progress bar"): a movie, an episode, a season or a whole series is looked at title by title and
/// queued with <see cref="SpeechJobService"/> or <see cref="SubtitleTranslationService"/>, which do
/// the work as before (low priority, pausing while anyone watches, or on the AI helper). Titles that
/// already have subtitles in the language are left out. Rules queue new titles by themselves. Only
/// ids, languages and the rules are kept; sound and text stay with the two services, in memory.
/// </summary>
public sealed partial class AiTaskService(
    IServiceScopeFactory scopes,
    LiveConversionService live,
    DownloadedSubtitleStore downloads,
    SpeechJobService speech,
    SubtitleTranslationService translation,
    AiHelperHub hub,
    ServerRuntimeOptions runtime,
    TimeProvider clock,
    ILogger<AiTaskService> logger,
    AiWorkPause pause) : BackgroundService
{
    public const string RulesFileName = "ai-task-rules.json";
    /// <summary>The titles given as tasks and not finished yet, so a restart doesn't lose them.</summary>
    public const string TasksFileName = "ai-tasks.json";
    public const int MaximumTitlesPerTask = 500;
    private static readonly TimeSpan RuleInterval = TimeSpan.FromMinutes(10);
    private static readonly TimeSpan SkipsKeptFor = TimeSpan.FromDays(1);
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly ConcurrentQueue<(Guid MediaId, StartAiTaskRequest Request)> pending = new();
    private readonly ConcurrentDictionary<(Guid, AiTaskKind), Skip> skips = new();
    private readonly SemaphoreSlim signal = new(0, int.MaxValue);
    private readonly SemaphoreSlim rulesGate = new(1, 1);
    private readonly object openGate = new();
    private Dictionary<(Guid, AiTaskKind), StartAiTaskRequest>? open;
    private readonly HashSet<(Guid, AiTaskKind)> started = [];
    private int preparing;
    private bool restored;

    private sealed record Skip(string Title, string Language, string Reason, DateTimeOffset At);
    private sealed record StoredRules(IReadOnlyList<AiTaskRule> Rules, DateTimeOffset? Since);
    private sealed record StoredTasks(IReadOnlyList<StartAiTaskRequest> Tasks);

    private string RulesPath => Path.Combine(runtime.DataDirectory, RulesFileName);
    private string TasksPath => Path.Combine(runtime.DataDirectory, TasksFileName);

    /// <summary>Queues a title, a season or a series; each title is looked at in the background.</summary>
    public async Task<StartAiTaskResponse> StartAsync(StartAiTaskRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        var normalized = Normalize(request);
        await using var scope = scopes.CreateAsyncScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var media = await database.MediaItems.AsNoTracking()
            .Where(item => item.Id == normalized.MediaId)
            .Select(item => new { item.Id, item.Kind })
            .SingleOrDefaultAsync(cancellationToken)
            ?? throw new MetadataException("media_not_found", "The title was not found.", StatusCodes.Status404NotFound);
        List<Guid> titles = media.Kind switch
        {
            MediaKind.Movie or MediaKind.Episode => [media.Id],
            MediaKind.Series => await database.MediaItems.AsNoTracking()
                .Where(item => item.ParentId == media.Id && item.Kind == MediaKind.Episode
                    && (normalized.SeasonNumber == null || item.SeasonNumber == normalized.SeasonNumber))
                .OrderBy(item => item.SeasonNumber).ThenBy(item => item.EpisodeNumber).ThenBy(item => item.DetectedTitle)
                .Select(item => item.Id)
                .Take(MaximumTitlesPerTask)
                .ToListAsync(cancellationToken),
            _ => throw new MetadataException("ai_task_not_playable", "AI subtitles are made for movies, episodes, seasons and series.", StatusCodes.Status400BadRequest),
        };
        if (titles.Count == 0)
            throw new MetadataException("ai_task_empty", "There are no episodes to work on.", StatusCodes.Status400BadRequest);
        foreach (var id in titles) Enqueue(id, normalized);
        return new StartAiTaskResponse(titles.Count, []);
    }

    /// <summary>Everything queued, working and finished lately, and who does the work.</summary>
    public AiTasksResponse List()
    {
        Sweep();
        var now = clock.GetUtcNow();
        foreach (var (key, skip) in skips)
            if (now - skip.At > SkipsKeptFor) skips.TryRemove(key, out _);
        var items = new List<AiTaskItem>();
        var paused = pause.Paused;
        string? Why(bool waiting, bool active) => !active ? null : paused ? "owner" : waiting ? "playback" : null;
        items.AddRange(speech.Jobs.Select(job =>
        {
            var state = SpeechState(job.State);
            return new AiTaskItem(job.MediaId, job.Title, AiTaskKind.Speech, job.Language, state, job.Progress,
                job.PausedForPlayback, job.Message, Why(job.PausedForPlayback, state is "waiting" or "working" or "saving"));
        }));
        items.AddRange(translation.Jobs.Select(job =>
        {
            var state = TranslationState(job.State);
            return new AiTaskItem(job.MediaId, job.Title, AiTaskKind.Translate, job.TargetLanguage, state, job.Progress,
                job.PausedForPlayback, job.Message, Why(job.PausedForPlayback, state is "waiting" or "working" or "saving"));
        }));
        items.AddRange(skips.Select(entry => new AiTaskItem(entry.Key.Item1, entry.Value.Title, entry.Key.Item2, entry.Value.Language,
            "skipped", 0, false, entry.Value.Reason)));
        return new AiTasksResponse(
            [.. items.OrderBy(item => Order(item.State)).ThenBy(item => item.Title, StringComparer.CurrentCulture)],
            Worker(AiHelperHub.Speech), Worker(AiHelperHub.Translation), Volatile.Read(ref preparing), paused);
    }

    /// <summary>Pause All and Resume: the work waits as it does while someone watches.</summary>
    public AiTasksResponse SetPaused(bool value)
    {
        pause.Set(value);
        return List();
    }

    /// <summary>Stops a title's work or forgets a finished or skipped one.</summary>
    public bool Cancel(Guid mediaId, AiTaskKind kind)
    {
        Forget(mediaId, kind);
        var removed = skips.TryRemove((mediaId, kind), out _);
        var cancelled = kind == AiTaskKind.Speech ? speech.Cancel(mediaId) : translation.Cancel(mediaId);
        return removed || cancelled;
    }

    public AiTaskRules ReadRules() => new(Load().Rules);

    public async Task<AiTaskRules> UpdateRulesAsync(AiTaskRules request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (request.Rules.Count > 10)
            throw new MetadataException("ai_rules_too_many", "Keep it to ten rules.", StatusCodes.Status400BadRequest);
        var rules = new List<AiTaskRule>();
        foreach (var rule in request.Rules)
        {
            var checkedRequest = Normalize(new StartAiTaskRequest(Guid.Empty, rule.Kind, rule.Language, SourceLanguage: rule.SourceLanguage));
            if (!rule.Movies && !rule.Episodes)
                throw new MetadataException("ai_rule_empty", "A rule needs movies, episodes or both.", StatusCodes.Status400BadRequest);
            rules.Add(rule with { Language = checkedRequest.Language, SourceLanguage = checkedRequest.SourceLanguage });
        }
        await rulesGate.WaitAsync(cancellationToken);
        try
        {
            var stored = Load();
            // Rules look only at titles that arrive from now on, never at the whole library.
            Save(new StoredRules(rules, stored.Since ?? clock.GetUtcNow()));
        }
        finally
        {
            rulesGate.Release();
        }
        return new AiTaskRules(rules);
    }

    /// <summary>Looks at every queued title once (tests call it; the background loop does too).</summary>
    public async Task RunPendingAsync(CancellationToken cancellationToken)
    {
        while (pending.TryDequeue(out var entry))
        {
            try
            {
                await PlanAsync(entry.MediaId, entry.Request, cancellationToken);
            }
            finally
            {
                Interlocked.Decrement(ref preparing);
            }
        }
    }

    /// <summary>Queues new titles by the rules (tests call it; the background loop does too).</summary>
    public async Task ApplyRulesAsync(CancellationToken cancellationToken)
    {
        await rulesGate.WaitAsync(cancellationToken);
        try
        {
            var stored = Load();
            if (stored.Rules.Count == 0 || stored.Since is not { } since) return;
            await using var scope = scopes.CreateAsyncScope();
            var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
            var arrived = await database.MediaItems.AsNoTracking()
                .Where(item => (item.Kind == MediaKind.Movie || item.Kind == MediaKind.Episode)
                    && item.Availability == MediaAvailability.Available && item.CreatedAt > since)
                .OrderBy(item => item.CreatedAt)
                .Select(item => new { item.Id, item.Kind, item.CreatedAt })
                .Take(200)
                .ToListAsync(cancellationToken);
            foreach (var item in arrived)
            {
                foreach (var rule in stored.Rules.Where(rule => item.Kind == MediaKind.Movie ? rule.Movies : rule.Episodes))
                    Enqueue(item.Id, new StartAiTaskRequest(item.Id, rule.Kind, rule.Language, SourceLanguage: rule.SourceLanguage,
                        Quality: rule.Quality));
            }
            if (arrived.Count > 0) Save(stored with { Since = arrived.Max(item => item.CreatedAt) });
        }
        finally
        {
            rulesGate.Release();
        }
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var nextRules = clock.GetUtcNow() + TimeSpan.FromMinutes(2);
        Restore();
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                Sweep();
                await RunPendingAsync(stoppingToken);
                if (clock.GetUtcNow() >= nextRules)
                {
                    await ApplyRulesAsync(stoppingToken);
                    nextRules = clock.GetUtcNow() + RuleInterval;
                }
                await signal.WaitAsync(TimeSpan.FromMinutes(1), stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                return;
            }
            catch (Exception exception) when (exception is not OperationCanceledException)
            {
                LoopFailed(logger, exception);
                await Task.Delay(TimeSpan.FromSeconds(30), stoppingToken);
            }
        }
    }

    /// <summary>Puts the tasks a restart interrupted back in line (the background loop does it once; tests call it).</summary>
    public void Restore()
    {
        lock (openGate)
        {
            if (restored) return;
            restored = true;
        }
        foreach (var request in Open().Values.ToList()) Enqueue(request.MediaId, request, remember: false);
    }

    private Dictionary<(Guid, AiTaskKind), StartAiTaskRequest> Open()
    {
        lock (openGate)
        {
            if (open is not null) return open;
            open = [];
            try
            {
                if (File.Exists(TasksPath))
                    foreach (var task in JsonSerializer.Deserialize<StoredTasks>(File.ReadAllText(TasksPath), Json)?.Tasks ?? [])
                        open[(task.MediaId, task.Kind)] = task;
            }
            catch (Exception exception) when (exception is JsonException or IOException or UnauthorizedAccessException)
            {
                open.Clear();
            }
            return open;
        }
    }

    private void Remember(StartAiTaskRequest request)
    {
        lock (openGate)
        {
            Open()[(request.MediaId, request.Kind)] = request;
            SaveTasks();
        }
    }

    private void Forget(Guid mediaId, AiTaskKind kind)
    {
        lock (openGate)
        {
            started.Remove((mediaId, kind));
            if (Open().Remove((mediaId, kind))) SaveTasks();
        }
    }

    /// <summary>Forgets tasks whose work ended (done, failed or stopped).</summary>
    private void Sweep()
    {
        List<(Guid, AiTaskKind)> ended;
        lock (openGate) ended = [.. started];
        foreach (var (mediaId, kind) in ended)
        {
            var running = kind == AiTaskKind.Speech
                ? speech.Status(mediaId) is { State: SpeechJobState.Waiting or SpeechJobState.Listening or SpeechJobState.Saving }
                : translation.Status(mediaId) is { State: TranslationJobState.Waiting or TranslationJobState.Translating or TranslationJobState.Saving };
            if (!running) Forget(mediaId, kind);
        }
    }

    private void SaveTasks()
    {
        Directory.CreateDirectory(runtime.DataDirectory);
        var temporary = TasksPath + ".tmp";
        File.WriteAllText(temporary, JsonSerializer.Serialize(new StoredTasks([.. Open().Values]), Json));
        File.Move(temporary, TasksPath, overwrite: true);
    }

    private void Enqueue(Guid mediaId, StartAiTaskRequest request, bool remember = true)
    {
        if (remember) Remember(request with { MediaId = mediaId });
        skips.TryRemove((mediaId, request.Kind), out _);
        Interlocked.Increment(ref preparing);
        pending.Enqueue((mediaId, request with { MediaId = mediaId }));
        signal.Release();
    }

    private async Task PlanAsync(Guid mediaId, StartAiTaskRequest request, CancellationToken cancellationToken)
    {
        // Stopped before the server looked at it.
        lock (openGate)
            if (!Open().ContainsKey((mediaId, request.Kind))) return;
        await using var scope = scopes.CreateAsyncScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var media = await database.MediaItems.AsNoTracking().Include(item => item.LibraryRoot)
            .Include(item => item.Metadata).Include(item => item.Parent).ThenInclude(parent => parent!.Metadata)
            .FirstOrDefaultAsync(item => item.Id == mediaId, cancellationToken);
        if (media is null)
        {
            Forget(mediaId, request.Kind);
            return;
        }
        var title = Describe(media);
        void Skipped(string reason)
        {
            skips[(mediaId, request.Kind)] = new Skip(title, request.Language, reason, clock.GetUtcNow());
            Forget(mediaId, request.Kind);
        }
        try
        {
            var running = request.Kind == AiTaskKind.Speech ? speech.Status(mediaId) is { } s && s.State is SpeechJobState.Waiting or SpeechJobState.Listening or SpeechJobState.Saving
                : translation.Status(mediaId) is { } t && t.State is TranslationJobState.Waiting or TranslationJobState.Translating or TranslationJobState.Saving;
            if (running)
            {
                // A task given twice, or one put back after a restart while its job still waits.
                lock (openGate) started.Add((mediaId, request.Kind));
                return;
            }
            var tracks = await TracksAsync(media, cancellationToken);
            if (tracks is null)
            {
                Skipped("The video file is offline.");
                return;
            }
            if (!request.IncludeTitlesWithSubtitles && tracks.Any(track => track.Language == request.Language && !track.Forced))
            {
                Skipped($"Has {LanguageName(request.Language)} subtitles already.");
                return;
            }
            if (request.Kind == AiTaskKind.Speech)
            {
                await speech.StartAsync(mediaId, new StartSpeechJobRequest(SpeechJobKind.Create, request.Language), cancellationToken);
                lock (openGate) started.Add((mediaId, request.Kind));
                return;
            }
            var source = ChooseSource(tracks, request.Language, request.SourceLanguage);
            if (source is null)
            {
                Skipped(request.SourceLanguage is { } wanted
                    ? $"Has no {LanguageName(wanted)} subtitles to translate."
                    : "Has no subtitles to translate.");
                return;
            }
            await translation.StartAsync(mediaId,
                new StartTranslationRequest(source.Index, request.Language, source.Language, request.Quality), cancellationToken);
            lock (openGate) started.Add((mediaId, request.Kind));
        }
        catch (MetadataException exception)
        {
            Skipped(exception.Message);
        }
    }

    internal sealed record Track(int Index, string? Language, bool Forced, bool Sdh, bool Text);

    /// <summary>The subtitles a title has, numbered as the stream's list numbers them; null when its file is offline.</summary>
    private async Task<List<Track>?> TracksAsync(MediaItem media, CancellationToken cancellationToken)
    {
        OpenMediaFile file;
        try { file = MediaFileAccess.OpenRead(media); }
        catch (PlaybackException) { return null; }
        await using var stream = file.Stream;
        var path = Path.GetFullPath(media.SourcePath);
        var tracks = new List<Track>();
        if (await live.ToolsAsync() is { } tools)
        {
            try
            {
                var probe = await live.ProbeAsync(tools, file, path, media.Id, cancellationToken, lowPriority: true);
                foreach (var track in probe.Subtitles ?? [])
                    tracks.Add(new Track(track.Index, Language(track.Language), track.IsForced, false, LiveSubtitles.CanConvert(track.Codec)));
            }
            catch (PlaybackException)
            {
                // A header the server can't read still leaves the subtitle files beside it.
            }
        }
        var sidecars = SidecarSubtitles.Discover(path);
        for (var index = 0; index < sidecars.Count; index++)
            tracks.Add(new Track(1000 + index, Language(sidecars[index].Language), sidecars[index].IsForced, sidecars[index].IsSdh, sidecars[index].Supported));
        foreach (var track in SubtitleDownloadService.Tracks(downloads, media.Id))
            tracks.Add(new Track(track.Index, Language(track.Language), track.IsForced, track.IsSdh, true));
        return tracks;
    }

    /// <summary>
    /// The subtitles to translate from: full (not forced) text subtitles in another language, the
    /// asked-for language first, else English, else any; plain before hearing-impaired ones.
    /// </summary>
    internal static Track? ChooseSource(IReadOnlyList<Track> tracks, string target, string? wanted)
    {
        var usable = tracks.Where(track => track.Text && !track.Forced && track.Language != target).ToList();
        if (wanted is not null) usable = usable.Where(track => track.Language == wanted).ToList();
        return usable.OrderBy(track => track.Language == "en" ? 0 : track.Language is null ? 2 : 1)
            .ThenBy(track => track.Sdh)
            .ThenBy(track => track.Index)
            .FirstOrDefault();
    }

    private static string? Language(string? value) =>
        value is not null && SidecarSubtitles.TryParseLanguage(value.Trim(), out var language) ? language : null;

    private static StartAiTaskRequest Normalize(StartAiTaskRequest request)
    {
        if (!SidecarSubtitles.TryParseLanguage((request.Language ?? string.Empty).Trim(), out var language))
            throw new MetadataException("invalid_subtitle_language",
                request.Kind == AiTaskKind.Speech ? "Choose the language that is spoken." : "Choose the language to translate into.",
                StatusCodes.Status400BadRequest);
        string? source = null;
        if (!string.IsNullOrWhiteSpace(request.SourceLanguage))
        {
            if (!SidecarSubtitles.TryParseLanguage(request.SourceLanguage.Trim(), out var parsed))
                throw new MetadataException("invalid_subtitle_language", "Choose the language to translate from.", StatusCodes.Status400BadRequest);
            source = parsed;
        }
        if (request.Kind == AiTaskKind.Translate && source == language)
            throw new MetadataException("translation_same_language", "Choose two different languages.", StatusCodes.Status400BadRequest);
        return request with { Language = language, SourceLanguage = request.Kind == AiTaskKind.Translate ? source : null };
    }

    private string Worker(string engine) =>
        hub.UsesHelper(engine) ? hub.OnlineHelper(engine) ?? hub.WaitingForName() : "server";

    private static string LanguageName(string code)
    {
        try
        {
            return new System.Globalization.CultureInfo(code).EnglishName;
        }
        catch (System.Globalization.CultureNotFoundException)
        {
            return code;
        }
    }

    private static string Describe(MediaItem media)
    {
        static string Name(MediaItem item) => item.OverrideTitle ?? item.Metadata?.ManualTitle ?? item.Metadata?.ProviderTitle
            ?? FilenameMetadataParser.DisplayText(item.DetectedTitle);
        var title = Name(media);
        if (media.Kind != MediaKind.Episode) return title;
        var series = media.Parent is { } parent ? Name(parent) : null;
        return series is null ? title
            : FormattableString.Invariant($"{series} · S{media.SeasonNumber ?? 0:00}E{media.EpisodeNumber ?? 0:00}");
    }

    internal static string SpeechState(SpeechJobState state) => state switch
    {
        SpeechJobState.Waiting => "waiting",
        SpeechJobState.Listening => "working",
        SpeechJobState.Saving => "saving",
        SpeechJobState.Done => "done",
        SpeechJobState.AlreadyInSync => "inSync",
        SpeechJobState.Failed => "failed",
        _ => "cancelled",
    };

    internal static string TranslationState(TranslationJobState state) => state switch
    {
        TranslationJobState.Waiting => "waiting",
        TranslationJobState.Translating => "working",
        TranslationJobState.Saving => "saving",
        TranslationJobState.Done => "done",
        TranslationJobState.Failed => "failed",
        _ => "cancelled",
    };

    private static int Order(string state) => state switch
    {
        "working" or "saving" => 0,
        "waiting" => 1,
        "failed" => 2,
        "skipped" => 3,
        _ => 4,
    };

    private StoredRules Load()
    {
        try
        {
            if (!File.Exists(RulesPath)) return new StoredRules([], null);
            return JsonSerializer.Deserialize<StoredRules>(File.ReadAllText(RulesPath), Json) ?? new StoredRules([], null);
        }
        catch (Exception exception) when (exception is JsonException or IOException or UnauthorizedAccessException)
        {
            return new StoredRules([], null);
        }
    }

    private void Save(StoredRules rules)
    {
        Directory.CreateDirectory(runtime.DataDirectory);
        var temporary = RulesPath + ".tmp";
        File.WriteAllText(temporary, JsonSerializer.Serialize(rules, Json));
        File.Move(temporary, RulesPath, overwrite: true);
    }

    [LoggerMessage(EventId = 4471, Level = LogLevel.Warning, Message = "AI tasks paused after an unexpected failure.")]
    private static partial void LoopFailed(ILogger logger, Exception exception);
}
