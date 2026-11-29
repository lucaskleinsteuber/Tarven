using System.Collections.ObjectModel;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Connection;

namespace Tarven.Linux.Core.Flow;

/// <summary>
/// The connection screen, as on the Mac: servers nearby or a typed address; then the server's
/// key fingerprint to compare with the one shown on the server, and the eight-digit pairing code.
/// </summary>
public sealed class ConnectionModel : ObservableObject, IDisposable
{
    private readonly AppSession session;
    private readonly IServerDiscovery discovery;
    private readonly Action<Action> post;
    private InspectedServer? inspected;
    private string address = "";
    private string code = "";
    private bool fingerprintsMatch;
    private bool isBusy;
    private string? error;
    private bool showsAdvanced;
    private bool entersCode;
    private DeviceRequestModel? request;
    private CancellationTokenSource? waiting;
    private readonly Func<TimeSpan, CancellationToken, Task>? delay;

    /// <param name="delay">Waits between checks of a device request; tests pass one that returns at once.</param>
    public ConnectionModel(AppSession session, IServerDiscovery discovery, Action<Action> post, Func<TimeSpan, CancellationToken, Task>? delay = null)
    {
        this.session = session;
        this.discovery = discovery;
        this.post = post;
        this.delay = delay;
        error = session.Message;
        discovery.Changed += OnDiscovered;
        discovery.Start();
    }

    public ObservableCollection<DiscoveredServer> Nearby { get; } = [];

    /// <summary>The server being verified; null while choosing a server.</summary>
    public InspectedServer? Inspected
    {
        get => inspected;
        private set
        {
            if (!SetProperty(ref inspected, value)) return;
            OnPropertyChanged(nameof(IsVerifying));
            OnPropertyChanged(nameof(DisplayFingerprint));
            OnPropertyChanged(nameof(CanPair));
            OnPropertyChanged(nameof(SupportsDeviceRequests));
            OnPropertyChanged(nameof(ShowsCodeEntry));
        }
    }

    public bool IsVerifying => Inspected is not null;

    /// <summary>The server lets this PC ask and the owner allow it elsewhere ("device-requests-v1"); older servers need a code.</summary>
    public bool SupportsDeviceRequests => Inspected?.Info.Capabilities?.Contains(Tarven.Contracts.ServerFeatures.DeviceRequests) == true;

    /// <summary>The pairing code field shows: on older servers, or after "Enter a Code Instead".</summary>
    public bool ShowsCodeEntry => Inspected is not null && (!SupportsDeviceRequests || entersCode);

    /// <summary>The waiting screen's request while this PC waits to be allowed; null otherwise.</summary>
    public DeviceRequestModel? Request
    {
        get => request;
        private set
        {
            if (SetProperty(ref request, value)) OnPropertyChanged(nameof(IsWaiting));
        }
    }

    public bool IsWaiting => Request is not null;

    /// <summary>"Continue" once the fingerprints match: asks the server and shows the code to allow.</summary>
    public void AskToJoin()
    {
        if (Inspected is not { } server || !FingerprintsMatch || !SupportsDeviceRequests) return;
        StopWaiting();
        Error = null;
        var asking = new DeviceRequestModel(session.Api, server, session.DeviceName,
            paired => session.CompletePairingAsync(paired, server.Info.Capabilities), delay);
        var stop = new CancellationTokenSource();
        waiting = stop;
        Request = asking;
        Running = asking.RunAsync(stop.Token);
    }

    /// <summary>The waiting loop, for tests.</summary>
    internal Task Running { get; private set; } = Task.CompletedTask;

    /// <summary>"Ask Again" after the owner said no.</summary>
    public void AskAgain()
    {
        if (Request is not { } asking || waiting is null) return;
        asking.Restart();
        Running = asking.RunAsync(waiting.Token);
    }

    /// <summary>"Enter a Code Instead": today's pairing code, typed here.</summary>
    public void EnterCodeInstead()
    {
        StopWaiting();
        entersCode = true;
        OnPropertyChanged(nameof(ShowsCodeEntry));
    }

    private void StopWaiting()
    {
        waiting?.Cancel();
        waiting = null;
        if (Request is { State: not (DeviceRequestState.Approved or DeviceRequestState.Cancelled) } open) _ = open.CancelAsync();
        Request = null;
    }

    /// <summary>
    /// Always computed from the key this computer saw in the TLS handshake, never the text the
    /// server sends: a server in the middle could otherwise show the real server's fingerprint.
    /// </summary>
    public string DisplayFingerprint => Inspected is { } server ? ServerIdentity.Display(server.Fingerprint) : "";

    public string Address
    {
        get => address;
        set => SetProperty(ref address, value);
    }

    public string Code
    {
        get => code;
        set
        {
            var digits = new string((value ?? "").Where(char.IsAsciiDigit).Take(8).ToArray());
            if (SetProperty(ref code, digits)) OnPropertyChanged(nameof(CanPair));
        }
    }

    public bool FingerprintsMatch
    {
        get => fingerprintsMatch;
        set
        {
            if (SetProperty(ref fingerprintsMatch, value)) OnPropertyChanged(nameof(CanPair));
        }
    }

    public bool ShowsAdvanced
    {
        get => showsAdvanced;
        set => SetProperty(ref showsAdvanced, value);
    }

    public bool IsBusy
    {
        get => isBusy;
        private set
        {
            if (SetProperty(ref isBusy, value)) OnPropertyChanged(nameof(CanPair));
        }
    }

    public string? Error
    {
        get => error;
        private set => SetProperty(ref error, value);
    }

    public bool CanPair => Inspected is not null && FingerprintsMatch && Code.Length == 8 && !IsBusy;

    public Task ChooseAsync(DiscoveredServer server) => InspectAsync(server.Address);

    /// <summary>"Connect" for a typed address.</summary>
    public Task ConnectAsync()
    {
        if (!ServerAddress.TryNormalize(Address, out var normalized))
        {
            Error = "Enter a server address such as 192.168.1.20.";
            return Task.CompletedTask;
        }
        return InspectAsync(normalized);
    }

    public async Task PairAsync()
    {
        if (!CanPair || Inspected is not { } server) return;
        IsBusy = true;
        Error = null;
        try
        {
            var paired = await session.Api.PairAsync(server, Code, session.DeviceName, CancellationToken.None);
            await session.CompletePairingAsync(paired, server.Info.Capabilities);
        }
        catch (TarvenApiException failure)
        {
            Error = failure.Code switch
            {
                "invalid_pairing_code" or "pairing_code_invalid" or "invalid_code" => "This pairing code is not valid or has expired. Create a new one on the server.",
                _ => failure.Message,
            };
        }
        finally
        {
            IsBusy = false;
        }
    }

    /// <summary>Back from verifying to the list of servers.</summary>
    public void Back()
    {
        if (IsWaiting)
        {
            StopWaiting();
            return;
        }
        entersCode = false;
        Inspected = null;
        Code = "";
        FingerprintsMatch = false;
        Error = null;
    }

    public void Dispose()
    {
        StopWaiting();
        discovery.Changed -= OnDiscovered;
        discovery.Halt();
    }

    private async Task InspectAsync(Uri target)
    {
        IsBusy = true;
        Error = null;
        try
        {
            entersCode = false;
            Inspected = await session.Api.InspectAsync(target, CancellationToken.None);
            FingerprintsMatch = false;
            Code = "";
        }
        catch (TarvenApiException failure)
        {
            Error = failure.Message;
        }
        finally
        {
            IsBusy = false;
        }
    }

    private void OnDiscovered(IReadOnlyList<DiscoveredServer> servers) => post(() =>
    {
        Nearby.Clear();
        foreach (var server in servers) Nearby.Add(server);
    });
}
