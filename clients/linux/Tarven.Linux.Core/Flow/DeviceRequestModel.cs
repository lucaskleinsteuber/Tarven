using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Connection;

namespace Tarven.Linux.Core.Flow;

/// <summary>Where a request to be let in stands.</summary>
public enum DeviceRequestState
{
    /// <summary>Asking the server for a code.</summary>
    Starting,
    /// <summary>The code shows; the owner hasn't answered yet.</summary>
    Waiting,
    /// <summary>The owner allowed this PC and its credential is saved.</summary>
    Approved,
    /// <summary>The owner said no.</summary>
    Denied,
    /// <summary>The server can't be asked right now; it is tried again shortly.</summary>
    Retrying,
    /// <summary>This PC gave up waiting.</summary>
    Cancelled,
}

/// <summary>
/// The waiting screen after the fingerprint was compared ("device-requests-v1"): this PC asks the
/// server, shows the code large, and checks every few seconds whether the owner allowed it on
/// tarven.local or in another Tarven app. A request lasts five minutes; an expired one is replaced
/// by a new one with a new code. Once allowed, the credential is saved like after a pairing code and
/// the server is told it arrived.
/// </summary>
public sealed class DeviceRequestModel : ObservableObject
{
    private readonly TarvenApi api;
    private readonly InspectedServer server;
    private readonly string deviceName;
    private readonly Func<StoredServer, Task> paired;
    private readonly Func<TimeSpan, CancellationToken, Task> delay;
    private DeviceAuthorizationStartResponse? request;
    private DeviceRequestState state = DeviceRequestState.Starting;
    private string code = "";
    private string? message;
    private int failures;

    /// <param name="paired">Saves the credential and opens the profile picker.</param>
    /// <param name="delay">Waits between checks; tests pass one that returns at once.</param>
    public DeviceRequestModel(TarvenApi api, InspectedServer server, string deviceName, Func<StoredServer, Task> paired,
        Func<TimeSpan, CancellationToken, Task>? delay = null)
    {
        this.api = api;
        this.server = server;
        this.deviceName = deviceName;
        this.paired = paired;
        this.delay = delay ?? ((wait, cancellation) => Task.Delay(wait, cancellation));
    }

    public DeviceRequestState State
    {
        get => state;
        private set => SetProperty(ref state, value);
    }

    /// <summary>The code to compare, as "1234 5678"; empty until the server gave one.</summary>
    public string Code
    {
        get => code;
        private set => SetProperty(ref code, value);
    }

    /// <summary>A problem or the owner's answer to show, or null.</summary>
    public string? Message
    {
        get => message;
        private set => SetProperty(ref message, value);
    }

    public string ServerName => server.Info.Name;

    /// <summary>How many requests were made, the first one included (a new one follows an expired one).</summary>
    public int Requests { get; private set; }

    /// <summary>Asks, then checks until the owner answers or <paramref name="cancellation"/> ends the wait.</summary>
    public async Task RunAsync(CancellationToken cancellation)
    {
        try
        {
            while (!cancellation.IsCancellationRequested && State is not (DeviceRequestState.Approved or DeviceRequestState.Denied or DeviceRequestState.Cancelled))
            {
                if (request is null) await StartAsync(cancellation);
                else if (await CheckAsync(cancellation)) return;
                if (State is DeviceRequestState.Approved or DeviceRequestState.Denied) return;
                var wait = TimeSpan.FromSeconds(Math.Clamp(request?.PollIntervalSeconds ?? 5, 2, 30));
                if (State == DeviceRequestState.Retrying) wait = TimeSpan.FromSeconds(Math.Min(30, 5 * Math.Max(1, failures)));
                await delay(wait, cancellation);
            }
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
        }
    }

    /// <summary>Starts a new request and shows its code.</summary>
    internal async Task StartAsync(CancellationToken cancellation)
    {
        State = DeviceRequestState.Starting;
        try
        {
            request = await api.StartDeviceRequestAsync(server, deviceName, cancellation);
            Requests++;
            failures = 0;
            Code = TarvenApi.ShowCode(request.Code);
            Message = null;
            State = DeviceRequestState.Waiting;
        }
        catch (TarvenApiException failure)
        {
            failures++;
            Message = failure.Message;
            State = DeviceRequestState.Retrying;
        }
    }

    /// <summary>One check of the request; true once it ended (allowed, denied or given up).</summary>
    internal async Task<bool> CheckAsync(CancellationToken cancellation)
    {
        if (request is not { } current) return false;
        DeviceAuthorizationStatusResponse status;
        try
        {
            status = await api.DeviceRequestStatusAsync(server, current.Id, current.Secret, cancellation);
            failures = 0;
        }
        catch (TarvenApiException failure) when (failure.Status is 404 or 410)
        {
            // The server forgot the request (it restarted, or the request ran out): ask again.
            request = null;
            return false;
        }
        catch (TarvenApiException failure)
        {
            failures++;
            Message = failure.Message;
            State = DeviceRequestState.Retrying;
            return false;
        }
        switch (status.State)
        {
            case DeviceAuthorizationState.Approved when status.Authentication is { } credential:
                await paired(TarvenApi.Paired(server, credential));
                State = DeviceRequestState.Approved;
                Message = null;
                try
                {
                    await api.AcknowledgeDeviceRequestAsync(server, current.Id, current.Secret, CancellationToken.None);
                }
                catch (TarvenApiException)
                {
                    // The credential is saved; the server lets an unanswered request run out.
                }
                return true;
            case DeviceAuthorizationState.Denied:
                request = null;
                Message = $"{server.Info.Name} didn't allow this PC. Ask again, or enter a code instead.";
                State = DeviceRequestState.Denied;
                return true;
            case DeviceAuthorizationState.Expired or DeviceAuthorizationState.Cancelled:
                // Five minutes passed: a new request with a new code follows.
                request = null;
                return false;
            default:
                if (State == DeviceRequestState.Retrying)
                {
                    Message = null;
                    State = DeviceRequestState.Waiting;
                }
                return false;
        }
    }

    /// <summary>"Ask Again" after the owner said no.</summary>
    public void Restart()
    {
        request = null;
        Message = null;
        State = DeviceRequestState.Starting;
    }

    /// <summary>"Enter a Code Instead" or Back: tells the server to forget the request.</summary>
    public async Task CancelAsync()
    {
        var current = request;
        request = null;
        State = DeviceRequestState.Cancelled;
        if (current is null) return;
        try
        {
            await api.CancelDeviceRequestAsync(server, current.Id, current.Secret, CancellationToken.None);
        }
        catch (TarvenApiException)
        {
            // It runs out on the server within five minutes anyway.
        }
    }
}
