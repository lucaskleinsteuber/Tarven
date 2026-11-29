using Tarven.Contracts;
using Tarven.Linux.Core.Connection;

namespace Tarven.Linux.Core.Api;

/// <summary>
/// A new app asks to be let in ("device-requests-v1"): it shows a code, the owner allows it in the
/// browser or another Tarven app, and the server hands this app its credential. Every request goes
/// over the connection pinned to the key the person just compared.
/// </summary>
public sealed partial class TarvenApi
{
    /// <summary>POST /api/v1/auth/device-pairings: starts a request that lasts five minutes.</summary>
    public Task<DeviceAuthorizationStartResponse> StartDeviceRequestAsync(InspectedServer server, string deviceName, CancellationToken cancellation)
    {
        var name = deviceName.Trim();
        if (name.Length is 0 or > 128) name = "Linux PC";
        return SendAsync<DeviceAuthorizationStartResponse>(Pinned(server.Address, server.Fingerprint), HttpMethod.Post,
            "/api/v1/auth/device-pairings", null, new DeviceAuthorizationStartRequest(name), inspecting: false, cancellation);
    }

    /// <summary>POST /api/v1/auth/device-pairings/{id}/status with the request's secret.</summary>
    public Task<DeviceAuthorizationStatusResponse> DeviceRequestStatusAsync(InspectedServer server, Guid id, string secret, CancellationToken cancellation) =>
        SendAsync<DeviceAuthorizationStatusResponse>(Pinned(server.Address, server.Fingerprint), HttpMethod.Post,
            $"/api/v1/auth/device-pairings/{id}/status", null, new DeviceAuthorizationSecretRequest(secret), inspecting: false, cancellation);

    /// <summary>POST …/{id}/ack once the credential is saved here, so the server forgets the request.</summary>
    public Task AcknowledgeDeviceRequestAsync(InspectedServer server, Guid id, string secret, CancellationToken cancellation) =>
        SendAsync<byte[]>(Pinned(server.Address, server.Fingerprint), HttpMethod.Post,
            $"/api/v1/auth/device-pairings/{id}/ack", null, new DeviceAuthorizationSecretRequest(secret), inspecting: false, cancellation);

    /// <summary>POST …/{id}/cancel: this app gave up waiting.</summary>
    public Task CancelDeviceRequestAsync(InspectedServer server, Guid id, string secret, CancellationToken cancellation) =>
        SendAsync<byte[]>(Pinned(server.Address, server.Fingerprint), HttpMethod.Post,
            $"/api/v1/auth/device-pairings/{id}/cancel", null, new DeviceAuthorizationSecretRequest(secret), inspecting: false, cancellation);

    /// <summary>The saved connection for a credential the server handed out, as after a pairing code.</summary>
    public static StoredServer Paired(InspectedServer server, AuthenticationResponse credential)
    {
        if (!IsValidSecret(credential.Token)) throw TarvenApiException.InvalidResponse();
        return new StoredServer(server.Info.ServerId, server.Info.Name, server.Address, server.Fingerprint, credential.Token,
            credential.SessionId, credential.ExpiresAt, credential.User, WakeOnLanAddresses: server.Info.WakeOnLanAddresses,
            Hosting: server.Info.Hosting, PowerSavingEnabled: server.Info.PowerSavingEnabled);
    }

    /// <summary>"12345678" as "1234 5678", the way every Tarven app shows a device code.</summary>
    public static string ShowCode(string? code)
    {
        var digits = new string((code ?? "").Where(char.IsAsciiDigit).ToArray());
        return digits.Length == 8 ? digits[..4] + " " + digits[4..] : digits;
    }
}
