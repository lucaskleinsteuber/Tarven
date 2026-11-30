namespace Tarven.Linux.Core.Management;

/// <summary>
/// The hour of the server's daily automatic backup as Settings › Backups shows it, the same words
/// as the Mac app and the browser: "Any Time" for -1 (the interval decides), otherwise "03:00" in
/// the server's local time.
/// </summary>
public static class BackupHourText
{
    public static string Label(int hour) => hour is >= 0 and <= 23 ? $"{hour:00}:00" : "Any Time";
}
