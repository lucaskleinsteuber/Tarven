using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.RegularExpressions;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services;
using Tarven.Server.Services.AiTools;
using Tarven.Server.Services.Speech;
using Tarven.Server.Services.Translation;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>
/// Translated subtitles and own models (28.11.2026): the line rules, the home-network rule, the
/// settings with their secret key, the model checks and a whole translation through the real server
/// with an invented engine (no real model and no network).
/// </summary>
[Collection(LiveConversionRuns.Name)]
public sealed partial class TranslationAndOwnModelTests
{
    private static SubtitleCue Cue(double start, params string[] lines) => new(start, start + 2, lines);

    /// <summary>Answers "N: [de] text" for every numbered line, or a broken answer when told to.</summary>
    private static string Translate(string user, Func<int, bool>? drop = null)
    {
        var lines = user.Split('\n', StringSplitOptions.RemoveEmptyEntries)
            .Select(line => NumberedLine().Match(line)).Where(match => match.Success)
            .Where(match => drop is null || !drop(int.Parse(match.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture)))
            .Select(match => $"{match.Groups[1].Value}: [de] {match.Groups[2].Value}");
        return string.Join('\n', lines);
    }

    [GeneratedRegex(@"^(\d+): (.*)$")]
    private static partial Regex NumberedLine();

    [Fact]
    public async Task SubtitlesAreTranslatedInBatchesAndKeepTheirTimes()
    {
        var cues = Enumerable.Range(0, 45).Select(index => Cue(index * 3, $"Line {index}", index % 5 == 0 ? "second" : "")).Select(cue => cue with { Lines = [.. cue.Lines.Where(line => line.Length > 0)] }).ToList();
        var calls = 0;
        var waits = 0;
        double last = 0;
        var translated = await SubtitleTranslator.TranslateAsync(cues, "en", "de",
            (system, user, _) =>
            {
                calls++;
                Assert.Contains("into German", system, StringComparison.Ordinal);
                return Task.FromResult(Translate(user));
            },
            _ => { waits++; return Task.CompletedTask; }, share => last = share, CancellationToken.None);
        Assert.Equal(3, calls);
        Assert.Equal(3, waits);
        Assert.Equal(1, last);
        Assert.Equal(cues.Select(cue => (cue.Start, cue.End)), translated.Select(cue => (cue.Start, cue.End)));
        Assert.Equal(["[de] Line 0", "second"], translated[0].Lines);
        Assert.Equal(["[de] Line 1"], translated[1].Lines);
    }

    [Fact]
    public async Task AccurateTranslatesFewerAtATimeAndShowsTheSubtitlesBefore()
    {
        var cues = Enumerable.Range(0, 20).Select(index => Cue(index * 3, $"Line {index}")).ToList();
        var prompts = new List<string>();
        var translated = await SubtitleTranslator.TranslateAsync(cues, "en", "de",
            (_, user, _) =>
            {
                prompts.Add(user);
                return Task.FromResult(Translate(user));
            },
            _ => Task.CompletedTask, _ => { }, CancellationToken.None, TranslationQuality.Accurate);
        Assert.Equal(3, prompts.Count);
        Assert.DoesNotContain("already translated", prompts[0], StringComparison.Ordinal);
        // The second request shows the six subtitles before it, translated, without numbers.
        Assert.Contains("- [de] Line 2\n", prompts[1], StringComparison.Ordinal);
        Assert.Contains("- [de] Line 7\n", prompts[1], StringComparison.Ordinal);
        Assert.DoesNotContain("- [de] Line 1\n", prompts[1], StringComparison.Ordinal);
        Assert.StartsWith("9: Line 8", prompts[1][(prompts[1].IndexOf("Translate these:\n", StringComparison.Ordinal) + 17)..], StringComparison.Ordinal);
        Assert.Equal(cues.Select(cue => $"[de] {cue.Lines[0]}"), translated.Select(cue => cue.Lines[0]));
    }

    [Fact]
    public async Task ABatchThatComesBackWrongIsSplitAndALostLineKeepsItsWords()
    {
        var cues = Enumerable.Range(0, 8).Select(index => Cue(index * 3, $"Line {index}")).ToList();
        var asked = new List<int>();
        var translated = await SubtitleTranslator.TranslateAsync(cues, null, "de",
            (_, user, _) =>
            {
                var count = user.Split('\n', StringSplitOptions.RemoveEmptyEntries).Length;
                asked.Add(count);
                // The model always loses subtitle 6.
                return Task.FromResult(Translate(user, number => number == 6));
            },
            _ => Task.CompletedTask, _ => { }, CancellationToken.None);
        Assert.Equal(8, translated.Count);
        Assert.Equal(["Line 5"], translated[5].Lines);
        Assert.Equal(["[de] Line 4"], translated[4].Lines);
        Assert.Equal(8, asked[0]);
        Assert.Contains(1, asked);
        Assert.Null(SubtitleTranslator.Parse("1: a\n3: c", 1, 2));
        Assert.Equal(["a", "b"], SubtitleTranslator.Parse("1) a | b", 1, 1)![0]);
    }

    [Theory]
    [InlineData("127.0.0.1", true)]
    [InlineData("::1", true)]
    [InlineData("192.168.178.22", true)]
    [InlineData("10.0.0.5", true)]
    [InlineData("172.20.1.1", true)]
    [InlineData("169.254.10.10", true)]
    [InlineData("100.101.102.103", true)]
    [InlineData("fd12:3456::1", true)]
    [InlineData("fe80::1", true)]
    [InlineData("8.8.8.8", false)]
    [InlineData("172.32.0.1", false)]
    [InlineData("100.128.0.1", false)]
    [InlineData("2001:4860:4860::8888", false)]
    [InlineData("::ffff:8.8.8.8", false)]
    [InlineData("::ffff:192.168.1.2", true)]
    public void OnlyHomeAddressesAreUsed(string address, bool home) =>
        Assert.Equal(home, HomeNetworkGuard.IsHomeAddress(IPAddress.Parse(address)));

    [Fact]
    public async Task AConnectionToAPublicAddressIsRefusedWhateverTheName()
    {
        using var http = new HttpClient(HomeNetworkGuard.CreateHandler());
        var refused = await Assert.ThrowsAsync<HttpRequestException>(() => http.GetAsync(new Uri("http://8.8.8.8:11434/v1/models")));
        Assert.Contains("home network", refused.Message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task OwnServicesMustBeAtHomeAndTheirKeyStaysOnTheServer()
    {
        var directory = TestPaths.CreateDataDirectory();
        try
        {
            var store = new AiServiceSettingsStore(new ServerRuntimeOptions(directory, Path.Combine(directory, "unused.db"), "http://127.0.0.1:0", "Invented", false, 43111, "127.0.0.1", "synthetic", null, false));
            Assert.False(store.Load(AiServiceSettingsStore.Translation).UsesService);
            var outside = await Assert.ThrowsAsync<MetadataException>(() => store.SaveAsync(AiServiceSettingsStore.Translation,
                new UpdateAiServiceRequest(AiEngineMode.Service, "http://8.8.8.8:11434", "qwen3.5:2b"), CancellationToken.None));
            Assert.Equal("service_not_home", outside.Code);
            await Assert.ThrowsAsync<MetadataException>(() => store.SaveAsync(AiServiceSettingsStore.Translation,
                new UpdateAiServiceRequest(AiEngineMode.Service, "ftp://192.168.1.2", null), CancellationToken.None));
            await store.SaveAsync(AiServiceSettingsStore.Translation,
                new UpdateAiServiceRequest(AiEngineMode.Service, "http://192.168.1.20:11434", "qwen3.5:2b", "secret-key"), CancellationToken.None);
            var saved = store.Load(AiServiceSettingsStore.Translation);
            Assert.True(saved.UsesService);
            Assert.Equal("secret-key", saved.ApiKey);
            Assert.Equal(new AiServiceSettings(AiEngineMode.Service, "http://192.168.1.20:11434/", "qwen3.5:2b", true), saved.Public);
            Assert.DoesNotContain("secret-key", File.ReadAllText(Path.Combine(directory, "ai-services.json")), StringComparison.Ordinal);
            Assert.False(store.Load(AiServiceSettingsStore.Speech).UsesService);
            await store.SaveAsync(AiServiceSettingsStore.Translation,
                new UpdateAiServiceRequest(AiEngineMode.BuiltIn, "http://192.168.1.20:11434", null, RemoveKey: true), CancellationToken.None);
            Assert.False(store.Load(AiServiceSettingsStore.Translation).UsesService);
            Assert.Null(store.Load(AiServiceSettingsStore.Translation).ApiKey);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public void BuiltInModelsArePinnedAndTheEngineListensOnlyHere()
    {
        Assert.All(TranslationModelStore.Pinned, model =>
        {
            Assert.Equal(64, model.Sha256.Length);
            Assert.Equal(Uri.UriSchemeHttps, model.Source.Scheme);
            Assert.DoesNotContain("/main/", model.Source.AbsolutePath, StringComparison.Ordinal);
            Assert.Contains(TranslationModelStore.Choices, choice => choice.Name == model.Name && choice.Bytes == model.Bytes);
        });
        Assert.Contains("large-v3-turbo-q5_0", SpeechModelStore.PublishedSha256.Keys);
        var arguments = LlamaServerHost.Arguments("/data/TranslationModels/qwen3.5-2b.gguf", 50123, 4);
        Assert.Equal("127.0.0.1", arguments[arguments.ToList().IndexOf("--host") + 1]);
        Assert.Equal(new Uri("http://host:11434/v1/chat/completions"), OpenAiCompatibleClient.Endpoint(new Uri("http://host:11434"), "chat/completions"));
        Assert.Equal(new Uri("http://host:1234/v1/audio/transcriptions"), OpenAiCompatibleClient.Endpoint(new Uri("http://host:1234/v1/"), "audio/transcriptions"));
    }

    [Fact]
    public async Task AnOwnModelMustBeAModelFile()
    {
        var directory = TestPaths.CreateDataDirectory();
        try
        {
            var target = Path.Combine(directory, "own.gguf");
            using var notAModel = new HttpClient(new FixedHandler(Encoding.UTF8.GetBytes("<html>not a model</html>")));
            var problem = await Assert.ThrowsAsync<InvalidDataException>(() => ModelDownloader.DownloadAsync(notAModel, new Uri("https://example.invalid/model.gguf"),
                target, null, ModelDownloader.IsGguf, (_, _) => { }, TimeSpan.FromSeconds(5), CancellationToken.None));
            Assert.Contains("model file", problem.Message, StringComparison.Ordinal);
            Assert.False(File.Exists(target));
            Assert.Empty(Directory.GetFiles(directory));
            using var model = new HttpClient(new FixedHandler([.. "GGUF"u8, 3, 0, 0, 0]));
            await ModelDownloader.DownloadAsync(model, new Uri("https://example.invalid/model.gguf"), target, null, ModelDownloader.IsGguf,
                (_, _) => { }, TimeSpan.FromSeconds(5), CancellationToken.None);
            Assert.True(ModelDownloader.IsGguf(target));
            Assert.False(ModelDownloader.IsGgml(target));
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public void ServiceWordsComeFromWordTimesOrSegmentsAndJobsNeverHoldADatabase()
    {
        var words = OpenAiCompatibleClient.Words(new OpenAiCompatibleClient.TranscriptionResponse(
            [new("Hello", 0.5, 0.9), new(" there", 1.0, 1.3)], null));
        Assert.Equal([new SpeechWord("Hello", 0.5, 0.9), new SpeechWord("there", 1.0, 1.3)], words);
        var spread = OpenAiCompatibleClient.Words(new OpenAiCompatibleClient.TranscriptionResponse(null, [new("one two", 2, 3)]));
        Assert.Equal([new SpeechWord("one", 2, 2.5), new SpeechWord("two", 2.5, 3)], spread);
        Assert.Equal("German · Translated", DownloadedSubtitleStore.TrackTitle(new StoredSubtitle(Guid.NewGuid(), "de", false, false,
            SubtitleDownloadService.TranslatedProviderName, "de", null, DateTimeOffset.UtcNow, false)));
        // The scoped download service (with its database context) is never held by a singleton job service.
        foreach (var service in new[] { typeof(SpeechJobService), typeof(SubtitleTranslationService) })
            Assert.All(service.GetConstructors().SelectMany(constructor => constructor.GetParameters()),
                parameter => Assert.NotEqual(typeof(SubtitleDownloadService), parameter.ParameterType));
    }

    [FfmpegFact]
    public async Task ATranslationIsSavedAsATrackAndStoresNothingElse()
    {
        var ffmpeg = FfmpegTestTools.RequireInstalled();
        var parent = TestPaths.CreateDataDirectory();
        var root = Path.Combine(parent, "Invented Films");
        Directory.CreateDirectory(root);
        try
        {
            var video = Path.Combine(root, "Invented Film (2024).mkv");
            await EncodeAsync(ffmpeg, video);
            var sidecar = Path.Combine(root, "Invented Film (2024).en.srt");
            await File.WriteAllTextAsync(sidecar, SubtitleCueBuilder.SubRip([Cue(1, "Where were you?"), Cue(4, "At home.", "All night.")]));
            var before = (File.GetLastWriteTimeUtc(video), new FileInfo(video).Length, File.ReadAllText(sidecar));
            var engine = new InventedEngineHost();
            using var factory = new TarvenServerFactory(configureServices: services =>
            {
                services.RemoveAll<LiveConversionService>();
                services.AddSingleton(provider => new LiveConversionService(
                    new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Tarven:Ffmpeg"] = ffmpeg }).Build(),
                    provider.GetRequiredService<ServerRuntimeOptions>(), NullLogger<LiveConversionService>.Instance));
                services.RemoveAll<ITranslationEngineHost>();
                services.AddSingleton<ITranslationEngineHost>(engine);
                services.RemoveAll<OpenAiCompatibleClient>();
                services.AddSingleton(new OpenAiCompatibleClient(new HttpClient(new ChatHandler())));
            });
            using var client = factory.CreateClient();
            var owner = await ApiTestClient.SetupOwnerAsync(client);
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", owner.Token);
            var filmId = await AddFilmAsync(factory, root, video);

            using (var capabilities = await client.GetAsync("/api/v1/capabilities"))
                Assert.Contains(ServerFeatures.SubtitleTranslation, (await ApiTestClient.ReadAsync<ClientCapabilitiesResponse>(capabilities)).Capabilities);
            var state = await client.GetFromJsonAsync<MediaTranslationResponse>($"/api/v1/media/{filmId}/translation", ApiTestClient.JsonOptions);
            Assert.True(state is { Available: true, Ready: false, Job: null });
            using (var refused = await client.PostAsJsonAsync($"/api/v1/media/{filmId}/translation", new StartTranslationRequest(1000, "de"), ApiTestClient.JsonOptions))
                Assert.Equal(HttpStatusCode.Conflict, refused.StatusCode);

            var models = Path.Combine(factory.DataDirectory, TranslationModelStore.FolderName);
            Directory.CreateDirectory(models);
            await File.WriteAllBytesAsync(Path.Combine(models, "qwen3.5-2b.gguf"), [.. "GGUF"u8, 3, 0, 0, 0]);
            var settings = await client.GetFromJsonAsync<ServerTranslationSettings>("/api/v1/server/translation", ApiTestClient.JsonOptions);
            Assert.True(settings is { Available: true, Model: "qwen3.5-2b", Ready: true, Service.Mode: AiEngineMode.BuiltIn });

            var dataFiles = Directory.EnumerateFiles(factory.DataDirectory, "*", SearchOption.AllDirectories).ToHashSet(StringComparer.Ordinal);
            using (var started = await client.PostAsJsonAsync($"/api/v1/media/{filmId}/translation", new StartTranslationRequest(1000, "de", "en"), ApiTestClient.JsonOptions))
                Assert.Equal(HttpStatusCode.OK, started.StatusCode);
            await factory.Services.GetRequiredService<SubtitleTranslationService>().RunNextAsync(CancellationToken.None);
            var done = await client.GetFromJsonAsync<MediaTranslationResponse>($"/api/v1/media/{filmId}/translation", ApiTestClient.JsonOptions);
            Assert.True(done?.Job is { State: TranslationJobState.Done, Progress: 1, SubtitleId: not null }, done?.Job?.Message);
            Assert.True(engine.Started && engine.Stopped);

            var added = Directory.EnumerateFiles(factory.DataDirectory, "*", SearchOption.AllDirectories).Except(dataFiles)
                .Where(file => !Path.GetRelativePath(factory.DataDirectory, file).StartsWith("tarven.db", StringComparison.Ordinal)).ToList();
            Assert.All(added, file => Assert.StartsWith("Subtitles" + Path.DirectorySeparatorChar, Path.GetRelativePath(factory.DataDirectory, file), StringComparison.Ordinal));
            var text = await File.ReadAllTextAsync(added.Single(file => file.EndsWith(".srt", StringComparison.OrdinalIgnoreCase)));
            Assert.Contains("00:00:01,000 --> 00:00:03,000\n[de] Where were you?", text, StringComparison.Ordinal);
            Assert.Contains("[de] At home.\nAll night.", text, StringComparison.Ordinal);
            Assert.Equal(before, (File.GetLastWriteTimeUtc(video), new FileInfo(video).Length, File.ReadAllText(sidecar)));
            Assert.Equal(new[] { video, sidecar }.Order(StringComparer.Ordinal), Directory.GetFiles(root).Order(StringComparer.Ordinal));

            using (var cleared = await client.DeleteAsync("/api/v1/server/translation/model"))
                Assert.Equal(HttpStatusCode.OK, cleared.StatusCode);
            Assert.Empty(Directory.GetFiles(models));
        }
        finally
        {
            Directory.Delete(parent, recursive: true);
        }
    }

    private sealed class InventedEngineHost : ITranslationEngineHost
    {
        public bool Available => true;

        public bool Started { get; private set; }

        public bool Stopped { get; private set; }

        public Task<IRunningEngine> StartAsync(string modelPath, CancellationToken cancellationToken)
        {
            Assert.EndsWith("qwen3.5-2b.gguf", modelPath, StringComparison.Ordinal);
            Started = true;
            return Task.FromResult<IRunningEngine>(new Running(this));
        }

        private sealed class Running(InventedEngineHost host) : IRunningEngine
        {
            public Uri Address { get; } = new("http://127.0.0.1:9/");

            public bool Pause(bool paused) => true;

            public ValueTask DisposeAsync()
            {
                host.Stopped = true;
                return ValueTask.CompletedTask;
            }
        }
    }

    /// <summary>An invented chat service: it "translates" every numbered line by marking it.</summary>
    private sealed class ChatHandler : HttpMessageHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Assert.Equal("/v1/chat/completions", request.RequestUri!.AbsolutePath);
            using var body = System.Text.Json.JsonDocument.Parse(await request.Content!.ReadAsStringAsync(cancellationToken));
            var user = body.RootElement.GetProperty("messages")[1].GetProperty("content").GetString()!;
            var answer = new { choices = new[] { new { message = new { role = "assistant", content = "<think>A subtitle.</think>" + Translate(user) } } } };
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(answer) };
        }
    }

    private sealed class FixedHandler(byte[] body) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(body) });
    }

    private static async Task<Guid> AddFilmAsync(TarvenServerFactory factory, string root, string path)
    {
        using var scope = factory.Services.CreateScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var now = DateTimeOffset.UtcNow;
        var library = new LibraryRoot
        {
            Id = Guid.NewGuid(),
            Name = "Invented Films",
            Path = root,
            NormalizedPath = MediaPath.Normalize(root),
            Kind = LibraryKind.Movies,
            Availability = LibraryAvailability.Available,
            CreatedAt = now,
        };
        var film = new MediaItem
        {
            Id = Guid.NewGuid(),
            LibraryRoot = library,
            LibraryRootId = library.Id,
            Kind = MediaKind.Movie,
            SourcePath = path,
            NormalizedSourcePath = MediaPath.Normalize(path),
            DetectedTitle = "Invented Film",
            Category = string.Empty,
            Extension = Path.GetExtension(path),
            FileSize = new FileInfo(path).Length,
            FileModifiedAt = new DateTimeOffset(File.GetLastWriteTimeUtc(path), TimeSpan.Zero),
            Availability = MediaAvailability.Available,
            CreatedAt = now,
            UpdatedAt = now,
        };
        database.MediaItems.Add(film);
        await database.SaveChangesAsync();
        return film.Id;
    }

    private static async Task EncodeAsync(string ffmpeg, string path)
    {
        var start = new System.Diagnostics.ProcessStartInfo(ffmpeg) { RedirectStandardError = true, UseShellExecute = false };
        foreach (var argument in new[] { "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=11025:cl=mono", "-t", "6", "-c:a", "aac", path })
            start.ArgumentList.Add(argument);
        using var process = System.Diagnostics.Process.Start(start)!;
        var errors = process.StandardError.ReadToEndAsync();
        await process.WaitForExitAsync();
        Assert.True(process.ExitCode == 0, await errors);
    }
}
