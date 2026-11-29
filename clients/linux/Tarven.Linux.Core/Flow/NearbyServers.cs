using Tarven.Linux.Core.Connection;

namespace Tarven.Linux.Core.Flow;

/// <summary>What the first page offers: a server that already runs at home, or none yet.</summary>
public enum FirstPageState
{
    /// <summary>A Tarven server announced itself: connecting to it comes first.</summary>
    ServerFound,
    /// <summary>None so far: connecting by address and setting up this PC are offered alike.</summary>
    NoServer,
}

/// <summary>
/// The servers announced at home while the first page shows. Looking starts at once, so a server
/// that already runs is offered before anyone chooses; a card appears as soon as one shows up.
/// </summary>
public sealed class NearbyServers : ObservableObject, IDisposable
{
    private readonly IServerDiscovery discovery;
    private readonly Action<Action> post;
    private IReadOnlyList<DiscoveredServer> servers = [];

    public NearbyServers(IServerDiscovery discovery, Action<Action> post)
    {
        this.discovery = discovery;
        this.post = post;
        discovery.Changed += OnChanged;
        discovery.Start();
    }

    public IReadOnlyList<DiscoveredServer> Servers
    {
        get => servers;
        private set
        {
            if (!SetProperty(ref servers, value)) return;
            OnPropertyChanged(nameof(State));
            OnPropertyChanged(nameof(First));
        }
    }

    /// <summary>The server the first page offers to connect to.</summary>
    public DiscoveredServer? First => Servers.Count > 0 ? Servers[0] : null;

    public FirstPageState State => Servers.Count > 0 ? FirstPageState.ServerFound : FirstPageState.NoServer;

    /// <summary>"Tarven found Living Room in your network".</summary>
    public static string FoundTitle(DiscoveredServer server) => $"Tarven found {server.Name} in your network";

    private void OnChanged(IReadOnlyList<DiscoveredServer> found) => post(() => Servers = found);

    public void Dispose()
    {
        discovery.Changed -= OnChanged;
        discovery.Halt();
    }
}
