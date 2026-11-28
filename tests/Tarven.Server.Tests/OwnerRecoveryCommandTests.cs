using System.Net;
using System.Net.Http.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Tarven.Contracts;
using Tarven.Server.Data;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>`sudo tarven reset-pin` and `reset-password` on a server without a screen.</summary>
public sealed class OwnerRecoveryCommandTests
{
    private const string OldPassword = "correct horse battery staple";
    private const string NewPassword = "a brand new synthetic password";

    [Fact]
    public async Task ReplacesTheOwnersPinAndServerPasswordWhileTheServerIsStopped()
    {
        var directory = TestPaths.CreateDataDirectory();
        try
        {
            Guid ownerId;
            using (var before = new TarvenServerFactory(directory))
            {
                using var client = before.CreateClient();
                ownerId = (await ApiTestClient.SetupOwnerAsync(client)).User.Id;
                // While the server runs it holds its data folder, so the command changes nothing.
                Assert.Equal(1, await RunAsync("reset-pin", directory));
            }

            await using (var database = Open(directory))
            {
                var owner = await OwnerRecoveryCommand.FindOwnerAsync(database, null, CancellationToken.None);
                Assert.Equal(ownerId, owner.Id);
                await Assert.ThrowsAsync<ArgumentException>(() => OwnerRecoveryCommand.ResetPinAsync(database, owner, "12ab", CancellationToken.None));
                await Assert.ThrowsAsync<ArgumentException>(() => OwnerRecoveryCommand.ResetPasswordAsync(database, owner, "too short", CancellationToken.None));
                await OwnerRecoveryCommand.ResetPinAsync(database, owner, "8642", CancellationToken.None);
                await OwnerRecoveryCommand.ResetPasswordAsync(database, owner, NewPassword, CancellationToken.None);
                var log = await database.SecurityEvents.AsNoTracking().Where(entry => entry.Detail == OwnerRecoveryCommand.Detail).ToListAsync();
                Assert.Equal(["password_reset", "pin_reset"], log.Select(entry => entry.Kind).Order());
                Assert.All(log, entry => Assert.Equal(ownerId, entry.UserId));
            }

            using var after = new TarvenServerFactory(directory);
            using var restarted = after.CreateClient();
            using (var refused = await restarted.PostAsJsonAsync("/api/v1/auth/login", new LoginRequest("lucas", OldPassword, "Old password"), ApiTestClient.JsonOptions))
                Assert.Equal(HttpStatusCode.Unauthorized, refused.StatusCode);
            using var login = await restarted.PostAsJsonAsync("/api/v1/auth/login", new LoginRequest("lucas", NewPassword, "New password"), ApiTestClient.JsonOptions);
            login.EnsureSuccessStatusCode();
            var device = await ApiTestClient.ReadAsync<AuthenticationResponse>(login);
            using var oldPin = ApiTestClient.Authorized(HttpMethod.Post, $"/api/v1/profiles/{ownerId}/unlock", device.Token, new UnlockProfileRequest(ApiTestClient.TestPin));
            using (var wrong = await restarted.SendAsync(oldPin)) Assert.False(wrong.IsSuccessStatusCode);
            using var newPin = ApiTestClient.Authorized(HttpMethod.Post, $"/api/v1/profiles/{ownerId}/unlock", device.Token, new UnlockProfileRequest("8642"));
            using var unlocked = await restarted.SendAsync(newPin);
            unlocked.EnsureSuccessStatusCode();
            var profile = await ApiTestClient.ReadAsync<ProfileSessionResponse>(unlocked);
            // Server management asks for the same new password.
            using var management = ApiTestClient.Authorized(HttpMethod.Post, "/api/v1/management/unlock", profile.Token, new UnlockManagementRequest(NewPassword));
            using var managed = await restarted.SendAsync(management);
            managed.EnsureSuccessStatusCode();
        }
        finally
        {
            if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public async Task AServerWithSeveralOwnersNeedsANameAndAnEmptyFolderIsRefused()
    {
        var directory = TestPaths.CreateDataDirectory();
        try
        {
            Assert.Equal(1, await RunAsync("reset-password", directory));
            using (var server = new TarvenServerFactory(directory))
            {
                using var client = server.CreateClient();
                await ApiTestClient.SetupOwnerAsync(client);
            }
            await using var database = Open(directory);
            database.Users.Add(new ServerUser
            {
                Id = Guid.NewGuid(),
                Username = "sam",
                NormalizedUsername = "SAM",
                PasswordHash = "",
                Role = UserRole.Owner,
                CreatedAt = DateTimeOffset.UtcNow,
                DisplayName = "Sam",
            });
            await database.SaveChangesAsync();
            var several = await Assert.ThrowsAsync<ArgumentException>(() => OwnerRecoveryCommand.FindOwnerAsync(database, null, CancellationToken.None));
            Assert.Contains("lucas, sam", several.Message);
            Assert.Equal("sam", (await OwnerRecoveryCommand.FindOwnerAsync(database, "Sam", CancellationToken.None)).Username);
            await Assert.ThrowsAsync<ArgumentException>(() => OwnerRecoveryCommand.FindOwnerAsync(database, "nobody", CancellationToken.None));
        }
        finally
        {
            if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public void TheCommandIsListed()
    {
        var line = ServerCommandLine.Parse(["owner", "reset-pin", "--name", "lucas"]);
        Assert.Equal("owner", line.Command);
        Assert.Equal("reset-pin", line.Action);
        Assert.Equal("lucas", line.Option("--name"));
        Assert.Contains("owner <reset-pin|reset-password|help>", ServerCommandLine.UsageText);
    }

    private static Task<int> RunAsync(string action, string directory)
    {
        string[] arguments = ["owner", action, "--data-dir", directory];
        return OwnerRecoveryCommand.RunAsync(ServerCommandLine.Parse(arguments),
            ServerRuntimeOptions.Resolve(new ConfigurationBuilder().Build(), arguments), CancellationToken.None);
    }

    private static TarvenDbContext Open(string directory) => new(new DbContextOptionsBuilder<TarvenDbContext>()
        .UseSqlite(SqliteConnections.ConnectionString(LegacyNames.DatabasePath(directory))).Options);
}
