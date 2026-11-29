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
                .Select(child => new ServerFolder(child.Name, child.FullName))
                .ToList();
            if (folders.Count > MaximumFolders)
                throw new LibraryException("folder_too_large", "This folder contains too many folders. Choose a folder further down.", StatusCodes.Status413PayloadTooLarge);
            return new(full, directory.Parent?.FullName,
                [.. folders.OrderBy(folder => folder.Name, StringComparer.CurrentCultureIgnoreCase)]);
        }
        catch (Exception exception) when (exception is UnauthorizedAccessException or IOException)
        {
            throw new LibraryException("folder_unreadable", UnreadableHelp(full), StatusCodes.Status403Forbidden);
        }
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
