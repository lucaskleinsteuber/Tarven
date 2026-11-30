using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using Tarven.Contracts;
using Tarven.Server.Data;

namespace Tarven.Server.Services;

/// <summary>
/// Sidebar and Home choices that follow a profile to every app ("profile-preferences-v1", owner,
/// 30.11.2026). Only the profile itself reads and writes them; a write changes only the fields it
/// names, and the stored document stays small.
/// </summary>
public sealed partial class ProfilePreferenceService(TarvenDbContext database, TimeProvider clock)
{
    public const int MaximumListLength = 40;
    public const int MaximumBytes = 8 * 1024;
    private static readonly int[] ContinueWatchingMonths = [0, 1, 3, 6];
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    public async Task<ProfilePreferencesResponse> ReadAsync(Guid userId, CancellationToken token)
    {
        var record = await database.ProfilePreferences.AsNoTracking().SingleOrDefaultAsync(entry => entry.UserId == userId, token);
        return record is null ? new ProfilePreferencesResponse(new ProfilePreferences(), null) : new ProfilePreferencesResponse(Parse(record.Json), record.UpdatedAt);
    }

    public async Task<ProfilePreferencesResponse> WriteAsync(Guid userId, ProfilePreferences? change, CancellationToken token)
    {
        Validate(change ?? throw Invalid("Send the choices to keep."));
        var record = await database.ProfilePreferences.SingleOrDefaultAsync(entry => entry.UserId == userId, token);
        var merged = Merge(record is null ? new ProfilePreferences() : Parse(record.Json), change);
        var text = JsonSerializer.Serialize(merged, Json);
        if (System.Text.Encoding.UTF8.GetByteCount(text) > MaximumBytes) throw Invalid("These choices are too large to keep.");
        if (record is null)
        {
            record = new ProfilePreferenceRecord { UserId = userId };
            database.ProfilePreferences.Add(record);
        }
        record.Json = text;
        record.UpdatedAt = clock.GetUtcNow();
        await database.SaveChangesAsync(token);
        return new ProfilePreferencesResponse(merged, record.UpdatedAt);
    }

    /// <summary>The stored choices with the named fields replaced; fields left out stay.</summary>
    public static ProfilePreferences Merge(ProfilePreferences stored, ProfilePreferences change) => new(
        change.SidebarOrder ?? stored.SidebarOrder,
        change.SidebarHidden ?? stored.SidebarHidden,
        change.HomeRowOrder ?? stored.HomeRowOrder,
        change.HomeRowsHidden ?? stored.HomeRowsHidden,
        change.ContinueWatchingMonths ?? stored.ContinueWatchingMonths,
        change.StartScreen ?? stored.StartScreen,
        change.ShowWatchedInRows ?? stored.ShowWatchedInRows,
        change.HideOfflineTitles ?? stored.HideOfflineTitles);

    public static void Validate(ProfilePreferences value)
    {
        foreach (var list in new[] { value.SidebarOrder, value.SidebarHidden, value.HomeRowOrder, value.HomeRowsHidden })
        {
            if (list is null) continue;
            if (list.Count > MaximumListLength || list.Any(id => id is null || !IdExpression().IsMatch(id)) || list.Distinct(StringComparer.Ordinal).Count() != list.Count)
                throw Invalid("Use up to 40 different places or rows, each named with letters and digits.");
        }
        if (value.ContinueWatchingMonths is { } months && !ContinueWatchingMonths.Contains(months))
            throw Invalid("Remove from Continue Watching After is Never, 1, 3 or 6 months.");
        if (value.StartScreen is { } start && !IdExpression().IsMatch(start))
            throw Invalid("Choose a known start page.");
    }

    private static ProfilePreferences Parse(string text)
    {
        try { return JsonSerializer.Deserialize<ProfilePreferences>(text, Json) ?? new ProfilePreferences(); }
        catch (JsonException) { return new ProfilePreferences(); }
    }

    private static AccountException Invalid(string message) => new("invalid_profile_preferences", message, 400);

    [GeneratedRegex("^[A-Za-z][A-Za-z0-9]{0,39}$")]
    private static partial Regex IdExpression();
}
