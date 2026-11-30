using System.Text.Json;

namespace Tarven.Server.Services;

/// <summary>
/// Network changes on a Linux package server from an app (owner, 30.11.2026: "at least the port"):
/// name, home network access, port and tarven.local are tried like on a Mac host. The server saves
/// them, leaves "open"/"close" lines for tarven-network-request.service (the only part with rights,
/// for ufw) and restarts. The app connects at the new address and confirms; without that, the
/// previous settings return after <see cref="ConfirmWithin"/>. The journal is the same file the Mac
/// host uses, so Settings › Network shows the trial the same way.
/// </summary>
public sealed partial class LinuxNetworkTrial(
    ServerRuntimeOptions runtime,
    ServerConfigurationStore configuration,
    LinuxServiceRestart restart,
    TimeProvider clock,
    ILogger<LinuxNetworkTrial> logger) : BackgroundService
{
    public const string FirewallFileName = "network-firewall";
    public static readonly TimeSpan ConfirmWithin = TimeSpan.FromMinutes(2);
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly SemaphoreSlim gate = new(1, 1);

    /// <summary>Tests stand in for the Linux package and for the restart.</summary>
    internal Func<bool> IsAvailable { get; set; } = () => LinuxPackage.IsInstalled;
    internal Action? RestartOverride { get; set; }

    public bool Available => IsAvailable();

    private string JournalPath => Path.Combine(runtime.DataDirectory, NativeHostOperations.JournalFileName);
    private string FirewallPath => Path.Combine(runtime.DataDirectory, FirewallFileName);

    public async Task<HostOperationStatus> TrialAsync(Guid sessionId, NetworkTrialRequest request, CancellationToken token)
    {
        ArgumentNullException.ThrowIfNull(request);
        await gate.WaitAsync(token);
        try
        {
            if (!Available) throw new AccountException("native_host_required", "This server can't change its network settings from an app.", 409);
            if (Read()?.State is "awaitingConfirmation" or "restarting")
                throw new AccountException("host_operation_active", "Wait for the active network trial to finish or roll back first.", 409);
            var previous = configuration.Current;
            var next = request.Settings;
            if (previous.LanAccessEnabled && !next.LanAccessEnabled && !request.ConfirmRemoteAccessDisabled)
                throw new AccountException("disconnect_confirmation_required", "Explicitly confirm that remote devices will lose access.", 400);
            if (next.LanHttpsPort is 43110 or 43112 || (runtime.AddressPagePort is { } page && next.LanHttpsPort == page))
                throw new AccountException("port_in_use", "Tarven uses this port itself. Choose another one.", 400);
            var journal = new HostOperationJournal(1, Guid.NewGuid(), "network", "awaitingConfirmation", sessionId,
                clock.GetUtcNow() + ConfirmWithin, previous with { Version = 2, Revision = checked(previous.Revision + 2) });
            Write(journal);
            try
            {
                configuration.Update(next, allowNetworkChange: true);
                if (next.LanAccessEnabled && (!previous.LanAccessEnabled || next.LanHttpsPort != previous.LanHttpsPort))
                    RequestFirewall(("open", next.LanHttpsPort));
            }
            catch
            {
                Write(journal with { State = "failed", ConfirmBefore = null });
                throw;
            }
            Restart();
            return new(journal.Id, journal.Kind, journal.State, journal.ConfirmBefore, next.LanHttpsPort);
        }
        finally { gate.Release(); }
    }

    public async Task ConfirmAsync(Guid id, Guid sessionId, CancellationToken token)
    {
        await gate.WaitAsync(token);
        try
        {
            var journal = Read();
            if (journal is null || journal.Id != id || journal.SessionId != sessionId || journal.State != "awaitingConfirmation"
                || journal.ConfirmBefore <= clock.GetUtcNow())
                throw new AccountException("network_confirmation_expired", "The network change has expired or belongs to another device.", 409);
            Write(journal with { State = "confirmed", ConfirmBefore = null });
            // The old port closes once the new one is known to work.
            var current = configuration.Current;
            if (journal.PreviousSettings is { LanAccessEnabled: true } previous
                && (!current.LanAccessEnabled || current.LanHttpsPort != previous.LanHttpsPort))
                RequestFirewall(("close", previous.LanHttpsPort));
        }
        finally { gate.Release(); }
    }

    /// <summary>Puts the previous settings back when a trial was not confirmed in time (tests call it).</summary>
    public async Task<bool> RollBackIfExpiredAsync(CancellationToken token)
    {
        await gate.WaitAsync(token);
        try
        {
            var journal = Read();
            if (journal is not { State: "awaitingConfirmation", PreviousSettings: { } previous } || journal.ConfirmBefore > clock.GetUtcNow())
                return false;
            var tried = configuration.Current;
            configuration.Update(previous with { Revision = tried.Revision }, allowNetworkChange: true);
            if (tried.LanAccessEnabled && (!previous.LanAccessEnabled || tried.LanHttpsPort != previous.LanHttpsPort))
                RequestFirewall(("close", tried.LanHttpsPort));
            if (previous.LanAccessEnabled) RequestFirewall(("open", previous.LanHttpsPort));
            Write(journal with { State = "rolledBack", ConfirmBefore = null });
            RolledBack(logger);
            Restart();
            return true;
        }
        finally { gate.Release(); }
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!Available) return;
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                if (await RollBackIfExpiredAsync(stoppingToken)) return;
                await Task.Delay(TimeSpan.FromSeconds(5), clock, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                return;
            }
            catch (Exception exception) when (exception is IOException or InvalidDataException or AccountException)
            {
                WatchFailed(logger, exception);
                await Task.Delay(TimeSpan.FromSeconds(30), clock, stoppingToken);
            }
        }
    }

    private void Restart()
    {
        if (RestartOverride is { } stand) stand();
        else restart.Request();
    }

    private HostOperationJournal? Read()
    {
        if (!File.Exists(JournalPath)) return null;
        var info = new FileInfo(JournalPath);
        if (info.LinkTarget is not null || info.Length > ServerRequestGuard.MaximumJsonBytes) return null;
        try { return JsonSerializer.Deserialize<HostOperationJournal>(File.ReadAllText(JournalPath), Json); }
        catch (JsonException) { return null; }
    }

    private void Write(HostOperationJournal journal)
    {
        PrivateFilePermissions.CreatePrivateDirectory(runtime.DataDirectory);
        var temporary = JournalPath + "." + Guid.NewGuid().ToString("N");
        try
        {
            using (var file = PrivateFilePermissions.OpenNewPrivateFile(temporary)) JsonSerializer.Serialize(file, journal, Json);
            File.Move(temporary, JournalPath, true);
        }
        finally { if (File.Exists(temporary)) File.Delete(temporary); }
    }

    /// <summary>Adds lines for the root-run firewall helper; it reads and removes the file.</summary>
    private void RequestFirewall(params (string Action, int Port)[] changes)
    {
        var existing = File.Exists(FirewallPath) && new FileInfo(FirewallPath).LinkTarget is null
            ? File.ReadAllText(FirewallPath) : string.Empty;
        var text = existing + string.Concat(changes.Select(change =>
            FormattableString.Invariant($"{change.Action} {change.Port}\n")));
        var temporary = FirewallPath + "." + Guid.NewGuid().ToString("N");
        try
        {
            using (var file = PrivateFilePermissions.OpenNewPrivateFile(temporary))
            using (var writer = new StreamWriter(file)) writer.Write(text);
            File.Move(temporary, FirewallPath, true);
        }
        finally { if (File.Exists(temporary)) File.Delete(temporary); }
    }

    [LoggerMessage(EventId = 4481, Level = LogLevel.Warning, Message = "A network change was not confirmed in time; the previous settings return.")]
    private static partial void RolledBack(ILogger logger);

    [LoggerMessage(EventId = 4482, Level = LogLevel.Warning, Message = "Watching the network trial failed.")]
    private static partial void WatchFailed(ILogger logger, Exception exception);
}
