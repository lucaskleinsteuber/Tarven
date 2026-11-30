namespace Tarven.Server.Data;

/// <summary>A profile's choices that follow it to every app ("profile-preferences-v1"), as JSON.</summary>
public sealed class ProfilePreferenceRecord
{
    public Guid UserId { get; set; }
    public ServerUser User { get; set; } = null!;
    public string Json { get; set; } = "{}";
    public DateTimeOffset UpdatedAt { get; set; }
}
