using System.Globalization;
using System.Text;

namespace Tarven.Server.Services;

/// <summary>
/// The easy address a server at home is reached at: <c>tarven.local</c>, announced over mDNS
/// beside the server's own service (<see cref="BonjourAdvertisementService"/>). A second Tarven
/// server in the same network takes <c>tarven-2.local</c>, and so on. Only a server meant to serve
/// (the Linux package, Docker) announces it; a Mac or Linux PC hosting Tarven in its app keeps its
/// own name. The name in use is kept in the data folder, so the installer can show it and a
/// restart keeps it.
/// </summary>
public sealed class LocalWebName(ServerRuntimeOptions runtime)
{
    public const string FileName = "local-address";
    public const string BaseName = "tarven";
    public const int MaximumNumber = 9;
    /// <summary>The DNS-SD type the name is announced with; browsers that list services show it.</summary>
    public const string ServiceType = "_https._tcp";

    private string? current;

    /// <summary>The host name in use ("tarven.local"), or null when this server announces none.</summary>
    public string? Current => Volatile.Read(ref current);

    private string Path => System.IO.Path.Combine(runtime.DataDirectory, FileName);

    /// <summary>Whether this server announces an easy name at all.</summary>
    public static bool Applies(ServerRuntimeOptions runtime) =>
        runtime.LanAccessEnabled && !ServerHosting.ByApp(ServerHosting.Kind(runtime));

    /// <summary>The name chosen at an earlier start, if it is still a valid one.</summary>
    public string? Previous()
    {
        try
        {
            if (!File.Exists(Path)) return null;
            var saved = File.ReadAllText(Path, Encoding.ASCII).Trim();
            return IsValid(saved) ? Label(saved) : null;
        }
        catch (IOException) { return null; }
        catch (UnauthorizedAccessException) { return null; }
    }

    /// <summary>Remembers the name in use (label only, e.g. "tarven") and writes "tarven.local" down.</summary>
    public void Use(string label)
    {
        if (!IsValid(label)) throw new ArgumentException("Not a Tarven host name.", nameof(label));
        Volatile.Write(ref current, $"{label}.local");
        try { File.WriteAllText(Path, $"{label}.local\n", Encoding.ASCII); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    /// <summary>
    /// Picks the first free name: the one used before when nobody else has it, else tarven,
    /// tarven-2 … tarven-9. <paramref name="takenByOthers"/> are host names other servers announce
    /// (with or without ".local", in any case). Null when all are taken.
    /// </summary>
    public static string? Choose(IEnumerable<string> takenByOthers, string? previous)
    {
        var taken = takenByOthers.Select(Label).ToHashSet(StringComparer.OrdinalIgnoreCase);
        if (previous is not null && IsValid(previous) && !taken.Contains(Label(previous))) return Label(previous);
        for (var number = 1; number <= MaximumNumber; number++)
        {
            var label = number == 1 ? BaseName : $"{BaseName}-{number.ToString(CultureInfo.InvariantCulture)}";
            if (!taken.Contains(label)) return label;
        }
        return null;
    }

    /// <summary>"Tarven-2.local." → "tarven-2".</summary>
    public static string Label(string hostName)
    {
        var name = hostName.Trim().TrimEnd('.').ToLowerInvariant();
        return name.EndsWith(".local", StringComparison.Ordinal) ? name[..^".local".Length] : name;
    }

    /// <summary>Only tarven and tarven-2 … tarven-9.</summary>
    public static bool IsValid(string hostName)
    {
        var label = Label(hostName);
        if (label == BaseName) return true;
        return label.Length == BaseName.Length + 2 && label.StartsWith(BaseName + "-", StringComparison.Ordinal)
            && label[^1] is >= '2' and <= '9';
    }
}
