namespace Tarven.Contracts;

public enum DeviceAuthorizationState
{
    Pending,
    Approved,
    Denied,
    Cancelled,
    Expired,
}

public sealed record DeviceAuthorizationStartRequest(string DeviceName);

public sealed record DeviceAuthorizationStartResponse(
    Guid Id,
    string Code,
    string Secret,
    DateTimeOffset ExpiresAt,
    int PollIntervalSeconds = 5);

public sealed record DeviceAuthorizationSecretRequest(string Secret);

public sealed record DeviceAuthorizationLookupRequest(string Code);

public sealed record DeviceAuthorizationPreview(
    Guid Id,
    string DeviceName,
    Guid ServerId,
    string ServerName,
    DeviceAuthorizationState State,
    DateTimeOffset ExpiresAt);

/// <summary>
/// A device waiting to be let in, for the owner's list ("device-requests-v1"): it is shown in the
/// browser and the apps, so the owner allows it without typing its code. <paramref name="Code"/> is
/// the code the device shows, to compare; null when the server restarted since the device asked
/// (the code then has to be typed). <paramref name="Platform"/> is what the app said it is
/// ("macos", "linux", "ios", "tvos", "web"), or null.
/// </summary>
public sealed record DeviceAuthorizationPendingRequest(
    Guid Id,
    string DeviceName,
    string? Code,
    string? Platform,
    DateTimeOffset CreatedAt,
    DateTimeOffset ExpiresAt);

public sealed record DeviceAuthorizationStatusResponse(
    DeviceAuthorizationState State,
    DateTimeOffset ExpiresAt,
    int PollIntervalSeconds = 5,
    AuthenticationResponse? Authentication = null,
    bool Acknowledged = false);
