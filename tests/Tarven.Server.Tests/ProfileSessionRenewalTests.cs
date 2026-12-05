using Tarven.Contracts;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

/// A profile stays open while it is used and ends 12 hours after its last request
/// ("profile-sessions-renew-v1"). Before, it ended 12 hours after it was opened, even mid-evening.
public sealed class ProfileSessionRenewalTests
{
    [Fact]
    public void ASessionInUseOutlivesTwelveHoursAndAnUnusedOneEnds()
    {
        var clock = new ManualClock();
        using var sessions = new ProfileSessionStore(clock, new TokenService(), new ActiveStreamRegistry());
        var tokens = new TokenService();
        var used = sessions.Issue(Guid.NewGuid(), Guid.NewGuid());
        var idle = sessions.Issue(Guid.NewGuid(), Guid.NewGuid());
        var usedHash = tokens.Hash(used.Token);
        var idleHash = tokens.Hash(idle.Token);

        for (var hour = 0; hour < 13; hour++)
        {
            clock.Advance(TimeSpan.FromHours(1));
            Assert.NotNull(sessions.Find(usedHash));
        }

        Assert.Null(sessions.Find(idleHash));
        var renewed = sessions.Find(usedHash)!;
        Assert.Equal(clock.GetUtcNow().Add(ProfileSessionStore.IdleLifetime), renewed.ExpiresAt);
        Assert.True(sessions.IsActive(renewed.Id, renewed.DeviceId, renewed.UserId));

        clock.Advance(ProfileSessionStore.IdleLifetime);
        Assert.Null(sessions.Find(usedHash));
        Assert.False(sessions.IsActive(renewed.Id, renewed.DeviceId, renewed.UserId));
    }

    [Fact]
    public void RequestsWithinAMinuteKeepTheSameDeadline()
    {
        var clock = new ManualClock();
        using var sessions = new ProfileSessionStore(clock, new TokenService(), new ActiveStreamRegistry());
        var issued = sessions.Issue(Guid.NewGuid(), Guid.NewGuid());
        var hash = new TokenService().Hash(issued.Token);
        clock.Advance(TimeSpan.FromSeconds(30));
        Assert.Equal(issued.Session.ExpiresAt, sessions.Find(hash)!.ExpiresAt);
        clock.Advance(TimeSpan.FromSeconds(31));
        Assert.True(sessions.Find(hash)!.ExpiresAt > issued.Session.ExpiresAt);
    }

    [Fact]
    public void ARefusedRequestCanSayWhyItsProfileEnded()
    {
        var clock = new ManualClock();
        var tokens = new TokenService();
        using var sessions = new ProfileSessionStore(clock, tokens, new ActiveStreamRegistry());
        var idle = sessions.Issue(Guid.NewGuid(), Guid.NewGuid());
        var closed = sessions.Issue(Guid.NewGuid(), Guid.NewGuid());
        sessions.End(closed.Session.Id);
        clock.Advance(ProfileSessionStore.IdleLifetime);
        Assert.Null(sessions.Find(tokens.Hash(idle.Token)));
        Assert.Equal("12 hours passed without use", sessions.EndedReason(tokens.Hash(idle.Token)));
        Assert.Equal("the device closed the profile", sessions.EndedReason(tokens.Hash(closed.Token)));
        Assert.Null(sessions.EndedReason(tokens.Hash(tokens.CreateDeviceToken())));
        clock.Advance(TimeSpan.FromDays(1));
        Assert.Null(sessions.EndedReason(tokens.Hash(idle.Token)));
    }

    [Fact]
    public void TheSameRefusalIsLoggedOncePerFiveMinutesWithACount()
    {
        var clock = new ManualClock();
        var log = new RequestRefusalLog(Microsoft.Extensions.Logging.Abstractions.NullLogger<RequestRefusalLog>.Instance, clock);
        Assert.Equal(0, log.Admit("mac|401|ended"));
        for (var request = 0; request < 40; request++) Assert.Equal(-1, log.Admit("mac|401|ended"));
        Assert.Equal(0, log.Admit("tv|401|ended"));
        clock.Advance(RequestRefusalLog.Quiet);
        Assert.Equal(40, log.Admit("mac|401|ended"));
        Assert.Equal(-1, log.Admit("mac|401|ended"));
    }

    [Fact]
    public void ServersTellAppsThatProfilesRenew() =>
        Assert.Contains(ServerFeatures.ProfileSessionsRenew, ServerFeatures.All);

    private sealed class ManualClock : TimeProvider
    {
        private DateTimeOffset now = DateTimeOffset.UtcNow;
        public override DateTimeOffset GetUtcNow() => now;
        public void Advance(TimeSpan duration) => now += duration;
    }
}
