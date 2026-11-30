using Microsoft.Extensions.Logging.Abstractions;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>
/// Network changes on a Linux package server from an app (30.11.2026): the new port is tried,
/// opened in the firewall through the root helper's file and kept on confirmation, or the previous
/// settings return when nobody confirms in time. No real restart, firewall or network.
/// </summary>
public sealed class LinuxNetworkTrialTests
{
    [Fact]
    public async Task ANewPortIsTriedOpenedAndKeptWhenConfirmed()
    {
        var directory = TestPaths.CreateDataDirectory();
        PrivateFilePermissions.CreatePrivateDirectory(directory);
        try
        {
            var (trial, store, clock, restarts) = Create(directory);
            var previous = store.Current;
            var session = Guid.NewGuid();
            var pending = await trial.TrialAsync(session,
                new NetworkTrialRequest(previous with { LanAccessEnabled = true, LanHttpsPort = 43222 }, false), CancellationToken.None);
            Assert.Equal(("awaitingConfirmation", 43222), (pending.State, pending.HttpsPort));
            Assert.Equal(43222, store.Current.LanHttpsPort);
            Assert.Equal(1, restarts());
            Assert.Equal("open 43222\n", File.ReadAllText(Path.Combine(directory, LinuxNetworkTrial.FirewallFileName)));

            // Another device can't confirm it, and a second trial waits for this one.
            await Assert.ThrowsAsync<AccountException>(() => trial.ConfirmAsync(pending.Id, Guid.NewGuid(), CancellationToken.None));
            await Assert.ThrowsAsync<AccountException>(() => trial.TrialAsync(session,
                new NetworkTrialRequest(store.Current with { LanHttpsPort = 43223 }, false), CancellationToken.None));

            await trial.ConfirmAsync(pending.Id, session, CancellationToken.None);
            clock.Advance(LinuxNetworkTrial.ConfirmWithin * 2);
            Assert.False(await trial.RollBackIfExpiredAsync(CancellationToken.None));
            Assert.Equal(43222, store.Current.LanHttpsPort);
            Assert.Equal(1, restarts());
            if (previous.LanAccessEnabled)
                Assert.EndsWith($"close {previous.LanHttpsPort}\n", File.ReadAllText(Path.Combine(directory, LinuxNetworkTrial.FirewallFileName)));
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public async Task WithoutConfirmationThePreviousSettingsReturn()
    {
        var directory = TestPaths.CreateDataDirectory();
        PrivateFilePermissions.CreatePrivateDirectory(directory);
        try
        {
            var (trial, store, clock, restarts) = Create(directory);
            var previous = store.Current with { LanAccessEnabled = true };
            store.Update(previous, allowNetworkChange: true);
            previous = store.Current;
            File.Delete(Path.Combine(directory, LinuxNetworkTrial.FirewallFileName));

            await trial.TrialAsync(Guid.NewGuid(), new NetworkTrialRequest(previous with { LanHttpsPort = 43300 }, false), CancellationToken.None);
            Assert.False(await trial.RollBackIfExpiredAsync(CancellationToken.None));
            clock.Advance(LinuxNetworkTrial.ConfirmWithin + TimeSpan.FromSeconds(1));
            Assert.True(await trial.RollBackIfExpiredAsync(CancellationToken.None));

            Assert.Equal(previous.LanHttpsPort, store.Current.LanHttpsPort);
            Assert.Equal(2, restarts());
            Assert.Equal($"open 43300\nclose 43300\nopen {previous.LanHttpsPort}\n",
                File.ReadAllText(Path.Combine(directory, LinuxNetworkTrial.FirewallFileName)));

            // Tarven's own ports are refused.
            var refused = await Assert.ThrowsAsync<AccountException>(() => trial.TrialAsync(Guid.NewGuid(),
                new NetworkTrialRequest(store.Current with { LanHttpsPort = 43110 }, false), CancellationToken.None));
            Assert.Equal("port_in_use", refused.Code);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    private static (LinuxNetworkTrial Trial, ServerConfigurationStore Store, ManualClock Clock, Func<int> Restarts) Create(string directory)
    {
        var runtime = ServerRuntimeOptions.Resolve(new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build(), ["run", "--data-dir", directory]);
        var store = new ServerConfigurationStore(runtime);
        var clock = new ManualClock();
        var restarts = 0;
        var trial = new LinuxNetworkTrial(runtime, store, new LinuxServiceRestart(null!, store), clock, NullLogger<LinuxNetworkTrial>.Instance)
        {
            IsAvailable = () => true,
            RestartOverride = () => restarts++,
        };
        return (trial, store, clock, () => restarts);
    }

    private sealed class ManualClock : TimeProvider
    {
        private long ticks = DateTimeOffset.UtcNow.UtcTicks;
        public override DateTimeOffset GetUtcNow() => new(Interlocked.Read(ref ticks), TimeSpan.Zero);
        public void Advance(TimeSpan interval) => Interlocked.Add(ref ticks, interval.Ticks);
    }
}
