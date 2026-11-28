using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.Library;

/// <summary>
/// Recent searches, as in every Tarven app: a profile's last five on this PC, each once whatever its
/// case, at least two characters long. Shown while the search field is empty.
/// </summary>
public static class RecentSearches
{
    public const int Limit = 5;

    public static IReadOnlyList<string> Remembering(string query, IEnumerable<string> searches)
    {
        var text = query.Trim();
        if (text.Length > 256) text = text[..256];
        var list = searches.ToList();
        if (text.Length < 2) return list.Take(Limit).ToList();
        return list.Where(entry => !string.Equals(entry, text, StringComparison.OrdinalIgnoreCase))
            .Prepend(text).Take(Limit).ToList();
    }

    public static string Key(Guid userId) => $"recentSearches.{userId}";

    public static IReadOnlyList<string> Stored(ISettingsStore store, Guid userId) => store.Read<List<string>>(Key(userId)) ?? [];

    public static void Remember(ISettingsStore store, Guid userId, string query) =>
        store.Write(Key(userId), Remembering(query, Stored(store, userId)).ToList());

    public static void Clear(ISettingsStore store, Guid userId) => store.Remove(Key(userId));
}
