using System.Collections.Concurrent;
using System.Text.Json;
using System.Threading.Channels;
using Microsoft.EntityFrameworkCore;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services.Speech;
using Tarven.Server.Services.Translation;

namespace Tarven.Server.Services.AiTools;

/// <summary>
/// The AI helper ("ai-helper-v1"): a Mac or Linux PC with Tarven that does the server's speech
/// recognition and translation. The helper app fetches each piece of work over its own signed-in
/// connection (a long poll), so the PC opens no port. The text and sound it gets exist only in
/// memory, here and there; only the finished subtitles are stored, on the server. Only a device
/// the owner paired may help, and only while its app says it is willing (turned on, plugged in).
/// Where the work runs is the owner's choice in Settings › Server › AI, kept in ai-places.json.
/// </summary>
public sealed class AiHelperHub(ServerRuntimeOptions runtime, TimeProvider clock, IServiceScopeFactory scopes)
{
    public const string FileName = "ai-places.json";
    public const string Speech = "speech";
    public const string Translation = "translation";
    /// <summary>A helper that asked for work within this time counts as there.</summary>
    public static readonly TimeSpan OnlineWithin = TimeSpan.FromMinutes(2);
    /// <summary>With the server fallback on, the server does the work itself after waiting this long.</summary>
    public static readonly TimeSpan FallbackAfter = TimeSpan.FromDays(1);
    /// <summary>Work a helper took but didn't answer in this time goes back to the queue.</summary>
    public static readonly TimeSpan AnswerWithin = TimeSpan.FromMinutes(10);

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly object gate = new();
    private readonly ConcurrentDictionary<Guid, Helper> helpers = new();
    private readonly Channel<Work> pending = Channel.CreateUnbounded<Work>();
    private readonly ConcurrentDictionary<Guid, Work> taken = new();
    private readonly ConcurrentDictionary<string, DateTimeOffset> waitingSince = new(StringComparer.Ordinal);
    private Stored? stored;

    private sealed record Stored(string SpeechPlace, string TranslationPlace, Guid? HelperDeviceId, bool ServerFallback);

    private sealed record Helper(Guid DeviceId, string Name, string? Platform, DateTimeOffset LastSeenAt, bool Accepting,
        IReadOnlyList<string> SpeechModels, IReadOnlyList<string> TranslationModels, string? Acceleration);

    private sealed class Work(AiHelperWork description, short[]? samples)
    {
        public AiHelperWork Description { get; } = description;
        public short[]? Samples { get; } = samples;
        public TaskCompletionSource<AiHelperResult> Answer { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
        public Guid? Device { get; set; }
        public DateTimeOffset TakenAt { get; set; }
    }

    private string Path => System.IO.Path.Combine(runtime.DataDirectory, FileName);

    // MARK: The owner's choice

    public AiPlaceSettings Read()
    {
        var settings = Settings();
        var now = clock.GetUtcNow();
        return new(settings.SpeechPlace, settings.TranslationPlace, settings.HelperDeviceId, settings.ServerFallback,
            [.. helpers.Values.OrderByDescending(helper => helper.LastSeenAt).Select(helper => new AiHelperDevice(helper.DeviceId, helper.Name,
                helper.Platform, helper.LastSeenAt, now - helper.LastSeenAt < OnlineWithin, helper.SpeechModels, helper.TranslationModels,
                helper.Acceleration))]);
    }

    public AiPlaceSettings Update(UpdateAiPlaceRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (!IsPlace(request.SpeechPlace) || !IsPlace(request.TranslationPlace))
            throw new AccountException("invalid_ai_place", "Choose the server or a Mac or Linux PC.", 400);
        var settings = new Stored(request.SpeechPlace, request.TranslationPlace, request.HelperDeviceId, request.ServerFallback);
        lock (gate)
        {
            PrivateFilePermissions.CreatePrivateDirectory(runtime.DataDirectory);
            var temporary = Path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            using (var file = PrivateFilePermissions.OpenNewPrivateFile(temporary))
                JsonSerializer.Serialize(file, settings, Json);
            File.Move(temporary, Path, overwrite: true);
            stored = settings;
        }
        return Read();
    }

    /// <summary>"server" or "helper" for <see cref="Speech"/> or <see cref="Translation"/>.</summary>
    public string PlaceFor(string engine) => engine == Speech ? Settings().SpeechPlace : Settings().TranslationPlace;

    public bool UsesHelper(string engine) => PlaceFor(engine) == AiPlaces.Helper;

    private static bool IsPlace(string? place) => place is AiPlaces.Server or AiPlaces.Helper;

    private Stored Settings()
    {
        lock (gate)
        {
            if (stored is not null) return stored;
            try
            {
                var info = new FileInfo(Path);
                if (info.Exists && info.LinkTarget is null && info.Length <= 4096
                    && JsonSerializer.Deserialize<Stored>(File.ReadAllText(info.FullName), Json) is { } saved
                    && IsPlace(saved.SpeechPlace) && IsPlace(saved.TranslationPlace))
                    return stored = saved;
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or JsonException) { }
            return stored = new(AiPlaces.Server, AiPlaces.Server, null, false);
        }
    }

    // MARK: Helpers

    /// <summary>The helper says it is there and what it has; only a device paired by the owner may help.</summary>
    public async Task<AiHelperStatus> HeartbeatAsync(Guid deviceId, string? platform, AiHelperHeartbeat beat, CancellationToken token)
    {
        ArgumentNullException.ThrowIfNull(beat);
        await using var scope = scopes.CreateAsyncScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var now = clock.GetUtcNow();
        var device = await database.DeviceSessions.AsNoTracking()
            .Where(session => session.Id == deviceId && session.RevokedAt == null && session.ExpiresAt > now
                && session.User.IsEnabled && session.User.Role == UserRole.Owner)
            .Select(session => new { session.DeviceName })
            .SingleOrDefaultAsync(token)
            ?? throw new AccountException("ai_helper_not_allowed", "Only a Mac or Linux PC the owner signed in can help with AI subtitles.", 403);
        static IReadOnlyList<string> Names(IReadOnlyList<string>? names) =>
            [.. (names ?? []).Where(name => name.Length is > 0 and <= 64 && name.All(character => char.IsAsciiLetterOrDigit(character) || character is '.' or '-' or '_')).Distinct().Take(16)];
        var acceleration = beat.Acceleration is "metal" or "cpu" ? beat.Acceleration : null;
        helpers[deviceId] = new(deviceId, device.DeviceName, platform, now, beat.Accepting, Names(beat.SpeechModels), Names(beat.TranslationModels), acceleration);
        Sweep();
        var settings = Settings();
        var wanted = new List<string>();
        if (settings.SpeechPlace == AiPlaces.Helper) wanted.Add(Speech);
        if (settings.TranslationPlace == AiPlaces.Helper) wanted.Add(Translation);
        return new(Chosen(deviceId), wanted, Catalog);
    }

    /// <summary>Whether this device may take work now: it is willing, there, and the one chosen (or any, when none is).</summary>
    private bool Chosen(Guid deviceId)
    {
        if (!helpers.TryGetValue(deviceId, out var helper) || !helper.Accepting || clock.GetUtcNow() - helper.LastSeenAt >= OnlineWithin) return false;
        return Settings().HelperDeviceId is not { } chosen || chosen == deviceId;
    }

    /// <summary>The helper that would take work now, or null.</summary>
    public string? OnlineHelper(string engine)
    {
        var now = clock.GetUtcNow();
        var settings = Settings();
        return helpers.Values.Where(helper => helper.Accepting && now - helper.LastSeenAt < OnlineWithin
                && (settings.HelperDeviceId is null || settings.HelperDeviceId == helper.DeviceId)
                && (engine == Speech ? helper.SpeechModels : helper.TranslationModels).Count > 0)
            .OrderByDescending(helper => helper.LastSeenAt).Select(helper => helper.Name).FirstOrDefault();
    }

    /// <summary>The name of the helper the work waits for, for showing ("Waiting for Lucas's MacBook").</summary>
    public string WaitingForName()
    {
        var settings = Settings();
        if (settings.HelperDeviceId is { } chosen && helpers.TryGetValue(chosen, out var helper)) return helper.Name;
        return helpers.Values.OrderByDescending(candidate => candidate.LastSeenAt).Select(candidate => candidate.Name).FirstOrDefault()
            ?? "a Mac or Linux PC with Tarven";
    }

    /// <summary>
    /// Waits until a helper is there. True: it does the work. False: the server does it itself, which
    /// only happens with the fallback on, after a day of waiting, and when the server can.
    /// </summary>
    public async Task<bool> WaitForHelperAsync(string engine, Func<bool> serverCan, Action<string?> waiting, CancellationToken token)
    {
        while (true)
        {
            if (OnlineHelper(engine) is not null)
            {
                waitingSince.TryRemove(engine, out _);
                waiting(null);
                return true;
            }
            var since = waitingSince.GetOrAdd(engine, _ => clock.GetUtcNow());
            if (Settings().ServerFallback && clock.GetUtcNow() - since >= FallbackAfter && serverCan())
            {
                waitingSince.TryRemove(engine, out _);
                waiting(null);
                return false;
            }
            waiting($"Waiting for {WaitingForName()}.");
            await Task.Delay(TimeSpan.FromSeconds(5), clock, token);
        }
    }

    /// <summary>The next piece of work for this helper, waiting up to <paramref name="wait"/>; null when there is none.</summary>
    public async Task<AiHelperWork?> PollAsync(Guid deviceId, TimeSpan wait, CancellationToken token)
    {
        Sweep();
        if (!Chosen(deviceId)) return null;
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(wait);
        try
        {
            while (true)
            {
                var work = await pending.Reader.ReadAsync(timeout.Token);
                if (work.Answer.Task.IsCompleted) continue;
                // A helper without the model for this kind of work leaves it for another.
                var has = helpers.TryGetValue(deviceId, out var helper)
                    && (work.Description.Kind == "speech" ? helper.SpeechModels : helper.TranslationModels).Count > 0;
                if (!has)
                {
                    pending.Writer.TryWrite(work);
                    await Task.Delay(TimeSpan.FromSeconds(1), clock, timeout.Token);
                    continue;
                }
                work.Device = deviceId;
                work.TakenAt = clock.GetUtcNow();
                taken[work.Description.Id] = work;
                return work.Description;
            }
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>The sound of a speech piece, for the helper that took it only.</summary>
    public short[]? Audio(Guid deviceId, Guid workId) =>
        taken.TryGetValue(workId, out var work) && work.Device == deviceId ? work.Samples : null;

    public bool Complete(Guid deviceId, Guid workId, AiHelperResult result)
    {
        if (!taken.TryGetValue(workId, out var work) || work.Device != deviceId) return false;
        taken.TryRemove(workId, out _);
        return work.Answer.TrySetResult(result);
    }

    /// <summary>Work whose helper went away or never answered goes back to the queue.</summary>
    private void Sweep()
    {
        var now = clock.GetUtcNow();
        foreach (var (id, work) in taken)
        {
            var gone = work.Device is not { } device || !helpers.TryGetValue(device, out var helper) || now - helper.LastSeenAt >= OnlineWithin;
            if (!gone && now - work.TakenAt < AnswerWithin) continue;
            if (!taken.TryRemove(id, out _) || work.Answer.Task.IsCompleted) continue;
            work.Device = null;
            pending.Writer.TryWrite(work);
        }
    }

    // MARK: The work

    /// <summary>Asks a helper to translate, like a chat with llama.cpp's server.</summary>
    public async Task<string> ChatAsync(string system, string user, CancellationToken token)
    {
        var result = await SendAsync(new Work(new(Guid.NewGuid(), "chat", system, user, null, null), null), token);
        return result.Content ?? throw new AiServiceException(result.Error ?? "The Mac or Linux PC gave no translation.");
    }

    /// <summary>Asks a helper to hear the words in a stretch of 16 kHz mono sound.</summary>
    public async Task<IReadOnlyList<SpeechWord>> RecognizeAsync(short[] samples, string language, CancellationToken token)
    {
        var result = await SendAsync(new Work(new(Guid.NewGuid(), "speech", null, null, language, samples.Length), samples), token);
        if (result.Words is null) throw new SpeechJobException(result.Error ?? "The Mac or Linux PC heard nothing.");
        return [.. result.Words.Where(word => !string.IsNullOrWhiteSpace(word.Text) && word.End >= word.Start && word.Start >= 0)
            .Select(word => new SpeechWord(word.Text.Trim(), word.Start, word.End))];
    }

    private async Task<AiHelperResult> SendAsync(Work work, CancellationToken token)
    {
        pending.Writer.TryWrite(work);
        await using var registration = token.Register(() => work.Answer.TrySetCanceled(token));
        try
        {
            var result = await work.Answer.Task;
            return result.Error is { } error && result.Content is null && result.Words is null
                ? throw new AiServiceException("Your Mac or Linux PC couldn't do it: " + error) : result;
        }
        finally
        {
            taken.TryRemove(work.Description.Id, out _);
        }
    }

    /// <summary>The models a helper may download: the same pinned files the server would use.</summary>
    public static IReadOnlyList<AiHelperModel> Catalog { get; } =
    [
        .. SpeechModelStore.Choices.Where(choice => SpeechModelStore.PublishedSha256.ContainsKey(choice.Name)).Select(choice =>
            new AiHelperModel(Speech, choice.Name, choice.Label, SpeechModelStore.SourceOf(choice.Name), choice.Bytes,
                SpeechModelStore.PublishedSha256[choice.Name], choice.Description)),
        .. TranslationModelStore.Pinned.Select(model => new AiHelperModel(Translation, model.Name,
            TranslationModelStore.Choices.First(choice => choice.Name == model.Name).Label, model.Source, model.Bytes, model.Sha256,
            TranslationModelStore.Choices.First(choice => choice.Name == model.Name).Description)),
    ];
}
