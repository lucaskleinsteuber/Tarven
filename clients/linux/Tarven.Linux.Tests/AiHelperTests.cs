using System.Net;
using System.Security.Cryptography;
using Tarven.Contracts;
using Tarven.Linux.Core.AiHelper;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Settings;
using Xunit;

namespace Tarven.Linux.Tests;

/// <summary>
/// This PC helping the server with AI subtitles: models checked by size and SHA-256, the work loop
/// with a scripted server and fake engines (no llama.cpp, whisper.cpp or network), and the pauses.
/// </summary>
public sealed class AiHelperTests : IDisposable
{
    private readonly string folder = Path.Combine(Path.GetTempPath(), "tarven-ai-helper-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
    }

    private static readonly byte[] SyntheticModel = [.. Enumerable.Range(0, 4096).Select(index => (byte)(index * 7))];

    private static AiHelperModel Model(string kind, string name, byte[] content, string? sha = null) => new(kind, name, name + " Label",
        new Uri($"https://models.invalid/{name}"), content.Length, sha ?? Convert.ToHexString(SHA256.HashData(content)), "A synthetic model.");

    private sealed class Serving(byte[] body) : HttpMessageHandler
    {
        public int Calls { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Calls++;
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(body) });
        }
    }

    [Fact]
    public async Task AModelIsKeptOnlyWhenItsSizeAndChecksumMatch()
    {
        var good = Model(AiModelStore.Translation, "qwen3.5-2b", SyntheticModel);
        var store = new AiModelStore(folder, () => new HttpClient(new Serving(SyntheticModel)));
        Assert.Empty(store.Installed(AiModelStore.Translation, [good]));
        await store.DownloadAsync(good, null, TestContext.Current.CancellationToken);
        Assert.True(store.IsInstalled(good));
        Assert.Equal(["qwen3.5-2b"], store.Installed(AiModelStore.Translation, [good]));
        Assert.Equal(SyntheticModel.Length, store.UsedBytes());
        Assert.Equal(Path.Combine(folder, "translation-qwen3.5-2b.gguf"), store.PathOf(good.Kind, good.Name));

        // Another checksum: the file is removed, nothing is left half-written.
        var tampered = Model(AiModelStore.Speech, "small", SyntheticModel, sha: new string('0', 64));
        var failure = await Assert.ThrowsAsync<ModelVerificationException>(() => store.DownloadAsync(tampered, null, TestContext.Current.CancellationToken));
        Assert.Contains("checksum", failure.Message, StringComparison.Ordinal);
        Assert.False(store.IsInstalled(tampered));
        Assert.DoesNotContain(Directory.GetFiles(folder), file => file.EndsWith(".part", StringComparison.Ordinal) || file.Contains("speech-small", StringComparison.Ordinal));

        // Another size: refused while it arrives.
        var shorter = new AiModelStore(folder, () => new HttpClient(new Serving(SyntheticModel[..100])));
        await Assert.ThrowsAsync<ModelVerificationException>(() => shorter.DownloadAsync(Model(AiModelStore.Speech, "base", SyntheticModel), null, TestContext.Current.CancellationToken));
        Assert.False(File.Exists(Path.Combine(folder, "speech-base.bin")));

        // Only secure addresses and plain names.
        await Assert.ThrowsAsync<ModelVerificationException>(() => store.DownloadAsync(good with { Source = new Uri("http://models.invalid/x") }, null, TestContext.Current.CancellationToken));
        Assert.Throws<ArgumentException>(() => store.PathOf(AiModelStore.Speech, "../escape"));

        store.Remove(good.Kind, good.Name);
        Assert.False(store.IsInstalled(good));
        Assert.Equal("1.3 GB", AiModelStore.Size(1_280_835_840));
        Assert.Equal("570 MB", AiModelStore.Size(570_000_000));
    }

    [Fact]
    public async Task TheCopyCountsEveryByte()
    {
        var model = Model(AiModelStore.Speech, "small", SyntheticModel);
        using var target = new MemoryStream();
        long reported = 0;
        await AiModelStore.CopyVerifiedAsync(new MemoryStream(SyntheticModel), target, model, new Progress<long>(value => reported = value), TestContext.Current.CancellationToken);
        Assert.Equal(SyntheticModel, target.ToArray());
        using var longer = new MemoryStream([.. SyntheticModel, 1]);
        await Assert.ThrowsAsync<ModelVerificationException>(() => AiModelStore.CopyVerifiedAsync(longer, Stream.Null, model, null, TestContext.Current.CancellationToken));
    }

    [Fact]
    public void LinuxRecommendsTheSmallerModelsByCores()
    {
        Assert.Equal("qwen3.5-2b", AiHelperRecommendation.Translation(8));
        Assert.Equal("qwen3.5-0.8b", AiHelperRecommendation.Translation(2));
        Assert.Equal("large-v3-turbo-q5_0", AiHelperRecommendation.Speech(12));
        Assert.Equal("small", AiHelperRecommendation.Speech(4));
    }

    private sealed class ScriptedTransport : IAiHelperTransport
    {
        public Queue<AiHelperWork?> Work { get; } = new();
        public List<AiHelperHeartbeat> Beats { get; } = [];
        public List<(Guid Id, AiHelperResult Result)> Results { get; } = [];
        public byte[] Sound { get; set; } = [];
        public AiHelperStatus Status { get; set; } = new(true, ["speech", "translation"], []);
        public TarvenApiException? Refusal { get; set; }
        public Action? OnEmpty { get; set; }

        public Task<AiHelperStatus> HeartbeatAsync(AiHelperHeartbeat beat, CancellationToken cancellation)
        {
            Beats.Add(beat);
            return Refusal is { } refused ? Task.FromException<AiHelperStatus>(refused) : Task.FromResult(Status);
        }

        public Task<AiHelperWork?> PollAsync(int waitSeconds, CancellationToken cancellation)
        {
            if (Work.Count > 0) return Task.FromResult(Work.Dequeue());
            OnEmpty?.Invoke();
            return Task.FromResult<AiHelperWork?>(null);
        }

        public Task<byte[]> AudioAsync(Guid workId, CancellationToken cancellation) => Task.FromResult(Sound);

        public Task ResultAsync(Guid workId, AiHelperResult result, CancellationToken cancellation)
        {
            Results.Add((workId, result));
            return Task.CompletedTask;
        }
    }

    private sealed class FakeChat(Func<string, string>? reply = null) : IChatEngine
    {
        public List<(string Model, string System, string User)> Chats { get; } = [];
        public int IdleChecks { get; private set; }
        public bool Disposed { get; private set; }

        public Task<string> ChatAsync(string modelPath, string system, string user, CancellationToken cancellation)
        {
            Chats.Add((modelPath, system, user));
            return Task.FromResult(reply?.Invoke(user) ?? "Hallo Welt");
        }

        public ValueTask StopIfIdleAsync()
        {
            IdleChecks++;
            return ValueTask.CompletedTask;
        }

        public ValueTask DisposeAsync()
        {
            Disposed = true;
            return ValueTask.CompletedTask;
        }
    }

    private sealed class FakeSpeech : ISpeechEngine
    {
        public short[]? Heard { get; private set; }
        public string? Language { get; private set; }
        public bool Fails { get; set; }

        public Task<IReadOnlyList<AiHelperWord>> RecognizeAsync(string modelPath, short[] samples, string language, CancellationToken cancellation)
        {
            if (Fails) throw new InvalidOperationException("The speech recognizer on this PC stopped with an error.");
            Heard = samples;
            Language = language;
            return Task.FromResult<IReadOnlyList<AiHelperWord>>([new AiHelperWord("Hello", 0.5, 0.9), new AiHelperWord("there.", 1.0, 1.4)]);
        }
    }

    private (AiModelStore Store, AiHelperModel Speech, AiHelperModel Translation) Installed()
    {
        Directory.CreateDirectory(folder);
        var speech = Model(AiModelStore.Speech, "small", SyntheticModel);
        var translation = Model(AiModelStore.Translation, "qwen3.5-2b", SyntheticModel);
        var store = new AiModelStore(folder);
        File.WriteAllBytes(store.PathOf(speech.Kind, speech.Name), SyntheticModel);
        File.WriteAllBytes(store.PathOf(translation.Kind, translation.Name), SyntheticModel);
        return (store, speech, translation);
    }

    [Fact]
    public async Task TheHelperTranslatesHearsAndReportsFailures()
    {
        var (store, speech, translation) = Installed();
        var transport = new ScriptedTransport { Status = new(true, ["speech", "translation"], [speech, translation]), Sound = [0x10, 0x00, 0xF0, 0xFF, 0x00, 0x80] };
        var chat = new FakeChat();
        var hearing = new FakeSpeech();
        var chatWork = new AiHelperWork(Guid.NewGuid(), "chat", "Translate into German.", "1\nHello world", "de", null);
        var speechWork = new AiHelperWork(Guid.NewGuid(), "speech", null, null, "en", 3);
        var failing = new AiHelperWork(Guid.NewGuid(), "speech", null, null, "en", 3);
        var unknown = new AiHelperWork(Guid.NewGuid(), "paint", null, null, null, null);
        transport.Work.Enqueue(chatWork);
        transport.Work.Enqueue(speechWork);
        using var stop = new CancellationTokenSource();
        var worker = new AiHelperWorker(transport, store, chat, hearing, () => null, delay: (_, _) =>
        {
            stop.Cancel();
            return Task.CompletedTask;
        });
        var status = await worker.BeatAsync(TestContext.Current.CancellationToken);
        Assert.True(status?.Chosen);
        // The second heartbeat names the models now that the catalog is known.
        Assert.Equal(["small"], transport.Beats[^1].SpeechModels);
        Assert.Equal(["qwen3.5-2b"], transport.Beats[^1].TranslationModels);
        Assert.True(transport.Beats[^1].Accepting);
        Assert.Equal("cpu", transport.Beats[^1].Acceleration);

        Assert.True(await worker.PollOnceAsync(TestContext.Current.CancellationToken));
        var (model, system, user) = Assert.Single(chat.Chats);
        Assert.Equal(store.PathOf(translation.Kind, translation.Name), model);
        Assert.Equal("Translate into German.", system);
        Assert.Equal("1\nHello world", user);
        Assert.Equal((chatWork.Id, new AiHelperResult("Hallo Welt", null, null)), transport.Results[0]);

        Assert.True(await worker.PollOnceAsync(TestContext.Current.CancellationToken));
        Assert.Equal([16, -16, short.MinValue], hearing.Heard);
        Assert.Equal("en", hearing.Language);
        Assert.Equal(speechWork.Id, transport.Results[1].Id);
        Assert.Equal(["Hello", "there."], transport.Results[1].Result.Words!.Select(word => word.Text));
        Assert.Null(transport.Results[1].Result.Error);

        hearing.Fails = true;
        transport.Work.Enqueue(failing);
        transport.Work.Enqueue(unknown);
        Assert.True(await worker.PollOnceAsync(TestContext.Current.CancellationToken));
        Assert.Equal(new AiHelperResult(null, null, "The speech recognizer on this PC stopped with an error."), transport.Results[2].Result);
        Assert.True(await worker.PollOnceAsync(TestContext.Current.CancellationToken));
        Assert.Equal(unknown.Id, transport.Results[3].Id);
        Assert.NotNull(transport.Results[3].Result.Error);
        Assert.Equal(2, worker.Done);

        // No work: the loop asks, stops the idle engine and waits for the next heartbeat.
        transport.OnEmpty = stop.Cancel;
        await worker.RunAsync(stop.Token);
        Assert.True(chat.IdleChecks >= 1);
        Assert.True(chat.Disposed);
    }

    [Fact]
    public async Task WithoutAModelTheHelperSaysSoInsteadOfGuessing()
    {
        Directory.CreateDirectory(folder);
        var transport = new ScriptedTransport();
        var worker = new AiHelperWorker(transport, new AiModelStore(folder), new FakeChat(), new FakeSpeech(), () => null);
        await worker.HandleAsync(new AiHelperWork(Guid.NewGuid(), "chat", "s", "u", "de", null), TestContext.Current.CancellationToken);
        Assert.Equal("This PC has no translation model yet.", transport.Results[0].Result.Error);
    }

    [Fact]
    public async Task AnotherOwnersDeviceIsToldPlainly()
    {
        Directory.CreateDirectory(folder);
        var transport = new ScriptedTransport
        {
            Refusal = new TarvenApiException(403, "ai_helper_not_allowed", "Only a Mac or Linux PC the owner signed in can help with AI subtitles."),
        };
        var worker = new AiHelperWorker(transport, new AiModelStore(folder), new FakeChat(), new FakeSpeech(), () => null, delay: (_, _) => Task.CompletedTask);
        await worker.RunAsync(TestContext.Current.CancellationToken);
        Assert.True(worker.NotAllowed);
        Assert.Contains("only a Mac or Linux PC the owner signed in", worker.State, StringComparison.Ordinal);
        Assert.Single(transport.Beats);
    }

    private sealed class Battery(bool hasBattery, bool onBattery) : IPowerSupply
    {
        public bool HasBattery { get; set; } = hasBattery;
        public bool OnBattery { get; set; } = onBattery;
    }

    [Fact]
    public async Task OnBatteryOrWhileTarvenPlaysThePcDoesntTakeWork()
    {
        var on = new AiHelperPreferences(Enabled: true);
        Assert.Null(AiHelperPause.Reason(on, new Battery(true, false), playing: false));
        Assert.Equal("Paused while this PC runs on its battery.", AiHelperPause.Reason(on, new Battery(true, true), playing: false));
        Assert.Null(AiHelperPause.Reason(on with { OnlyWhilePluggedIn = false }, new Battery(true, true), playing: false));
        Assert.Equal("Paused while Tarven plays something on this PC.", AiHelperPause.Reason(on, new Battery(false, false), playing: true));
        Assert.Equal("Off.", AiHelperPause.Reason(new AiHelperPreferences(), new Battery(false, false), playing: false));
        Assert.False(new AiHelperPreferences().Enabled);
        Assert.True(new AiHelperPreferences().OnlyWhilePluggedIn);

        // The heartbeat says so, and the worker doesn't ask for work meanwhile.
        var (store, speech, translation) = Installed();
        var battery = new Battery(true, true);
        var transport = new ScriptedTransport { Status = new(true, ["translation"], [speech, translation]) };
        transport.Work.Enqueue(new AiHelperWork(Guid.NewGuid(), "chat", "s", "u", "de", null));
        using var stop = new CancellationTokenSource();
        var worker = new AiHelperWorker(transport, store, new FakeChat(), new FakeSpeech(), () => AiHelperPause.Reason(on, battery, false), delay: (_, _) =>
        {
            stop.Cancel();
            return Task.CompletedTask;
        });
        await worker.RunAsync(stop.Token);
        Assert.All(transport.Beats, beat => Assert.False(beat.Accepting));
        Assert.Single(transport.Work);
        Assert.Equal("Paused while this PC runs on its battery.", worker.State);
    }

    [Fact]
    public void ThePowerSupplyIsReadFromTheKernelsFiles()
    {
        void Supply(string name, string type, string? online = null, string? status = null)
        {
            var path = Path.Combine(folder, name);
            Directory.CreateDirectory(path);
            File.WriteAllText(Path.Combine(path, "type"), type + "\n");
            if (online is not null) File.WriteAllText(Path.Combine(path, "online"), online + "\n");
            if (status is not null) File.WriteAllText(Path.Combine(path, "status"), status + "\n");
        }
        var desktop = new SysPowerSupply(Path.Combine(folder, "missing"));
        Assert.False(desktop.HasBattery);
        Assert.False(desktop.OnBattery);
        Supply("AC", "Mains", online: "1");
        Supply("BAT0", "Battery", status: "Charging");
        var laptop = new SysPowerSupply(folder);
        Assert.True(laptop.HasBattery);
        Assert.False(laptop.OnBattery);
        File.WriteAllText(Path.Combine(folder, "AC", "online"), "0\n");
        Assert.True(laptop.OnBattery);
    }

    [Fact]
    public void TheEnginesReadAndWriteLikeTheServer()
    {
        Assert.Equal("Hallo", AiTools.WithoutThinking("<think>Some reasoning\nover lines</think>\nHallo"));
        var words = AiTools.ParseWords("[00:00:01.000 --> 00:00:01.400]  Hello\n[00:00:01.400 --> 00:00:01.500] ,\n[00:00:02.000 --> 00:00:03.000]  [Music]\n[00:00:03.000 --> 00:00:03,500]  there\n");
        Assert.Equal([new AiHelperWord("Hello,", 1.0, 1.5), new AiHelperWord("there", 3.0, 3.5)], words);
        var wav = AiTools.Wav([1, -1]);
        Assert.Equal(48, wav.Length);
        Assert.Equal("RIFF", System.Text.Encoding.ASCII.GetString(wav, 0, 4));
        Assert.Equal(["-m", "/m.gguf", "--host", "127.0.0.1", "--port", "4000", "-c", "8192", "-np", "1", "-t", "3", "--no-webui", "-ngl", "0"],
            LlamaChatEngine.Arguments("/m.gguf", 4000, 3));
        Assert.Equal(["-m", "/m.bin", "-f", "-", "-l", "de", "-t", "2", "-ml", "1", "-sow", "-np"], WhisperSpeechEngine.Arguments("/m.bin", "de", 2));
        var request = LlamaChatEngine.Request("system", "user");
        Assert.False(request["chat_template_kwargs"]!["enable_thinking"]!.GetValue<bool>());
        var start = AiTools.StartInfo("/usr/lib/tarven-desktop/llama/llama-server", ["--no-webui"], input: false);
        Assert.False(start.UseShellExecute);
        Assert.Equal(["PATH"], start.Environment.Keys);
    }

    [Fact]
    public void TheHelperRunsOnlyWhenTurnedOnAndAProfileIsOpen()
    {
        Directory.CreateDirectory(folder);
        var store = new MemorySettingsStore();
        var made = 0;
        using var host = new AiHelperHost(store, new AiModelStore(folder), new Battery(false, false), () => false, transport =>
        {
            made++;
            return new AiHelperWorker(new ScriptedTransport(), new AiModelStore(folder), null, null, () => "Off.", delay: (_, cancellation) => Task.Delay(Timeout.Infinite, cancellation));
        });
        Assert.Equal("Off.", host.State);
        host.Preferences = host.Preferences with { Enabled = true };
        Assert.Null(host.Worker);
        Assert.Equal("Waiting for a profile to be open.", host.State);
        Assert.True(AiHelperPreferences.Load(store).Enabled);
        Assert.Equal(0, made);
    }

    [Fact]
    public void OnlyBetweenCertainHoursAndAtMostSomeCores()
    {
        var power = new Battery(false, false);
        var night = new AiHelperPreferences(Enabled: true, OnlyWhilePluggedIn: false, OnlyBetweenHours: true, HoursFrom: 22, HoursTo: 7);
        Assert.Equal("Waiting for the hours you chose (22:00–07:00).", AiHelperPause.Reason(night, power, playing: false, hourNow: 15));
        Assert.Null(AiHelperPause.Reason(night, power, playing: false, hourNow: 23));
        Assert.Null(AiHelperPause.Reason(night, power, playing: false, hourNow: 3));
        Assert.Null(AiHelperPause.Reason(night with { OnlyBetweenHours = false }, power, playing: false, hourNow: 15));
        Assert.Equal(8, AiTools.ThreadsFor(10, 0));
        Assert.Equal(2, AiTools.ThreadsFor(10, 2));
        Assert.Equal(1, AiTools.ThreadsFor(2, 4));
    }
}
