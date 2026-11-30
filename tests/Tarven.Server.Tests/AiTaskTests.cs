using System.Net;
using System.Net.Http.Json;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services;
using Tarven.Server.Services.AiTools;
using Tarven.Server.Services.Translation;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>
/// AI subtitles as tasks ("ai-tasks-v1", 30.11.2026): a whole series is looked at episode by
/// episode, titles that have the language already are left out, the subtitles to translate are
/// chosen, and rules queue new titles. Invented files and an invented engine only.
/// </summary>
public sealed class AiTaskTests
{
    [Fact]
    public async Task ASeriesIsQueuedEpisodeByEpisodeAndTitlesWithTheLanguageAreLeftOut()
    {
        var parent = TestPaths.CreateDataDirectory();
        try
        {
            using var factory = Factory();
            using var client = factory.CreateClient();
            var owner = await ApiTestClient.SetupOwnerAsync(client);
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", owner.Token);
            ReadyModel(factory);
            var root = Path.Combine(parent, "Invented Shows");
            var (series, episodes) = await AddSeriesAsync(factory, root, ("de", 1), ("en", 2), (null, 3));

            using (var capabilities = await client.GetAsync("/api/v1/capabilities"))
                Assert.Contains(ServerFeatures.AiTasks, (await ApiTestClient.ReadAsync<ClientCapabilitiesResponse>(capabilities)).Capabilities);

            using (var started = await client.PostAsJsonAsync("/api/v1/server/ai/tasks",
                new StartAiTaskRequest(series, AiTaskKind.Translate, "de", SeasonNumber: 1), ApiTestClient.JsonOptions))
            {
                Assert.Equal(HttpStatusCode.OK, started.StatusCode);
                Assert.Equal(3, (await ApiTestClient.ReadAsync<StartAiTaskResponse>(started)).Queued);
            }
            await factory.Services.GetRequiredService<AiTaskService>().RunPendingAsync(CancellationToken.None);

            var list = await client.GetFromJsonAsync<AiTasksResponse>("/api/v1/server/ai/tasks", ApiTestClient.JsonOptions);
            Assert.NotNull(list);
            Assert.Equal("server", list.TranslationWorker);
            Assert.Equal(0, list.Preparing);
            var german = Assert.Single(list.Items, item => item.MediaId == episodes[0]);
            Assert.Equal(("skipped", "Has German subtitles already."), (german.State, german.Message));
            var english = Assert.Single(list.Items, item => item.MediaId == episodes[1]);
            Assert.Equal((AiTaskKind.Translate, "waiting", "de"), (english.Kind, english.State, english.Language));
            var none = Assert.Single(list.Items, item => item.MediaId == episodes[2]);
            Assert.Equal(("skipped", "Has no subtitles to translate."), (none.State, none.Message));
            Assert.Equal(TranslationJobState.Waiting,
                factory.Services.GetRequiredService<SubtitleTranslationService>().Status(episodes[1])?.State);

            // Stopping one title takes it out of the list.
            using (var stopped = await client.DeleteAsync($"/api/v1/server/ai/tasks/{episodes[1]}?kind=translate"))
                Assert.Equal(HttpStatusCode.NoContent, stopped.StatusCode);
            using (var forgotten = await client.DeleteAsync($"/api/v1/server/ai/tasks/{episodes[0]}?kind=translate"))
                Assert.Equal(HttpStatusCode.NoContent, forgotten.StatusCode);
            list = await client.GetFromJsonAsync<AiTasksResponse>("/api/v1/server/ai/tasks", ApiTestClient.JsonOptions);
            Assert.DoesNotContain(list!.Items, item => item.MediaId == episodes[0]);
            Assert.Equal("cancelled", Assert.Single(list.Items, item => item.MediaId == episodes[1]).State);

            using var same = await client.PostAsJsonAsync("/api/v1/server/ai/tasks",
                new StartAiTaskRequest(series, AiTaskKind.Translate, "de", SourceLanguage: "de"), ApiTestClient.JsonOptions);
            Assert.Equal(HttpStatusCode.BadRequest, same.StatusCode);
        }
        finally
        {
            Directory.Delete(parent, recursive: true);
        }
    }

    [Fact]
    public async Task TasksComeBackAfterARestartAndPauseAllHoldsTheWork()
    {
        var parent = TestPaths.CreateDataDirectory();
        try
        {
            using var factory = Factory();
            using var client = factory.CreateClient();
            var owner = await ApiTestClient.SetupOwnerAsync(client);
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", owner.Token);
            ReadyModel(factory);
            var (series, episodes) = await AddSeriesAsync(factory, Path.Combine(parent, "Invented Shows"), ("en", 1), ("en", 2));

            using (var started = await client.PostAsJsonAsync("/api/v1/server/ai/tasks",
                new StartAiTaskRequest(series, AiTaskKind.Translate, "de", Quality: TranslationQuality.Accurate), ApiTestClient.JsonOptions))
                Assert.Equal(HttpStatusCode.OK, started.StatusCode);
            var saved = await File.ReadAllTextAsync(Path.Combine(factory.DataDirectory, AiTaskService.TasksFileName));
            Assert.Contains(episodes[0].ToString(), saved, StringComparison.Ordinal);
            Assert.Contains(episodes[1].ToString(), saved, StringComparison.Ordinal);

            // A server started again on the same data folder puts both back in line.
            var services = factory.Services;
            var again = new AiTaskService(services.GetRequiredService<IServiceScopeFactory>(), services.GetRequiredService<LiveConversionService>(),
                services.GetRequiredService<DownloadedSubtitleStore>(), services.GetRequiredService<Tarven.Server.Services.Speech.SpeechJobService>(),
                services.GetRequiredService<SubtitleTranslationService>(), services.GetRequiredService<AiHelperHub>(),
                services.GetRequiredService<ServerRuntimeOptions>(), TimeProvider.System,
                Microsoft.Extensions.Logging.Abstractions.NullLogger<AiTaskService>.Instance, services.GetRequiredService<AiWorkPause>());
            again.Restore();
            Assert.Equal(2, again.List().Preparing);
            await again.RunPendingAsync(CancellationToken.None);
            var translation = services.GetRequiredService<SubtitleTranslationService>();
            Assert.All(episodes, id => Assert.Equal(TranslationJobState.Waiting, translation.Status(id)?.State));

            using (var paused = await client.PostAsync("/api/v1/server/ai/tasks/pause", null))
            {
                var list = await ApiTestClient.ReadAsync<AiTasksResponse>(paused);
                Assert.True(list.Paused);
                Assert.All(list.Items.Where(item => item.State == "waiting"), item => Assert.Equal("owner", item.PausedBecause));
            }
            Assert.True(services.GetRequiredService<AiWorkPause>().Paused);
            using (var resumed = await client.PostAsync("/api/v1/server/ai/tasks/resume", null))
                Assert.False((await ApiTestClient.ReadAsync<AiTasksResponse>(resumed)).Paused);

            // Stopping a title forgets it for the next start.
            using (var stopped = await client.DeleteAsync($"/api/v1/server/ai/tasks/{episodes[0]}?kind=translate"))
                Assert.Equal(HttpStatusCode.NoContent, stopped.StatusCode);
            Assert.DoesNotContain(episodes[0].ToString(),
                await File.ReadAllTextAsync(Path.Combine(factory.DataDirectory, AiTaskService.TasksFileName)), StringComparison.Ordinal);
        }
        finally
        {
            Directory.Delete(parent, recursive: true);
        }
    }

    [Fact]
    public async Task RulesQueueOnlyTitlesThatArriveAfterThem()
    {
        var parent = TestPaths.CreateDataDirectory();
        try
        {
            using var factory = Factory();
            using var client = factory.CreateClient();
            var owner = await ApiTestClient.SetupOwnerAsync(client);
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", owner.Token);
            ReadyModel(factory);
            var root = Path.Combine(parent, "Invented Shows");
            var (_, before) = await AddSeriesAsync(factory, root, ("en", 1));

            using (var saved = await client.PutAsJsonAsync("/api/v1/server/ai/rules",
                new AiTaskRules([new AiTaskRule(AiTaskKind.Translate, "DE", "en", Movies: false, Episodes: true)]), ApiTestClient.JsonOptions))
            {
                Assert.Equal(HttpStatusCode.OK, saved.StatusCode);
                Assert.Equal("de", Assert.Single((await ApiTestClient.ReadAsync<AiTaskRules>(saved)).Rules).Language);
            }
            await Task.Delay(20);
            var (_, after) = await AddSeriesAsync(factory, Path.Combine(parent, "Later Shows"), ("en", 1));

            var tasks = factory.Services.GetRequiredService<AiTaskService>();
            await tasks.ApplyRulesAsync(CancellationToken.None);
            await tasks.RunPendingAsync(CancellationToken.None);
            var translation = factory.Services.GetRequiredService<SubtitleTranslationService>();
            Assert.Null(translation.Status(before[0]));
            Assert.Equal(TranslationJobState.Waiting, translation.Status(after[0])?.State);

            // A second look doesn't queue the same title again.
            await tasks.ApplyRulesAsync(CancellationToken.None);
            Assert.Equal(0, tasks.List().Preparing);

            using var empty = await client.PutAsJsonAsync("/api/v1/server/ai/rules",
                new AiTaskRules([new AiTaskRule(AiTaskKind.Speech, "de", null, Movies: false, Episodes: false)]), ApiTestClient.JsonOptions);
            Assert.Equal(HttpStatusCode.BadRequest, empty.StatusCode);
        }
        finally
        {
            Directory.Delete(parent, recursive: true);
        }
    }

    [Fact]
    public void TheSubtitlesToTranslateAreFullTextInAnotherLanguageEnglishFirst()
    {
        AiTaskService.Track Track(int index, string? language, bool forced = false, bool sdh = false, bool text = true) =>
            new(index, language, forced, sdh, text);
        Assert.Equal(1001, AiTaskService.ChooseSource(
            [Track(2, "fr"), Track(3, "en", forced: true), Track(4, "en", text: false), Track(1000, "en", sdh: true), Track(1001, "en")], "de", null)?.Index);
        Assert.Equal(2, AiTaskService.ChooseSource([Track(2, "fr"), Track(1001, "en")], "de", "fr")?.Index);
        Assert.Null(AiTaskService.ChooseSource([Track(2, "de")], "de", null));
        Assert.Null(AiTaskService.ChooseSource([Track(2, "en")], "de", "fr"));
    }

    private static TarvenServerFactory Factory() => new(configureServices: services =>
    {
        services.RemoveAll<ITranslationEngineHost>();
        services.AddSingleton<ITranslationEngineHost>(new IdleEngineHost());
    });

    private static void ReadyModel(TarvenServerFactory factory)
    {
        var models = Path.Combine(factory.DataDirectory, TranslationModelStore.FolderName);
        Directory.CreateDirectory(models);
        File.WriteAllBytes(Path.Combine(models, "qwen3.5-2b.gguf"), [.. "GGUF"u8, 3, 0, 0, 0]);
    }

    /// <summary>A series whose episodes each have a subtitle file in the given language (or none).</summary>
    private static async Task<(Guid Series, List<Guid> Episodes)> AddSeriesAsync(
        TarvenServerFactory factory, string root, params (string? Language, int Episode)[] episodes)
    {
        var folder = Path.Combine(root, "Invented Show", "Season 1");
        Directory.CreateDirectory(folder);
        using var scope = factory.Services.CreateScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        var now = DateTimeOffset.UtcNow;
        var library = new LibraryRoot
        {
            Id = Guid.NewGuid(),
            Name = Path.GetFileName(root),
            Path = root,
            NormalizedPath = MediaPath.Normalize(root),
            Kind = LibraryKind.TvShows,
            Availability = LibraryAvailability.Available,
            CreatedAt = now,
        };
        var seriesPath = Path.Combine(root, "Invented Show");
        var series = new MediaItem
        {
            Id = Guid.NewGuid(),
            LibraryRoot = library,
            LibraryRootId = library.Id,
            Kind = MediaKind.Series,
            SourcePath = seriesPath,
            NormalizedSourcePath = MediaPath.Normalize(seriesPath),
            DetectedTitle = "Invented Show",
            Category = string.Empty,
            Extension = string.Empty,
            Availability = MediaAvailability.Available,
            CreatedAt = now,
            UpdatedAt = now,
        };
        database.MediaItems.Add(series);
        var ids = new List<Guid>();
        foreach (var (language, number) in episodes)
        {
            var path = Path.Combine(folder, $"Invented Show S01E{number:00}.mkv");
            await File.WriteAllBytesAsync(path, [1, 2, 3, 4]);
            if (language is not null)
                await File.WriteAllTextAsync(Path.Combine(folder, $"Invented Show S01E{number:00}.{language}.srt"), "1\n00:00:01,000 --> 00:00:02,000\nLine\n");
            var episode = new MediaItem
            {
                Id = Guid.NewGuid(),
                LibraryRoot = library,
                LibraryRootId = library.Id,
                Kind = MediaKind.Episode,
                ParentId = series.Id,
                SeasonNumber = 1,
                EpisodeNumber = number,
                SourcePath = path,
                NormalizedSourcePath = MediaPath.Normalize(path),
                DetectedTitle = $"Episode {number}",
                Category = string.Empty,
                Extension = ".mkv",
                FileSize = 4,
                FileModifiedAt = new DateTimeOffset(File.GetLastWriteTimeUtc(path), TimeSpan.Zero),
                Availability = MediaAvailability.Available,
                CreatedAt = now,
                UpdatedAt = now,
            };
            database.MediaItems.Add(episode);
            ids.Add(episode.Id);
        }
        await database.SaveChangesAsync();
        return (series.Id, ids);
    }

    /// <summary>An engine that is there but is never started: the tests only queue work.</summary>
    private sealed class IdleEngineHost : ITranslationEngineHost
    {
        public bool Available => true;

        public Task<IRunningEngine> StartAsync(string modelPath, CancellationToken cancellationToken) =>
            throw new InvalidOperationException("The tests only queue work.");
    }
}
