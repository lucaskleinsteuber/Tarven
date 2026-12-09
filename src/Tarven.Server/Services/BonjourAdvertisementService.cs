using System.Net.NetworkInformation;
using System.Threading.Channels;
using Tarven.Server.Data;
using Haukcode.Mdns;
using Microsoft.EntityFrameworkCore;

namespace Tarven.Server.Services;

public sealed class BonjourAdvertisementService(
    ServerRuntimeOptions runtime,
    ServerConfigurationStore configuration,
    IServiceScopeFactory scopeFactory,
    ILogger<BonjourAdvertisementService> logger,
    TimeProvider timeProvider,
    ServerMoveService moves,
    LocalWebName localName) : BackgroundService, IAsyncDisposable
{
    // Apps from before the rename to Tarven look for "_aurelia._tcp", the oldest ones for "_aurelia-home._tcp".
    private static readonly string[] ServiceTypes = ["_tarven._tcp", LegacyNames.ServiceType, "_aurelia-home._tcp"];
    private static readonly int[] RetrySeconds = [3, 6, 12, 30];
    public const string ServiceType = "_tarven._tcp";
    public const string LegacyServiceType = "_aurelia-home._tcp";

    private static readonly Action<ILogger, Guid, Exception?> DiscoveryStarted =
        LoggerMessage.Define<Guid>(
            LogLevel.Information,
            new EventId(4001, nameof(DiscoveryStarted)),
            "Bonjour discovery is available for Tarven server {ServerId}.");

    private static readonly Action<ILogger, Exception?> DiscoveryUnavailable =
        LoggerMessage.Define(
            LogLevel.Warning,
            new EventId(4002, nameof(DiscoveryUnavailable)),
            "Bonjour discovery could not start. Manual server addresses remain available.");

    private readonly List<MdnsAdvertiser> advertisers = [];
    private MdnsQueryResponder? queryResponder;
    private readonly object lifecycleGate = new();
    private readonly Channel<bool> renewals = Channel.CreateBounded<bool>(new BoundedChannelOptions(1)
    {
        FullMode = BoundedChannelFullMode.DropWrite,
        SingleReader = true,
    });
    private bool stopped;
    private bool observingNetwork;
    private Guid serverId;

    public override async Task StartAsync(CancellationToken cancellationToken)
    {
        if (!runtime.LanAccessEnabled || !configuration.Current.BonjourEnabled) return;
        await using var scope = scopeFactory.CreateAsyncScope();
        var database = scope.ServiceProvider.GetRequiredService<TarvenDbContext>();
        serverId = (await database.ServerIdentities.AsNoTracking()
            .SingleAsync(candidate => candidate.Id == 1, cancellationToken)).ServerId;
        lock (lifecycleGate)
        {
            if (stopped) return;
            // Address changes only: .NET's availability timer could end the server when it met an
            // interface address it couldn't read (an unhandled exception on its own thread, 05.12.2026).
            NetworkChange.NetworkAddressChanged += NetworkChanged;
            // A server that moved to another computer stops offering itself, and offers itself
            // again when the move is undone (docs/server/SERVER_MOVE.md).
            moves.Changed += MoveChanged;
            observingNetwork = true;
        }
        await base.StartAsync(cancellationToken);
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var monitorCancellation = CancellationTokenSource.CreateLinkedTokenSource(stoppingToken);
        var wakeMonitor = MonitorWakeAsync(monitorCancellation.Token);
        try
        {
            while (!stoppingToken.IsCancellationRequested)
            {
                try
                {
                    await PublishWithRetriesAsync(stoppingToken);
                    _ = await renewals.Reader.ReadAsync(stoppingToken);
                    // Coalesce interface changes before replacing both announcements.
                    await Task.Delay(TimeSpan.FromSeconds(1), timeProvider, stoppingToken);
                    while (renewals.Reader.TryRead(out _)) { }
                }
                catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { break; }
                catch (Exception exception) when (exception is not OperationCanceledException)
                {
                    DiscoveryUnavailable(logger, exception);
                    await Task.Delay(TimeSpan.FromSeconds(30), timeProvider, stoppingToken);
                }
            }
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { }
        finally
        {
            await monitorCancellation.CancelAsync();
            await wakeMonitor;
            DisposeAdvertisers();
        }
    }

    private async Task PublishWithRetriesAsync(CancellationToken cancellationToken)
    {
        for (var attempt = 0; attempt < 5; attempt++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (attempt > 0)
                await Task.Delay(RetryDelay(attempt - 1), timeProvider, cancellationToken);
            try
            {
                var webName = moves.IsMoved ? null : await LocalNameAsync(cancellationToken);
                lock (lifecycleGate)
                {
                    if (stopped) return;
                    DisposeAdvertisersUnderLock();
                    if (moves.IsMoved) return;
                    var profiles = new List<ServiceProfile>(ServiceTypes.Length + 1);
                    foreach (var serviceType in ServiceTypes)
                    {
                        var profile = CreateProfile(runtime, serverId, serviceType);
                        profiles.Add(profile);
                        var advertiser = new MdnsAdvertiser(profile);
                        advertisers.Add(advertiser);
                        advertiser.Start();
                    }
                    if (webName is not null)
                    {
                        // Answers "tarven.local" with this computer's addresses (docs/server/LINUX_SERVER.md).
                        var webProfile = CreateWebProfile(runtime, serverId, webName);
                        profiles.Add(webProfile);
                        var advertiser = new MdnsAdvertiser(webProfile);
                        advertisers.Add(advertiser);
                        advertiser.Start();
                    }
                    queryResponder = MdnsQueryResponder.TryStart(profiles);
                }
                DiscoveryStarted(logger, serverId, null);
                return;
            }
            catch (Exception exception) when (exception is IOException
                or InvalidOperationException or System.Net.Sockets.SocketException)
            {
                DisposeAdvertisers();
                if (attempt == 4) DiscoveryUnavailable(logger, null);
            }
        }
    }

    private async Task MonitorWakeAsync(CancellationToken cancellationToken)
    {
        var previous = timeProvider.GetUtcNow();
        try
        {
            while (!cancellationToken.IsCancellationRequested)
            {
                await Task.Delay(TimeSpan.FromSeconds(15), timeProvider, cancellationToken);
                var current = timeProvider.GetUtcNow();
                if (ShouldRenewAfterPause(previous, current)) renewals.Writer.TryWrite(true);
                previous = current;
            }
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { }
    }

    internal static TimeSpan RetryDelay(int attempt)
        => TimeSpan.FromSeconds(RetrySeconds[Math.Clamp(attempt, 0, 3)]);

    internal static bool ShouldRenewAfterPause(DateTimeOffset previous, DateTimeOffset current)
        => current - previous > TimeSpan.FromSeconds(40);

    private void NetworkChanged(object? sender, EventArgs arguments) => renewals.Writer.TryWrite(true);
    private void MoveChanged() => renewals.Writer.TryWrite(true);

    public override async Task StopAsync(CancellationToken cancellationToken)
    {
        StopObserving();
        await base.StopAsync(cancellationToken);
        DisposeAdvertisers();
    }

    public override void Dispose()
    {
        StopObserving();
        base.Dispose();
        DisposeAdvertisers();
        GC.SuppressFinalize(this);
    }

    public ValueTask DisposeAsync()
    {
        Dispose();
        return ValueTask.CompletedTask;
    }

    private void StopObserving()
    {
        lock (lifecycleGate)
        {
            stopped = true;
            if (!observingNetwork) return;
            NetworkChange.NetworkAddressChanged -= NetworkChanged;
            moves.Changed -= MoveChanged;
            observingNetwork = false;
        }
    }

    public static ServiceProfile CreateProfile(ServerRuntimeOptions runtime, Guid serverId)
        => CreateProfile(runtime, serverId, ServiceType);

    private static ServiceProfile CreateProfile(
        ServerRuntimeOptions runtime,
        Guid serverId,
        string serviceType)
    {
        var instanceSuffix = serverId.ToString("N")[..8];
        var instanceName = $"{runtime.ServerName} {instanceSuffix}";
        return new ServiceProfile(
            instanceName,
            serviceType,
            checked((ushort)runtime.LanHttpsPort),
            new Dictionary<string, string>(StringComparer.Ordinal)
            {
                ["id"] = serverId.ToString("D"),
                ["api"] = "1",
                ["tls"] = "1",
                ["port"] = runtime.LanHttpsPort.ToString(
                    System.Globalization.CultureInfo.InvariantCulture),
                ["name"] = runtime.ServerName,
            });
    }

    /// <summary>
    /// The easy name, chosen once per start: the one used before unless another Tarven server now
    /// announces it, else the first free one (<see cref="LocalWebName.Choose"/>).
    /// </summary>
    private async Task<string?> LocalNameAsync(CancellationToken cancellationToken)
    {
        if (!LocalWebName.Applies(runtime)) return null;
        if (localName.Current is { } chosen) return LocalWebName.Label(chosen);
        var label = LocalWebName.Choose(await NamesOfOtherServersAsync(cancellationToken), localName.Previous());
        if (label is not null) localName.Use(label);
        return label;
    }

    private async Task<IReadOnlyList<string>> NamesOfOtherServersAsync(CancellationToken cancellationToken)
    {
        var own = serverId.ToString("D");
        try
        {
            using var browser = new MdnsBrowser(LocalWebName.ServiceType, false);
            browser.Start();
            await Task.Delay(TimeSpan.FromSeconds(3), timeProvider, cancellationToken);
            return OtherServersNames(browser.CurrentServices(), own);
        }
        catch (Exception exception) when (exception is IOException
            or InvalidOperationException or System.Net.Sockets.SocketException)
        {
            return [];
        }
    }

    /// <summary>The Tarven names other servers announce; this server's own earlier announcement doesn't count.</summary>
    internal static IReadOnlyList<string> OtherServersNames(IEnumerable<ServiceProfile> services, string ownId) =>
        services.Where(service => !(service.Properties.TryGetValue("id", out var id) && id == ownId))
            .Select(service => service.InstanceName)
            .Where(LocalWebName.IsValid)
            .ToList();

    internal static ServiceProfile CreateWebProfile(ServerRuntimeOptions runtime, Guid serverId, string label) =>
        new(label, LocalWebName.ServiceType, checked((ushort)runtime.LanHttpsPort),
            new Dictionary<string, string>(StringComparer.Ordinal)
            {
                ["id"] = serverId.ToString("D"),
                ["path"] = "/",
            });

    private void DisposeAdvertisers()
    {
        lock (lifecycleGate) DisposeAdvertisersUnderLock();
    }

    private void DisposeAdvertisersUnderLock()
    {
        var owned = advertisers.ToArray();
        advertisers.Clear();
        queryResponder?.Dispose();
        queryResponder = null;
        foreach (var advertiser in owned) advertiser.Dispose();
    }
}
