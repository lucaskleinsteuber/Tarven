using System.Net;
using Tarven.Contracts;
using Xunit;

namespace Tarven.Server.Tests;

public sealed class ServerFolderTests
{
    // Audit S-H1: Linux numbers O_DIRECTORY and O_NOFOLLOW differently on arm and arm64. With the x86
    // numbers a Raspberry Pi server asked for O_DIRECT on folders and lost its symlink protection.
    [Theory]
    [InlineData(false, System.Runtime.InteropServices.Architecture.X64, 0x20000, 0x10000)]
    [InlineData(false, System.Runtime.InteropServices.Architecture.Arm64, 0x8000, 0x4000)]
    [InlineData(false, System.Runtime.InteropServices.Architecture.Arm, 0x8000, 0x4000)]
    [InlineData(true, System.Runtime.InteropServices.Architecture.Arm64, 0x100, 0x100000)]
    [InlineData(true, System.Runtime.InteropServices.Architecture.X64, 0x100, 0x100000)]
    public void MediaIsOpenedWithTheFlagsOfThisSystemAndProcessor(bool macOS, System.Runtime.InteropServices.Architecture architecture, int noFollow, int directory)
    {
        var flags = Tarven.Server.Services.PinnedMediaHandle.OpenFlags(macOS, architecture);
        Assert.Equal(noFollow, flags.NoFollow);
        Assert.Equal(directory, flags.Directory);
        Assert.Equal(0x800, macOS ? 0x800 : flags.NonBlocking);
    }

    // The list under / leaves Linux's system folders out; typing their path must not open them
    // either. Removable drives under /run/media stay reachable.
    [Theory]
    [InlineData("/etc", true)]
    [InlineData("/etc/ssh", true)]
    [InlineData("/proc/1", true)]
    [InlineData("/sys", true)]
    [InlineData("/root", true)]
    [InlineData("/boot/efi", true)]
    [InlineData("/usr/share", true)]
    [InlineData("/run/user/1000", true)]
    [InlineData("/run/media/viewer/Synthetic Drive", false)]
    [InlineData("/run/media", false)]
    [InlineData("/etcetera", false)]
    [InlineData("/mnt/media", false)]
    [InlineData("/srv/films", false)]
    [InlineData("/", false)]
    public void LinuxSystemFoldersCannotBeOpenedByTheirPath(string path, bool closed) =>
        Assert.Equal(closed, Tarven.Server.Services.ServerFolderBrowser.IsLinuxSystemFolder(path));

    [Fact]
    public async Task OwnersBrowseServerFoldersButNeverFilesLinksOrHiddenFolders()
    {
        var root = Directory.CreateTempSubdirectory("tarven-folders-");
        try
        {
            Directory.CreateDirectory(Path.Combine(root.FullName, "Shows"));
            Directory.CreateDirectory(Path.Combine(root.FullName, "Movies"));
            Directory.CreateDirectory(Path.Combine(root.FullName, ".Hidden"));
            Directory.CreateDirectory(Path.Combine(root.FullName, "Outside"));
            Directory.CreateSymbolicLink(Path.Combine(root.FullName, "Linked"), Path.Combine(root.FullName, "Outside"));
            File.WriteAllBytes(Path.Combine(root.FullName, "Synthetic.mkv"), [1, 2, 3]);

            using var factory = new TarvenServerFactory();
            using var client = factory.CreateClient();
            var owner = await ApiTestClient.SetupOwnerAsync(client);

            var places = await ListAsync(client, owner.Token, null);
            Assert.Null(places.Path);
            Assert.NotEmpty(places.Folders);

            var listing = await ListAsync(client, owner.Token, root.FullName);
            Assert.Equal(Path.GetFullPath(root.FullName), listing.Path);
            Assert.Equal(root.Parent!.FullName, listing.Parent);
            Assert.Equal(["Movies", "Outside", "Shows"], listing.Folders.Select(folder => folder.Name));
            Assert.Equal(Path.Combine(root.FullName, "Movies"), listing.Folders[0].Path);

            // Each folder says whether it can be read and about how many videos are right inside it
            // ("folder-browser-v1"); hidden files and other files don't count, and nothing is written.
            File.WriteAllBytes(Path.Combine(root.FullName, "Movies", "Invented One.mkv"), [1]);
            File.WriteAllBytes(Path.Combine(root.FullName, "Movies", "Invented Two.MP4"), [2]);
            File.WriteAllBytes(Path.Combine(root.FullName, "Movies", ".Invented Hidden.mkv"), [3]);
            File.WriteAllBytes(Path.Combine(root.FullName, "Movies", "Notes.txt"), [4]);
            var counted = await ListAsync(client, owner.Token, root.FullName);
            var movies = counted.Folders.Single(folder => folder.Name == "Movies");
            Assert.Equal(true, movies.Readable);
            Assert.Equal(2, movies.Videos);
            Assert.Equal(0, counted.Folders.Single(folder => folder.Name == "Shows").Videos);
            var before = Directory.GetFileSystemEntries(root.FullName, "*", SearchOption.AllDirectories).Length;
            using (var drives = ApiTestClient.Authorized(HttpMethod.Get, "/api/v1/libraries/folders/drives", owner.Token))
            using (var response = await client.SendAsync(drives))
            {
                response.EnsureSuccessStatusCode();
                var list = await ApiTestClient.ReadAsync<ServerDrive[]>(response);
                Assert.All(list, drive => Assert.True(drive.TotalBytes >= drive.FreeBytes));
            }
            Assert.Equal(before, Directory.GetFileSystemEntries(root.FullName, "*", SearchOption.AllDirectories).Length);

            using (var relative = ApiTestClient.Authorized(HttpMethod.Get, "/api/v1/libraries/folders?path=Movies", owner.Token))
            using (var response = await client.SendAsync(relative))
            {
                Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
            }

            var missing = Uri.EscapeDataString(Path.Combine(root.FullName, "Missing"));
            using (var request = ApiTestClient.Authorized(HttpMethod.Get, $"/api/v1/libraries/folders?path={missing}", owner.Token))
            using (var response = await client.SendAsync(request))
            {
                Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
            }

            using (var anonymous = await client.GetAsync("/api/v1/libraries/folders"))
            {
                Assert.Equal(HttpStatusCode.Unauthorized, anonymous.StatusCode);
            }
        }
        finally
        {
            root.Delete(recursive: true);
        }
    }

    private static async Task<ServerFolderListing> ListAsync(HttpClient client, string token, string? path)
    {
        var query = path is null ? "" : "?path=" + Uri.EscapeDataString(path);
        using var request = ApiTestClient.Authorized(HttpMethod.Get, "/api/v1/libraries/folders" + query, token);
        using var response = await client.SendAsync(request);
        response.EnsureSuccessStatusCode();
        return await ApiTestClient.ReadAsync<ServerFolderListing>(response);
    }
}
