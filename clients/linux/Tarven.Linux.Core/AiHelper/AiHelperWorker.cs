using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Library;

namespace Tarven.Linux.Core.AiHelper;

/// <summary>The helper's requests to its server; the open profile's connection sends them, tests a fake.</summary>
public interface IAiHelperTransport
{
    Task<AiHelperStatus> HeartbeatAsync(AiHelperHeartbeat beat, CancellationToken cancellation);

    Task<AiHelperWork?> PollAsync(int waitSeconds, CancellationToken cancellation);

    Task<byte[]> AudioAsync(Guid workId, CancellationToken cancellation);

    Task ResultAsync(Guid workId, AiHelperResult result, CancellationToken cancellation);
}

/// <summary>The helper's requests over the open profile's pinned connection.</summary>
public sealed class ServerAiHelperTransport(LibraryClient client) : IAiHelperTransport
{
    public Task<AiHelperStatus> HeartbeatAsync(AiHelperHeartbeat beat, CancellationToken cancellation) => client.AiHeartbeatAsync(beat, cancellation);

    public Task<AiHelperWork?> PollAsync(int waitSeconds, CancellationToken cancellation) => client.AiPollAsync(waitSeconds, cancellation);

    public Task<byte[]> AudioAsync(Guid workId, CancellationToken cancellation) => client.AiAudioAsync(workId, cancellation);

    public Task ResultAsync(Guid workId, AiHelperResult result, CancellationToken cancellation) => client.AiResultAsync(workId, result, cancellation);
}

/// <summary>
/// This PC helping the server with AI subtitles ("ai-helper-v1"), while Tarven is open and the
/// person turned it on: it tells the server every 30 seconds which models it has and whether it
/// takes work now (not on battery when that is chosen, not while Tarven plays something here), and
/// while the server chose it, it asks for work and does it with the bundled llama.cpp or whisper.cpp.
/// Sound and text exist only in memory, here as on the server.
/// </summary>
public sealed class AiHelperWorker : ObservableObject
{
    public static readonly TimeSpan HeartbeatInterval = TimeSpan.FromSeconds(30);

    /// <summary>How long one ask for work waits; below the connection's 20-second limit.</summary>
    public const int PollSeconds = 15;

    private readonly IAiHelperTransport transport;
    private readonly AiModelStore models;
    private readonly IChatEngine? chat;
    private readonly ISpeechEngine? speech;
    private readonly Func<string?> pausedBecause;
    private readonly TimeProvider time;
    private readonly Func<TimeSpan, CancellationToken, Task> delay;
    private string state = "Starting…";
    private IReadOnlyList<AiHelperModel> catalog = [];
    private bool chosen;
    private bool notAllowed;

    /// <param name="chat">llama.cpp, or null when this build has none.</param>
    /// <param name="speech">whisper.cpp, or null when this build has none.</param>
    /// <param name="pausedBecause">Why this PC shouldn't work now, or null when it may.</param>
    public AiHelperWorker(IAiHelperTransport transport, AiModelStore models, IChatEngine? chat, ISpeechEngine? speech,
        Func<string?> pausedBecause, TimeProvider? time = null, Func<TimeSpan, CancellationToken, Task>? delay = null)
    {
        this.transport = transport;
        this.models = models;
        this.chat = chat;
        this.speech = speech;
        this.pausedBecause = pausedBecause;
        this.time = time ?? TimeProvider.System;
        this.delay = delay ?? ((wait, cancellation) => Task.Delay(wait, this.time, cancellation));
    }

    /// <summary>The state line for Settings › AI Helper.</summary>
    public string State
    {
        get => state;
        private set => SetProperty(ref state, value);
    }

    /// <summary>The models the server offers, from its last answer.</summary>
    public IReadOnlyList<AiHelperModel> Catalog
    {
        get => catalog;
        private set => SetProperty(ref catalog, value);
    }

    /// <summary>The server lets this PC take work now.</summary>
    public bool Chosen
    {
        get => chosen;
        private set => SetProperty(ref chosen, value);
    }

    /// <summary>The server said this device may not help (it isn't signed in by the owner).</summary>
    public bool NotAllowed
    {
        get => notAllowed;
        private set => SetProperty(ref notAllowed, value);
    }

    /// <summary>Pieces of work done since the app opened.</summary>
    public int Done { get; private set; }

    public async Task RunAsync(CancellationToken cancellation)
    {
        try
        {
            while (!cancellation.IsCancellationRequested)
            {
                var status = await BeatAsync(cancellation);
                if (NotAllowed) return;
                var beat = time.GetUtcNow();
                while (status is { Chosen: true } && pausedBecause() is null && time.GetUtcNow() - beat < HeartbeatInterval
                    && !cancellation.IsCancellationRequested)
                {
                    if (!await PollOnceAsync(cancellation)) break;
                }
                if (chat is not null) await chat.StopIfIdleAsync();
                var left = HeartbeatInterval - (time.GetUtcNow() - beat);
                if (left > TimeSpan.Zero) await delay(left, cancellation);
            }
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
        }
        finally
        {
            if (chat is not null) await chat.DisposeAsync();
        }
    }

    /// <summary>The models this PC has and can run now.</summary>
    public AiHelperHeartbeat Heartbeat()
    {
        var paused = pausedBecause();
        return new AiHelperHeartbeat(
            speech is null ? [] : models.Installed(AiModelStore.Speech, Catalog),
            chat is null ? [] : models.Installed(AiModelStore.Translation, Catalog),
            Accepting: paused is null,
            Acceleration: "cpu");
    }

    /// <summary>One heartbeat; the answer says whether this PC is chosen. Null when the server didn't answer.</summary>
    internal async Task<AiHelperStatus?> BeatAsync(CancellationToken cancellation)
    {
        var beat = Heartbeat();
        AiHelperStatus status;
        try
        {
            status = await transport.HeartbeatAsync(beat, cancellation);
        }
        catch (TarvenApiException failure) when (failure.Status == 403)
        {
            NotAllowed = true;
            Chosen = false;
            State = failure.Code == "ai_helper_not_allowed" || failure.Message.Length == 0
                ? "The server doesn't let this PC help: only a Mac or Linux PC the owner signed in can do AI subtitles."
                : failure.Message;
            return null;
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException)
        {
            Chosen = false;
            State = "The server can't be reached. Tarven tries again shortly.";
            return null;
        }
        Catalog = status.Catalog;
        // Models downloaded since: the next heartbeat names them; this one already knew the catalog only now.
        if (beat.SpeechModels.Count == 0 && beat.TranslationModels.Count == 0 && Heartbeat() is { } fresh
            && (fresh.SpeechModels.Count > 0 || fresh.TranslationModels.Count > 0))
            status = await transport.HeartbeatAsync(fresh, cancellation);
        Chosen = status.Chosen;
        State = Describe(status);
        return status;
    }

    private string Describe(AiHelperStatus status)
    {
        if (pausedBecause() is { } reason) return reason;
        var beat = Heartbeat();
        if (beat.SpeechModels.Count == 0 && beat.TranslationModels.Count == 0) return "Download a model below so this PC can help.";
        if (status.Wanted.Count == 0) return "Ready. The server does its AI subtitles itself; the owner can choose this PC in Settings › Server › Where AI Runs.";
        if (!status.Chosen) return "Ready. The server uses another computer for its AI subtitles.";
        return "Ready. Waiting for work from the server.";
    }

    /// <summary>Asks for work once and does it; false when the server had none or couldn't be asked.</summary>
    internal async Task<bool> PollOnceAsync(CancellationToken cancellation)
    {
        AiHelperWork? work;
        try
        {
            work = await transport.PollAsync(PollSeconds, cancellation);
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException)
        {
            return false;
        }
        if (work is null) return true;
        await HandleAsync(work, cancellation);
        return true;
    }

    /// <summary>Does one piece of work and sends the answer, or why it failed.</summary>
    internal async Task HandleAsync(AiHelperWork work, CancellationToken cancellation)
    {
        AiHelperResult result;
        try
        {
            result = work.Kind switch
            {
                "chat" => await ChatAsync(work, cancellation),
                "speech" => await SpeechAsync(work, cancellation),
                _ => new AiHelperResult(null, null, "This PC doesn't know this kind of work. Update Tarven here."),
            };
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception failure) when (failure is InvalidOperationException or TimeoutException or IOException or HttpRequestException
            or TarvenApiException or System.ComponentModel.Win32Exception or OperationCanceledException or System.Text.Json.JsonException)
        {
            result = new AiHelperResult(null, null, failure is TarvenApiException or HttpRequestException
                ? "This PC couldn't fetch the work."
                : failure.Message.Length is > 0 and <= 200 ? failure.Message : "The AI program on this PC stopped with an error.");
        }
        try
        {
            await transport.ResultAsync(work.Id, result, cancellation);
            if (result.Error is null) Done++;
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException)
        {
            // The server gives the work to someone else after ten minutes without an answer.
        }
        State = result.Error is { } error ? "The last piece of work failed: " + error : "Ready. Waiting for work from the server.";
    }

    private async Task<AiHelperResult> ChatAsync(AiHelperWork work, CancellationToken cancellation)
    {
        if (chat is null) return new(null, null, "This PC has no translation engine.");
        if (Best(AiModelStore.Translation) is not { } model) return new(null, null, "This PC has no translation model yet.");
        State = "Translating subtitles for the server…";
        var reply = await chat.ChatAsync(models.PathOf(model.Kind, model.Name), work.System ?? "", work.User ?? "", cancellation);
        return new(reply, null, null);
    }

    private async Task<AiHelperResult> SpeechAsync(AiHelperWork work, CancellationToken cancellation)
    {
        if (speech is null) return new(null, null, "This PC has no speech recognizer.");
        if (Best(AiModelStore.Speech) is not { } model) return new(null, null, "This PC has no speech model yet.");
        State = "Listening to speech for the server…";
        var sound = await transport.AudioAsync(work.Id, cancellation);
        var words = await speech.RecognizeAsync(models.PathOf(model.Kind, model.Name), AiTools.Samples(sound),
            string.IsNullOrWhiteSpace(work.Language) ? "auto" : work.Language, cancellation);
        return new(null, words, null);
    }

    /// <summary>The largest model of a kind this PC has: usually the most accurate one.</summary>
    private AiHelperModel? Best(string kind) => Catalog.Where(model => model.Kind == kind && models.IsInstalled(model))
        .OrderByDescending(model => model.Bytes).FirstOrDefault();
}
