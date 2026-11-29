using System.Net;
using System.Net.Http.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services;
using Tarven.Server.Services.AiTools;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>A Mac or Linux PC with Tarven does the server's AI subtitles ("ai-helper-v1").</summary>
public sealed class AiHelperTests
{
    private static readonly AiHelperHeartbeat Ready = new(["small"], ["qwen3.5-4b"], true, "metal");

    [Fact]
    public async Task AHelperFetchesTranslationWorkAndAnswersIt()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        var hub = factory.Services.GetRequiredService<AiHelperHub>();
        hub.Update(new(AiPlaces.Server, AiPlaces.Helper, null, false));

        var status = await HeartbeatAsync(client, owner.Token, Ready);
        Assert.True(status.Chosen);
        Assert.Equal([AiHelperHub.Translation], status.Wanted);
        Assert.Contains(status.Catalog, model => model.Name == "qwen3.5-4b" && model.Sha256.Length == 64);
        Assert.Equal("Test Mac", hub.OnlineHelper(AiHelperHub.Translation));

        var answer = hub.ChatAsync("Translate.", "1: Hello", CancellationToken.None);
        var work = await PollAsync(client, owner.Token);
        Assert.Equal("chat", work.Kind);
        Assert.Equal("1: Hello", work.User);
        using (var result = ApiTestClient.Authorized(HttpMethod.Post, $"/api/v1/ai/helper/work/{work.Id}/result", owner.Token, new AiHelperResult("1: Hallo", null, null)))
        using (var sent = await client.SendAsync(result)) Assert.Equal(HttpStatusCode.NoContent, sent.StatusCode);
        Assert.Equal("1: Hallo", await answer);

        var place = hub.Read();
        var helper = Assert.Single(place.Helpers);
        Assert.Equal("Test Mac", helper.Name);
        Assert.True(helper.Online);
        Assert.Equal("metal", helper.Acceleration);
    }

    [Fact]
    public async Task SpeechWorkHandsOverTheSoundInMemoryAndGetsTheWordsBack()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        var hub = factory.Services.GetRequiredService<AiHelperHub>();
        hub.Update(new(AiPlaces.Helper, AiPlaces.Server, null, false));
        await HeartbeatAsync(client, owner.Token, Ready);

        var samples = new short[] { 1, -2, 300, short.MinValue };
        var words = hub.RecognizeAsync(samples, "de", CancellationToken.None);
        var work = await PollAsync(client, owner.Token);
        Assert.Equal("speech", work.Kind);
        Assert.Equal(4, work.Samples);
        using (var audio = ApiTestClient.Authorized(HttpMethod.Get, $"/api/v1/ai/helper/work/{work.Id}/audio", owner.Token))
        using (var sound = await client.SendAsync(audio))
        {
            var bytes = await sound.Content.ReadAsByteArrayAsync();
            Assert.Equal(new byte[] { 1, 0, 0xFE, 0xFF, 0x2C, 0x01, 0x00, 0x80 }, bytes);
        }
        using (var result = ApiTestClient.Authorized(HttpMethod.Post, $"/api/v1/ai/helper/work/{work.Id}/result", owner.Token,
            new AiHelperResult(null, [new("Hallo", 0.5, 0.9), new(" ", 1, 1), new("Welt", 1.0, 0.2)], null)))
        using (var sent = await client.SendAsync(result)) sent.EnsureSuccessStatusCode();
        var heard = Assert.Single(await words);
        Assert.Equal("Hallo", heard.Text);
        // Once answered, the sound is gone from the server.
        using var again = ApiTestClient.Authorized(HttpMethod.Get, $"/api/v1/ai/helper/work/{work.Id}/audio", owner.Token);
        using var gone = await client.SendAsync(again);
        Assert.Equal(HttpStatusCode.NotFound, gone.StatusCode);
    }

    [Fact]
    public async Task OnlyTheChosenWillingDeviceGetsWork()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        var hub = factory.Services.GetRequiredService<AiHelperHub>();
        hub.Update(new(AiPlaces.Server, AiPlaces.Helper, Guid.NewGuid(), false));
        Assert.False((await HeartbeatAsync(client, owner.Token, Ready)).Chosen);
        Assert.Null(await hub.PollAsync(owner.SessionId, TimeSpan.Zero, CancellationToken.None));

        hub.Update(new(AiPlaces.Server, AiPlaces.Helper, owner.SessionId, false));
        // On battery the app says it isn't willing, and gets nothing.
        Assert.False((await HeartbeatAsync(client, owner.Token, Ready with { Accepting = false })).Chosen);
        Assert.True((await HeartbeatAsync(client, owner.Token, Ready)).Chosen);

        using var anonymous = await client.PostAsync("/api/v1/ai/helper/poll", null);
        Assert.Equal(HttpStatusCode.Unauthorized, anonymous.StatusCode);
        Assert.Equal(400, Assert.Throws<AccountException>(() => hub.Update(new("cloud", AiPlaces.Server, null, false))).StatusCode);
    }

    [Fact]
    public async Task WorkWaitsForTheHelperAndTheServerTakesOverOnlyWithTheFallbackAfterADay()
    {
        var clock = new Clock();
        using var factory = new TarvenServerFactory(configureServices: services =>
        {
            services.RemoveAll<TimeProvider>();
            services.AddSingleton<TimeProvider>(clock);
        });
        var hub = factory.Services.GetRequiredService<AiHelperHub>();
        hub.Update(new(AiPlaces.Server, AiPlaces.Helper, null, ServerFallback: false));
        string? shown = null;
        using var cancel = new CancellationTokenSource();
        var waiting = hub.WaitForHelperAsync(AiHelperHub.Translation, () => true, message => shown = message, cancel.Token);
        await Task.Delay(100);
        Assert.False(waiting.IsCompleted);
        Assert.Equal("Waiting for a Mac or Linux PC with Tarven.", shown);
        clock.Advance(TimeSpan.FromDays(2));
        await Task.Delay(100);
        Assert.False(waiting.IsCompleted);
        await cancel.CancelAsync();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => waiting);

        hub.Update(new(AiPlaces.Server, AiPlaces.Helper, null, ServerFallback: true));
        var fallback = hub.WaitForHelperAsync(AiHelperHub.Translation, () => true, _ => { }, CancellationToken.None);
        await Task.Delay(100);
        clock.Advance(TimeSpan.FromHours(25));
        Assert.False(await fallback.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task ADeviceTheOwnerDidNotSignInCannotHelp()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        await ApiTestClient.SetupOwnerAsync(client);
        var hub = factory.Services.GetRequiredService<AiHelperHub>();
        var problem = await Assert.ThrowsAsync<AccountException>(() => hub.HeartbeatAsync(Guid.NewGuid(), "macos", Ready, CancellationToken.None));
        Assert.Equal(403, problem.StatusCode);
    }

    [Fact]
    public async Task TheOwnersDeviceCredentialAloneMayHelpButAnAdministratorsDeviceMayNot()
    {
        // The Mac helper signs in with the device credential only, before any profile is unlocked.
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        factory.Services.GetRequiredService<AiHelperHub>().Update(new(AiPlaces.Helper, AiPlaces.Server, null, false));

        var ownerDevice = await DeviceLoginAsync(client, "lucas", "correct horse battery staple", "Owner MacBook");
        Assert.True((await HeartbeatAsync(client, ownerDevice.Token, Ready)).Chosen);

        // A device session that belongs to an administrator, not the owner (as a device let in for them).
        UserSummary admin;
        using (var create = ApiTestClient.Authorized(HttpMethod.Post, "/api/v1/users", owner.Token,
            new CreateUserRequest("helper-admin", "secure helper admin password", UserRole.Admin, ApiTestClient.TestPin)))
        using (var created = await ApiTestClient.SendAsync(client, create)) admin = await ApiTestClient.ReadAsync<UserSummary>(created);
        var adminDevice = await DeviceLoginAsync(client, "lucas", "correct horse battery staple", "Admin MacBook");
        using (var scope = factory.Services.CreateScope())
        {
            var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
            var session = await database.DeviceSessions.SingleAsync(candidate => candidate.Id == adminDevice.SessionId);
            session.UserId = admin.Id;
            await database.SaveChangesAsync();
        }
        using var request = ApiTestClient.Authorized(HttpMethod.Post, "/api/v1/ai/helper/heartbeat", adminDevice.Token, Ready);
        using var response = await client.SendAsync(request);
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
        Assert.Contains("ai_helper_not_allowed", await response.Content.ReadAsStringAsync(), StringComparison.Ordinal);
    }

    private static async Task<AuthenticationResponse> DeviceLoginAsync(HttpClient client, string username, string password, string deviceName)
    {
        using var response = await client.PostAsJsonAsync("/api/v1/auth/login", new LoginRequest(username, password, deviceName), ApiTestClient.JsonOptions);
        response.EnsureSuccessStatusCode();
        return await ApiTestClient.ReadAsync<AuthenticationResponse>(response);
    }

    private static async Task<AiHelperStatus> HeartbeatAsync(HttpClient client, string token, AiHelperHeartbeat beat)
    {
        using var request = ApiTestClient.Authorized(HttpMethod.Post, "/api/v1/ai/helper/heartbeat", token, beat);
        using var response = await client.SendAsync(request);
        response.EnsureSuccessStatusCode();
        return await ApiTestClient.ReadAsync<AiHelperStatus>(response);
    }

    private static async Task<AiHelperWork> PollAsync(HttpClient client, string token)
    {
        using var request = ApiTestClient.Authorized(HttpMethod.Post, "/api/v1/ai/helper/poll?waitSeconds=5", token);
        using var response = await client.SendAsync(request);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        return await ApiTestClient.ReadAsync<AiHelperWork>(response);
    }

    private sealed class Clock : TimeProvider
    {
        private long ticks = DateTimeOffset.UtcNow.UtcTicks;
        public override DateTimeOffset GetUtcNow() => new(Interlocked.Read(ref ticks), TimeSpan.Zero);
        public void Advance(TimeSpan interval) => Interlocked.Add(ref ticks, interval.Ticks);
    }
}
