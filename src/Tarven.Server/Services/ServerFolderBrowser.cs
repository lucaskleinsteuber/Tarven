using Tarven.Contracts;

namespace Tarven.Server.Services;

/// <summary>
/// Lists folders on the server computer so an owner or administrator on another computer can
/// choose a storage location there. It shows folder names only, never files or their contents,
/// and changes nothing. Links are left out, as storage locations cannot be links.
/// </summary>
public static class ServerFolderBrowser
{
    private const int MaximumFolders = 2_000;

    // Kernel and system folders that never hold media on Linux.
    private static readonly HashSet<string> LinuxSystemFolders =
        ["/proc", "/sys", "/dev", "/run", "/boot", "/etc", "/bin", "/sbin", "/lib", "/lib32", "/lib64", "/libx32", "/usr", "/var",
            "/tmp", "/snap", "/lost+found", "/opt", "/root", "/cdrom"];

    // Of those, the ones that cannot be opened by typing their path either. /run keeps
    // /run/media, where Arch and Fedora mount removable drives.
    private static readonly string[] ClosedLinuxFolders =
        ["/proc", "/sys", "/dev", "/boot", "/etc", "/bin", "/sbin", "/lib", "/lib32", "/lib64", "/libx32", "/usr", "/lost+found", "/root"];

    /// <summary>Whether <paramref name="fullPath"/> is in a Linux system folder that never holds media.</summary>
    internal static bool IsLinuxSystemFolder(string fullPath)
    {
        static bool Within(string path, string folder) =>
            path == folder || path.StartsWith(folder + "/", StringComparison.Ordinal);
        if (Within(fullPath, "/run")) return !Within(fullPath, "/run/media");
        return ClosedLinuxFolders.Any(folder => Within(fullPath, folder));
    }

    public static ServerFolderListing List(string? path)
    {
        if (string.IsNullOrWhiteSpace(path)) return new(null, null, Places());
        if (!System.IO.Path.IsPathFullyQualified(path))
            throw new LibraryException("folder_path_invalid", "Choose a folder by its full path on the server.", StatusCodes.Status400BadRequest);
        var full = System.IO.Path.GetFullPath(path);
        var directory = new DirectoryInfo(full);
        if (!directory.Exists || directory.LinkTarget is not null || (OperatingSystem.IsLinux() && IsLinuxSystemFolder(full)))
            throw new LibraryException("folder_not_found", "This folder is not available on the server.", StatusCodes.Status404NotFound);
        try
        {
            var folders = directory.EnumerateDirectories()
                .Where(child => child.LinkTarget is null && !child.Name.StartsWith('.')
                    && (child.Attributes & (FileAttributes.Hidden | FileAttributes.System)) == 0
                    && !(OperatingSystem.IsLinux() && LinuxSystemFolders.Contains(child.FullName)))
                .Take(MaximumFolders + 1)
                .ToList();
            if (folders.Count > MaximumFolders)
                throw new LibraryException("folder_too_large", "This folder contains too many folders. Choose a folder further down.", StatusCodes.Status413PayloadTooLarge);
            // Only the first level is looked at, and only names: whether the server may read the
            // folder and about how many videos are right inside it, so the owner sees where movies are.
            return new(full, directory.Parent?.FullName,
                [.. folders.Select(Describe).OrderBy(folder => folder.Name, StringComparer.CurrentCultureIgnoreCase)]);
        }
        catch (Exception exception) when (exception is UnauthorizedAccessException or IOException)
        {
            throw new LibraryException("folder_unreadable", UnreadableHelp(full), StatusCodes.Status403Forbidden);
        }
    }

    private static readonly HashSet<string> VideoExtensions = new(StringComparer.OrdinalIgnoreCase)
        { ".mkv", ".mp4", ".m4v", ".mov", ".avi", ".ts", ".m2ts", ".wmv", ".webm", ".mpg", ".mpeg", ".flv", ".3gp" };

    /// <summary>A folder with whether it can be read and how many videos are directly inside it.</summary>
    internal static ServerFolder Describe(DirectoryInfo folder)
    {
        try
        {
            var videos = folder.EnumerateFiles()
                .Where(file => !file.Name.StartsWith('.') && VideoExtensions.Contains(file.Extension))
                .Take(ServerFolderLimits.CountedVideos + 1)
                .Count();
            return new ServerFolder(folder.Name, folder.FullName, true, videos);
        }
        catch (Exception exception) when (exception is UnauthorizedAccessException or IOException or System.Security.SecurityException)
        {
            return new ServerFolder(folder.Name, folder.FullName, false, null);
        }
    }

    /// <summary>
    /// The drives the server sees, with their size and free space, for the browser's side list:
    /// fixed, removable and network drives that are mounted where media usually are.
    /// </summary>
    public static IReadOnlyList<ServerDrive> Drives()
    {
        static bool Interesting(DriveInfo drive)
        {
            if (!drive.IsReady || drive.DriveType is not (DriveType.Fixed or DriveType.Removable or DriveType.Network)) return false;
            var root = drive.RootDirectory.FullName;
            if (OperatingSystem.IsWindows()) return true;
            if (root == "/") return true;
            string[] places = OperatingSystem.IsMacOS() ? ["/Volumes/"] : ["/mnt/", "/media/", "/run/media/", "/srv/", "/home/"];
            return places.Any(place => (root + "/").StartsWith(place, StringComparison.Ordinal));
        }
        try
        {
            return [.. DriveInfo.GetDrives().Where(Interesting)
                .Select(drive =>
                {
                    var label = SafeLabel(drive);
                    var path = drive.RootDirectory.FullName;
                    return new ServerDrive(string.IsNullOrWhiteSpace(label) ? (path == "/" ? "System Drive" : Path.GetFileName(path.TrimEnd('/'))) : label,
                        path, drive.TotalSize, drive.AvailableFreeSpace);
                })
                .DistinctBy(drive => drive.Path)
                .OrderBy(drive => drive.Path == "/" ? 1 : 0).ThenBy(drive => drive.Name, StringComparer.CurrentCultureIgnoreCase)];
        }
        catch (Exception exception) when (exception is UnauthorizedAccessException or IOException)
        {
            return [];
        }
    }

    private static string? SafeLabel(DriveInfo drive)
    {
        try { return drive.VolumeLabel; }
        catch (Exception exception) when (exception is UnauthorizedAccessException or IOException or PlatformNotSupportedException) { return null; }
    }

    /// <summary>
    /// Why a folder can't be read here and what lets Tarven read it, for this kind of server. The
    /// server can't fix it itself: that takes root, or the system's own privacy settings.
    /// </summary>
    internal static string UnreadableHelp(string folder)
    {
        if (OperatingSystem.IsMacOS())
            return "macOS keeps this folder private. Allow Tarven in System Settings › Privacy & Security › Files and Folders, or Full Disk Access, then try again.";
        if (Environment.GetEnvironmentVariable("TARVEN_DOCKER") == "1")
            return "In Docker, Tarven sees only the folders compose.yaml gives it. Add this one under volumes, read-only (:ro), then run docker compose up -d.";
        if (LinuxPackage.IsInstalled)
            return $"Tarven runs as the user “tarven”, which may not read this folder. On the server, let it read once with: sudo setfacl -R -m u:tarven:rX \"{folder}\". That only adds read permission for Tarven; the files themselves stay as they are.";
        return "Tarven Server may not read this folder. Give the user it runs as read access, then try again.";
    }

    /// <summary>Where drives and media usually are on this kind of computer.</summary>
    internal static IReadOnlyList<ServerFolder> Places()
    {
        if (OperatingSystem.IsWindows())
        {
            return [.. DriveInfo.GetDrives().Where(drive => drive.IsReady && drive.DriveType is DriveType.Fixed or DriveType.Removable or DriveType.Network)
                .Select(drive => new ServerFolder(drive.Name.TrimEnd('\\'), drive.RootDirectory.FullName))];
        }

        var candidates = OperatingSystem.IsMacOS()
            ? new[] { ("Drives", "/Volumes"), ("Home", Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)) }
            : [("Mounted Drives", "/mnt"), ("Removable Drives", "/media"), ("Server Data", "/srv"), ("Home Folders", "/home")];
        return [.. candidates.Where(place => !string.IsNullOrEmpty(place.Item2) && Directory.Exists(place.Item2))
            .Select(place => new ServerFolder(place.Item1, place.Item2))
            .Append(new ServerFolder("Computer", "/"))];
    }
}
