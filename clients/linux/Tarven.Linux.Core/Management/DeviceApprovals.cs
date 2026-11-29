using Tarven.Contracts;
using Tarven.Linux.Core.Api;

namespace Tarven.Linux.Core.Management;

/// <summary>The owner's requests about devices waiting to be let in; the management client sends them, tests a fake.</summary>
public interface IDeviceApprovalClient
{
    Task<IReadOnlyList<DeviceAuthorizationPendingRequest>> PendingDevicesAsync(CancellationToken cancellation = default);

    Task<DeviceAuthorizationPreview> LookUpDeviceAsync(string code);

    Task AllowOrDenyAsync(Guid id, bool approve);
}

public sealed partial class ManagementClient : IDeviceApprovalClient
{
    Task IDeviceApprovalClient.AllowOrDenyAsync(Guid id, bool approve) => AnswerDeviceAsync(id, approve);

    /// <summary>The background read never asks for the Server Password; only the owner's answer may.</summary>
    Task<IReadOnlyList<DeviceAuthorizationPendingRequest>> IDeviceApprovalClient.PendingDevicesAsync(CancellationToken cancellation) =>
        TarvenApi.SendAsync<IReadOnlyList<DeviceAuthorizationPendingRequest>>(Pinned, HttpMethod.Get, "/api/v1/server/device-pairings",
            Library.Profile.Token, null, inspecting: false, cancellation);
}

/// <summary>
/// Devices waiting to be let in, for the owner's banner and the devices list ("device-requests-v1"):
/// read every six seconds while an owner profile is open and the window is in front, as a read the
/// app makes by itself. Allowing compares the code the device shows; when the server restarted
/// since the device asked, it no longer knows that code, so the owner types it and it is looked up.
/// </summary>
public sealed class DeviceApprovals : ObservableObject
{
    public static readonly TimeSpan Interval = TimeSpan.FromSeconds(6);

    private readonly IDeviceApprovalClient client;
    private readonly Func<bool> active;
    private readonly Func<TimeSpan, CancellationToken, Task> delay;
    private readonly HashSet<Guid> answered = [];
    private IReadOnlyList<DeviceAuthorizationPendingRequest> pending = [];

    /// <param name="active">Whether to ask now: the window is in front and an owner profile is open.</param>
    public DeviceApprovals(IDeviceApprovalClient client, Func<bool> active, Func<TimeSpan, CancellationToken, Task>? delay = null)
    {
        this.client = client;
        this.active = active;
        this.delay = delay ?? ((wait, cancellation) => Task.Delay(wait, cancellation));
    }

    /// <summary>The devices still waiting, without those answered here.</summary>
    public IReadOnlyList<DeviceAuthorizationPendingRequest> Pending
    {
        get => pending;
        private set
        {
            if (SetProperty(ref pending, value)) OnPropertyChanged(nameof(Current));
        }
    }

    /// <summary>The device the banner asks about, the one that asked first.</summary>
    public DeviceAuthorizationPendingRequest? Current => Pending.Count > 0 ? Pending[0] : null;

    /// <summary>The server doesn't let this profile see waiting devices; asking stopped.</summary>
    public bool Stopped { get; private set; }

    /// <summary>"Living Room TV wants to connect".</summary>
    public static string Title(DeviceAuthorizationPendingRequest request) => $"{request.DeviceName} wants to connect";

    /// <summary>What to compare before allowing it.</summary>
    public static string Detail(DeviceAuthorizationPendingRequest request) => request.Code is { Length: > 0 } code
        ? $"Allow it only if it shows {TarvenApi.ShowCode(code)}"
        : "Type the code it shows to allow it.";

    /// <summary>Whether allowing needs the code typed (the server restarted since the device asked).</summary>
    public static bool NeedsTypedCode(DeviceAuthorizationPendingRequest request) => request.Code is not { Length: > 0 };

    public async Task RunAsync(CancellationToken cancellation)
    {
        var failures = 0;
        while (!cancellation.IsCancellationRequested && !Stopped)
        {
            if (active())
            {
                try
                {
                    await RefreshAsync(cancellation);
                    failures = 0;
                }
                catch (TarvenApiException failure) when (failure.Status is 401 or 404
                    || (failure.Status == 403 && failure.Code is not ("management_locked" or "approval_required")))
                {
                    Stopped = true;
                    Pending = [];
                    return;
                }
                catch (Exception failure) when (failure is TarvenApiException or HttpRequestException)
                {
                    failures++;
                }
                catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
                {
                    return;
                }
            }
            try
            {
                await delay(failures == 0 ? Interval : TimeSpan.FromSeconds(Math.Min(60, 6 * (failures + 1))), cancellation);
            }
            catch (OperationCanceledException)
            {
                return;
            }
        }
    }

    /// <summary>Reads the waiting devices once, as the app's own read so the server can still rest.</summary>
    public async Task RefreshAsync(CancellationToken cancellation = default)
    {
        IReadOnlyList<DeviceAuthorizationPendingRequest> listed;
        using (TarvenApi.Background()) listed = await client.PendingDevicesAsync(cancellation);
        Pending = [.. listed.Where(request => !answered.Contains(request.Id)).OrderBy(request => request.CreatedAt)];
    }

    /// <summary>Allows the device; <paramref name="typedCode"/> when the server no longer knows its code. Returns a problem to show, or null.</summary>
    public async Task<string?> AllowAsync(DeviceAuthorizationPendingRequest request, string? typedCode = null)
    {
        var id = request.Id;
        if (NeedsTypedCode(request))
        {
            var digits = new string((typedCode ?? "").Where(char.IsAsciiDigit).ToArray());
            if (digits.Length != 8) return "Type the eight digits the device shows.";
            DeviceAuthorizationPreview preview;
            try
            {
                preview = await client.LookUpDeviceAsync(digits);
            }
            catch (TarvenApiException failure) when (failure.Status == 404)
            {
                return "This code doesn't match a device that is waiting. Check the code on the device.";
            }
            if (preview.Id != request.Id) return $"This code belongs to {preview.DeviceName}, not {request.DeviceName}.";
            id = preview.Id;
        }
        await client.AllowOrDenyAsync(id, approve: true);
        Answered(request);
        return null;
    }

    public async Task DenyAsync(DeviceAuthorizationPendingRequest request)
    {
        await client.AllowOrDenyAsync(request.Id, approve: false);
        Answered(request);
    }

    private void Answered(DeviceAuthorizationPendingRequest request)
    {
        answered.Add(request.Id);
        Pending = [.. Pending.Where(each => each.Id != request.Id)];
    }
}
