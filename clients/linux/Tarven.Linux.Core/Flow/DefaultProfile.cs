using Tarven.Contracts;
using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.Flow;

/// <summary>
/// "Start with This Profile", as on the Mac: the profile this PC opens by itself when Tarven
/// starts, so "Who's watching?" goes straight to its PIN. Kept on this PC only, one per server (a
/// profile's ID belongs to one server). A server with a single profile starts with it without
/// being asked. "Choose Another Profile" and Switch Profile always show every profile.
/// </summary>
public static class DefaultProfile
{
    public const string StorageKey = "defaultProfiles";
    /// <summary>Profiles of servers this PC no longer uses drop out once the list is longer than this.</summary>
    public const int MaximumKept = 16;

    /// <summary>The profile to open when the picker first appears: the chosen one, else the only one.</summary>
    public static WatchingProfile? Starting(IReadOnlyList<WatchingProfile> profiles, IReadOnlyList<Guid> chosen)
    {
        if (profiles.FirstOrDefault(profile => chosen.Contains(profile.Id)) is { } picked)
            return ProfilePickerModel.CanChoose(picked) ? picked : null;
        return profiles.Count == 1 && ProfilePickerModel.CanChoose(profiles[0]) ? profiles[0] : null;
    }

    /// <summary>The new list after turning "Start with This Profile" on or off for one profile.</summary>
    public static List<Guid> Choosing(WatchingProfile profile, bool isDefault, IEnumerable<WatchingProfile> profiles, IEnumerable<Guid> chosen)
    {
        var sameServer = profiles.Select(item => item.Id).Append(profile.Id).ToHashSet();
        var kept = chosen.Where(id => !sameServer.Contains(id)).ToList();
        if (isDefault) kept.Insert(0, profile.Id);
        return kept.Take(MaximumKept).ToList();
    }

    public static IReadOnlyList<Guid> Chosen(ISettingsStore store) => store.Read<List<Guid>>(StorageKey) ?? [];

    public static void Set(ISettingsStore store, WatchingProfile profile, bool isDefault, IEnumerable<WatchingProfile> profiles)
    {
        var ids = Choosing(profile, isDefault, profiles, Chosen(store));
        if (ids.Count == 0) store.Remove(StorageKey);
        else store.Write(StorageKey, ids);
    }
}
