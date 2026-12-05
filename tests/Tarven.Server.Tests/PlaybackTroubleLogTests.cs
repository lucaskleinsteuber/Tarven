using System.Net;
using Tarven.Server.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace Tarven.Server.Tests;

/// Playback that keeps failing on one device leaves one warning in the log and among the recent
/// problems, instead of nothing (01.12.2026: playback stopped and the log showed no reason).
public sealed class PlaybackTroubleLogTests
{
    [Theory]
    [InlineData("/api/v1/media/0000000A-0000-0000-0000-000000000000/playback-plan", true)]
    [InlineData("/api/v1/streams", true)]
    [InlineData("/api/v1/streams/ticket-value", true)]
    [InlineData("/api/v1/streams/ticket-value/hls/1080p/12.m4s", true)]
    [InlineData("/api/v1/streams/ticket-value/live", true)]
    [InlineData("/api/v1/streams/ticket-value/subtitles/2", false)]
    [InlineData("/api/v1/streams/ticket-value/speech-audio", false)]
    [InlineData("/api/v1/media/0000000A-0000-0000-0000-000000000000/segments", false)]
    [InlineData("/api/v1/home", false)]
    public void OnlyThePathsAPlayerNeedsCount(string path, bool counted) =>
        Assert.Equal(counted, PlaybackTroubleLog.IsPlaybackPath(new PathString(path)));

    [Fact]
    public void ThreeFailuresInARowWarnOnceAndASuccessStartsOver()
    {
        var clock = new ManualClock();
        var log = Create(clock);
        Assert.Null(log.Count("living-room", succeeded: false));
        Assert.Null(log.Count("living-room", succeeded: false));
        Assert.Null(log.Count("kitchen", succeeded: false));
        Assert.Equal(3, log.Count("living-room", succeeded: false));
        for (var request = 0; request < 20; request++) Assert.Null(log.Count("living-room", succeeded: false));
        clock.Advance(PlaybackTroubleLog.Quiet);
        Assert.Null(log.Count("living-room", succeeded: false));

        Assert.Null(log.Count("kitchen", succeeded: true));
        Assert.Null(log.Count("kitchen", succeeded: false));
        Assert.Null(log.Count("kitchen", succeeded: false));
        Assert.Equal(3, log.Count("kitchen", succeeded: false));
    }

    [Fact]
    public void FailuresFarApartAreNotAStreak()
    {
        var clock = new ManualClock();
        var log = Create(clock);
        Assert.Null(log.Count("tv", succeeded: false));
        clock.Advance(PlaybackTroubleLog.Window + TimeSpan.FromSeconds(1));
        Assert.Null(log.Count("tv", succeeded: false));
        clock.Advance(PlaybackTroubleLog.Window + TimeSpan.FromSeconds(1));
        Assert.Null(log.Count("tv", succeeded: false));
    }

    [Fact]
    public async Task AnEndedProfileThatKeepsAskingForPlaybackIsListedAmongRecentProblems()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        await ApiTestClient.SetupOwnerAsync(client);
        for (var attempt = 0; attempt < PlaybackTroubleLog.FailuresInARow; attempt++)
        {
            using var request = ApiTestClient.Authorized(HttpMethod.Get, $"/api/v1/media/{Guid.NewGuid()}/playback-plan",
                "synthetic-ended-profile-token-0000000000000001");
            using var response = await client.SendAsync(request);
            Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        }
        var diagnostics = factory.Services.GetRequiredService<ServerDiagnosticsStore>();
        await diagnostics.FlushAsync(CancellationToken.None);
        Assert.Single(diagnostics.Read(), entry => entry.Code == "playback_failing" && entry.Status == 401);
    }

    private static PlaybackTroubleLog Create(TimeProvider clock) => new(
        Microsoft.Extensions.Logging.Abstractions.NullLogger<PlaybackTroubleLog>.Instance, null!, clock);

    private sealed class ManualClock : TimeProvider
    {
        private DateTimeOffset now = DateTimeOffset.UtcNow;
        public override DateTimeOffset GetUtcNow() => now;
        public void Advance(TimeSpan duration) => now += duration;
    }
}
