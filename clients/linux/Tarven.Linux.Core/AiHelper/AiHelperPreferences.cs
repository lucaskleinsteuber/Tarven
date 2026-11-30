using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.AiHelper;

/// <summary>
/// Settings › Subtitles and Intros › This Computer (once "AI Helper"): whether the server may use
/// this PC for AI subtitles (off until the person turns it on), whether it helps only while the PC
/// is plugged in (on), only between certain hours, and with at most how many processor cores (0:
/// Tarven chooses).
/// </summary>
public sealed record AiHelperPreferences(bool Enabled = false, bool OnlyWhilePluggedIn = true,
    bool OnlyBetweenHours = false, int HoursFrom = 22, int HoursTo = 7, int MaximumCores = 0)
{
    /// <summary>Whether the hour of the day falls in the chosen hours; a window past midnight works too.</summary>
    public bool AllowsHour(int hour) => !OnlyBetweenHours || HoursFrom == HoursTo
        || (HoursFrom < HoursTo ? hour >= HoursFrom && hour < HoursTo : hour >= HoursFrom || hour < HoursTo);

    public const string Key = "aiHelper.preferences.v1";

    public static AiHelperPreferences Load(ISettingsStore store)
    {
        try
        {
            return store.Read<AiHelperPreferences>(Key) ?? new AiHelperPreferences();
        }
        catch (System.Text.Json.JsonException)
        {
            return new AiHelperPreferences();
        }
    }

    public void Save(ISettingsStore store) => store.Write(Key, this);
}

/// <summary>Whether this PC runs on its battery; a small adapter, so tests need no real power supply.</summary>
public interface IPowerSupply
{
    /// <summary>The PC has a battery at all (a laptop); desktops don't, and the option is hidden there.</summary>
    bool HasBattery { get; }

    /// <summary>It runs on its battery right now.</summary>
    bool OnBattery { get; }
}

/// <summary>
/// Reads <c>/sys/class/power_supply</c>, which the kernel keeps for every PC: a supply of type
/// "Battery" means a laptop; a mains or USB supply with <c>online</c> 1 means it is plugged in. Only
/// these small files are read; nothing is changed and no drive is woken.
/// </summary>
public sealed class SysPowerSupply(string root = "/sys/class/power_supply") : IPowerSupply
{
    public bool HasBattery => Supplies().Any(supply => supply.Type == "Battery" && supply.Scope != "Device");

    public bool OnBattery
    {
        get
        {
            var supplies = Supplies();
            var batteries = supplies.Where(supply => supply.Type == "Battery" && supply.Scope != "Device").ToList();
            if (batteries.Count == 0) return false;
            var chargers = supplies.Where(supply => supply.Type is "Mains" or "USB" or "USB_C" or "USB_PD" or "Wireless").ToList();
            if (chargers.Count > 0) return !chargers.Any(supply => supply.Online == "1");
            return batteries.Any(battery => battery.Status == "Discharging");
        }
    }

    private sealed record Supply(string? Type, string? Online, string? Status, string? Scope);

    private List<Supply> Supplies()
    {
        var found = new List<Supply>();
        try
        {
            if (!Directory.Exists(root)) return found;
            foreach (var folder in Directory.EnumerateDirectories(root).Take(32))
                found.Add(new Supply(Read(folder, "type"), Read(folder, "online"), Read(folder, "status"), Read(folder, "scope")));
        }
        catch (Exception failure) when (failure is IOException or UnauthorizedAccessException)
        {
        }
        return found;
    }

    private static string? Read(string folder, string name)
    {
        try
        {
            var path = Path.Combine(folder, name);
            if (!File.Exists(path)) return null;
            using var reader = new StreamReader(path);
            var buffer = new char[64];
            var length = reader.Read(buffer, 0, buffer.Length);
            return new string(buffer, 0, length).Trim();
        }
        catch (Exception failure) when (failure is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }
}

/// <summary>Why this PC shouldn't take AI work right now, for the heartbeat's "accepting" and the state line.</summary>
public static class AiHelperPause
{
    /// <returns>Null when this PC may work; otherwise what to show.</returns>
    public static string? Reason(AiHelperPreferences preferences, IPowerSupply power, bool playing, int? hourNow = null)
    {
        if (!preferences.Enabled) return "Off.";
        if (playing) return "Paused while Tarven plays something on this PC.";
        if (preferences.OnlyWhilePluggedIn && power.OnBattery) return "Paused while this PC runs on its battery.";
        if (!preferences.AllowsHour(hourNow ?? DateTime.Now.Hour))
            return $"Waiting for the hours you chose ({preferences.HoursFrom:00}:00–{preferences.HoursTo:00}:00).";
        return null;
    }
}
