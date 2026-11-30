namespace Tarven.Contracts;

// Play On was removed (owner, 30.11.2026). Apps from before still send these; the server answers
// them quietly (RemotePlaybackEndpoints).

public sealed record PlayerHeartbeatRequest(
    string DeviceId,
    string DeviceName,
    string ClientType,
    bool IsPlaying,
    Guid? MediaId = null,
    string? Title = null,
    double? PositionSeconds = null,
    double? DurationSeconds = null,
    bool IsPaused = false);

public sealed record PlayerHeartbeatResponse(
    bool Success,
    DateTimeOffset Timestamp);

public sealed record RemotePlaybackCommand(
    Guid CommandId,
    string Action,
    Guid? MediaId,
    double? PositionSeconds,
    double? SkipSeconds,
    DateTimeOffset CreatedAt);
