using Tarven.Server.Data;
using Tarven.Server.Services;
using Microsoft.Data.Sqlite;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Tarven.Server.Tests;

public sealed class DatabaseBackupTests
{
    [Fact]
    public void ABackupHourMakesTheAutomaticBackupDueOnceADayFromThatHour()
    {
        var settings = new ServerHostSettings(2, "Test", false, 8443, BackupIntervalHours: 6, BackupHour: 3);
        var local = TimeZoneInfo.Local;
        DateTimeOffset At(int day, int hour, int minute = 0)
        {
            var time = new DateTime(2026, 11, day, hour, minute, 0, DateTimeKind.Unspecified);
            return new DateTimeOffset(time, local.GetUtcOffset(time));
        }

        // Before 3:00 the backup of the night before still counts, however short the interval.
        Assert.False(DatabaseBackupService.DailyBackupDue(At(10, 3, 5), At(11, 2, 59), settings));
        // From 3:00 on a new one is due, and once it ran, not again that day.
        Assert.True(DatabaseBackupService.DailyBackupDue(At(10, 3, 5), At(11, 3, 0), settings));
        Assert.False(DatabaseBackupService.DailyBackupDue(At(11, 3, 1), At(11, 23, 0), settings));
        // A backup that waited while someone watched runs later that day.
        Assert.True(DatabaseBackupService.DailyBackupDue(At(10, 3, 5), At(11, 21, 30), settings));

        // Any Time (-1) keeps the interval.
        var anyTime = settings with { BackupHour = -1 };
        Assert.False(DatabaseBackupService.DailyBackupDue(At(11, 1, 0), At(11, 6, 59), anyTime));
        Assert.True(DatabaseBackupService.DailyBackupDue(At(11, 1, 0), At(11, 7, 0), anyTime));
    }

    [Theory]
    [InlineData(-2)]
    [InlineData(24)]
    public void ABackupHourOutsideTheDayIsRefused(int hour)
    {
        var settings = new ServerHostSettings(2, "Test", false, 8443, BackupHour: hour);
        Assert.Throws<AccountException>(() => ServerConfigurationStore.Validate(settings));
    }

    [Fact]
    public async Task RestoreCommandRequiresConfirmationAndAnAvailableServerLock()
    {
        var dataDirectory = TestPaths.CreateDataDirectory();
        Directory.CreateDirectory(dataDirectory);
        var sourcePath = Path.Combine(dataDirectory, "candidate-backup.db");
        var arguments = new[]
        {
            "database",
            "restore",
            "--from",
            sourcePath,
            "--data-dir",
            dataDirectory,
        };

        try
        {
            var runtime = ServerRuntimeOptions.Resolve(
                new ConfigurationBuilder().Build(),
                arguments);
            var unconfirmed = await DatabaseCommandClient.RunAsync(
                ServerCommandLine.Parse(arguments),
                runtime,
                CancellationToken.None);
            Assert.Equal(2, unconfirmed);

            await File.WriteAllTextAsync(sourcePath, "not a valid database");
            using (ServerInstanceLock.Acquire(dataDirectory))
            {
                string[] confirmedArguments = [.. arguments, "--confirm"];
                var serverRunning = await DatabaseCommandClient.RunAsync(
                    ServerCommandLine.Parse(confirmedArguments),
                    runtime,
                    CancellationToken.None);
                Assert.Equal(1, serverRunning);
            }

            Assert.False(File.Exists(Path.Combine(dataDirectory, ".database-restore.pending")));
        }
        finally
        {
            if (Directory.Exists(dataDirectory))
            {
                Directory.Delete(dataDirectory, recursive: true);
            }
        }
    }

    [Fact]
    public async Task ScheduledBackupsKeepSevenDailyAndFourWeeklySnapshots()
    {
        var dataDirectory = TestPaths.CreateDataDirectory();
        Directory.CreateDirectory(dataDirectory);
        var databasePath = Path.Combine(dataDirectory, "tarven.db");
        var options = new DbContextOptionsBuilder<TarvenDbContext>()
            .UseSqlite($"Data Source={databasePath}")
            .Options;

        try
        {
            await using (var database = new TarvenDbContext(options))
            {
                await database.Database.MigrateAsync();
                await database.Database.ExecuteSqlRawAsync("PRAGMA journal_mode=WAL;");
            }

            var runtime = ServerRuntimeOptions.Resolve(
                new ConfigurationBuilder().Build(),
                ["--data-dir", dataDirectory]);
            var backups = new DatabaseBackupService(runtime);
            var now = DateTimeOffset.UtcNow;
            Assert.NotNull(await backups.CreateScheduledBackupIfDueAsync(now, CancellationToken.None));
            Assert.Null(await backups.CreateScheduledBackupIfDueAsync(
                now.AddMinutes(10),
                CancellationToken.None));

            for (var index = 0; index < 8; index += 1)
            {
                var path = await backups.CreateBackupAsync(
                    DatabaseBackupKind.Daily,
                    CancellationToken.None);
                File.SetLastWriteTimeUtc(path, DateTime.UtcNow.AddDays(-index));
                await Task.Delay(2);
            }

            for (var index = 0; index < 5; index += 1)
            {
                var path = await backups.CreateBackupAsync(
                    DatabaseBackupKind.Weekly,
                    CancellationToken.None);
                File.SetLastWriteTimeUtc(path, DateTime.UtcNow.AddDays(-index));
                await Task.Delay(2);
            }

            Assert.Equal(7, Directory.EnumerateFiles(
                backups.BackupDirectory,
                "tarven-database-daily-*.db").Count());
            Assert.Equal(4, Directory.EnumerateFiles(
                backups.BackupDirectory,
                "tarven-database-weekly-*.db").Count());

            if (!OperatingSystem.IsWindows())
            {
                Assert.Equal(
                    UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute,
                    File.GetUnixFileMode(backups.BackupDirectory));
                foreach (var path in Directory.EnumerateFiles(backups.BackupDirectory, "*.db"))
                {
                    Assert.Equal(
                        UnixFileMode.UserRead | UnixFileMode.UserWrite,
                        File.GetUnixFileMode(path));
                }
            }
        }
        finally
        {
            if (Directory.Exists(dataDirectory))
            {
                Directory.Delete(dataDirectory, recursive: true);
            }
        }
    }

    [Fact]
    public async Task BackupIncludesCommittedWalAndInterruptedExplicitRestoreCanResume()
    {
        var dataDirectory = TestPaths.CreateDataDirectory();
        var databasePath = Path.Combine(dataDirectory, "tarven.db");
        var runtime = ServerRuntimeOptions.Resolve(
            new ConfigurationBuilder().Build(),
            ["--data-dir", dataDirectory]);
        string backupPath;
        SyncChangeService.HistoryState originalHistory;

        try
        {
            using (var factory = new TarvenServerFactory(dataDirectory))
            using (var client = factory.CreateClient())
            {
                _ = await ApiTestClient.SetupOwnerAsync(client);
                await using (var connection = new SqliteConnection(new SqliteConnectionStringBuilder
                {
                    DataSource = databasePath,
                    Mode = SqliteOpenMode.ReadWrite,
                    Cache = SqliteCacheMode.Shared,
                    Pooling = false,
                }.ToString()))
                {
                    await connection.OpenAsync();
                    await using var update = connection.CreateCommand();
                    update.CommandText = "PRAGMA wal_autocheckpoint=0; UPDATE Users SET Username='wal-snapshot-marker';";
                    await update.ExecuteNonQueryAsync();
                    Assert.True(File.Exists(databasePath + "-wal"));
                    Assert.True(new FileInfo(databasePath + "-wal").Length > 0);
                }

                var backups = factory.Services.GetRequiredService<DatabaseBackupService>();
                backupPath = await backups.CreateBackupAsync(
                    DatabaseBackupKind.Manual,
                    CancellationToken.None);
                var verification = await backups.VerifyAsync(backupPath, CancellationToken.None);
                Assert.True(verification.IsValid, verification.Message);
                Assert.Equal("wal-snapshot-marker", await ReadUsernameAsync(backupPath));
                originalHistory = await ReadHistoryAsync(databasePath);
            }

            var backupService = new DatabaseBackupService(runtime);
            using (ServerInstanceLock.Acquire(dataDirectory))
            {
                await SetUsernameAsync(databasePath, "changed-after-backup");
                await backupService.RestoreAsync(backupPath, CancellationToken.None);
            }

            Assert.Equal("wal-snapshot-marker", await ReadUsernameAsync(databasePath));
            var firstRestoreHistory = await AssertHistoryResetAsync(databasePath, originalHistory);
            Assert.Single(Directory.EnumerateFiles(
                Path.Combine(dataDirectory, "Backups"),
                "tarven-database-pre-restore-*.db"));

            var restoreStagePath = Path.Combine(dataDirectory, ".database-restore.pending.db");
            var restoreMarkerPath = Path.Combine(dataDirectory, ".database-restore.pending");
            await SetUsernameAsync(databasePath, "changed-before-interrupted-restore");
            File.Copy(backupPath, restoreStagePath);
            await File.WriteAllTextAsync(restoreMarkerPath, "restore-pending-v1");
            using (ServerInstanceLock.Acquire(dataDirectory))
            {
                await backupService.RecoverPendingRestoreAsync(CancellationToken.None);
            }

            Assert.False(File.Exists(restoreStagePath));
            Assert.False(File.Exists(restoreMarkerPath));
            var restored = await backupService.VerifyAsync(databasePath, CancellationToken.None);
            Assert.True(restored.IsValid, restored.Message);
            Assert.Equal("wal-snapshot-marker", await ReadUsernameAsync(databasePath));
            var recoveredHistory = await AssertHistoryResetAsync(databasePath, originalHistory);
            Assert.NotEqual(firstRestoreHistory.Generation, recoveredHistory.Generation);

            var invalidBackup = Path.Combine(dataDirectory, "not-a-database.db");
            await File.WriteAllTextAsync(invalidBackup, "not sqlite");
            var invalidResult = await backupService.VerifyAsync(invalidBackup, CancellationToken.None);
            Assert.False(invalidResult.IsValid);
            using (ServerInstanceLock.Acquire(dataDirectory))
            {
                await Assert.ThrowsAsync<InvalidOperationException>(async () =>
                    await backupService.RestoreAsync(invalidBackup, CancellationToken.None));
            }

            Assert.Equal("wal-snapshot-marker", await ReadUsernameAsync(databasePath));
        }
        finally
        {
            if (Directory.Exists(dataDirectory))
            {
                Directory.Delete(dataDirectory, recursive: true);
            }
        }
    }

    private static async Task<SyncChangeService.HistoryState> ReadHistoryAsync(string databasePath)
    {
        await using var database = new TarvenDbContext(new DbContextOptionsBuilder<TarvenDbContext>()
            .UseSqlite($"Data Source={databasePath};Pooling=False").Options);
        return await new SyncChangeService(database, new DatabaseChangeSignal()).HistoryAsync(CancellationToken.None);
    }

    private static async Task<SyncChangeService.HistoryState> AssertHistoryResetAsync(
        string databasePath, SyncChangeService.HistoryState original)
    {
        await using var database = new TarvenDbContext(new DbContextOptionsBuilder<TarvenDbContext>()
            .UseSqlite($"Data Source={databasePath};Pooling=False").Options);
        var changes = new SyncChangeService(database, new DatabaseChangeSignal());
        var restored = await changes.HistoryAsync(CancellationToken.None);
        Assert.NotEqual(original.Generation, restored.Generation);
        var owner = await database.Users.SingleAsync();
        Assert.True((await changes.ChangesAsync(owner.Id, true, original.HighWater, 0,
            original.Generation, CancellationToken.None)).ResetRequired);
        return restored;
    }

    private static async Task<string> ReadUsernameAsync(string databasePath)
    {
        await using var connection = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = databasePath,
            Mode = SqliteOpenMode.ReadOnly,
            Pooling = false,
        }.ToString());
        await connection.OpenAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = "SELECT Username FROM Users LIMIT 1;";
        return (string?)await command.ExecuteScalarAsync()
            ?? throw new InvalidOperationException("The synthetic database had no user.");
    }

    private static async Task SetUsernameAsync(string databasePath, string username)
    {
        await using var connection = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = databasePath,
            Mode = SqliteOpenMode.ReadWrite,
            Pooling = false,
        }.ToString());
        await connection.OpenAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = "UPDATE Users SET Username=$username;";
        command.Parameters.AddWithValue("$username", username);
        await command.ExecuteNonQueryAsync();
    }

    [Fact]
    public async Task ScheduledBackupDefersWhenServerIsBusy()
    {
        var dataDirectory = TestPaths.CreateDataDirectory();
        Directory.CreateDirectory(dataDirectory);
        var databasePath = Path.Combine(dataDirectory, "tarven.db");
        var options = new DbContextOptionsBuilder<TarvenDbContext>()
            .UseSqlite($"Data Source={databasePath}")
            .Options;

        try
        {
            await using (var database = new TarvenDbContext(options))
            {
                await database.Database.MigrateAsync();
                await database.Database.ExecuteSqlRawAsync("PRAGMA journal_mode=WAL;");
            }

            var runtime = ServerRuntimeOptions.Resolve(
                new ConfigurationBuilder().Build(),
                ["--data-dir", dataDirectory]);

            // When isBusy reports true, backup is deferred (returns null and creates no file)
            var busyBackups = new DatabaseBackupService(
                runtime,
                configuration: null,
                activeStreams: null,
                liveConversions: null,
                isBusy: () => true);

            var now = DateTimeOffset.UtcNow;
            var result = await busyBackups.CreateScheduledBackupIfDueAsync(now, CancellationToken.None);
            Assert.Null(result);
            Assert.Empty(busyBackups.ListBackups());

            // When isBusy reports false, backup runs
            var idleBackups = new DatabaseBackupService(
                runtime,
                configuration: null,
                activeStreams: null,
                liveConversions: null,
                isBusy: () => false);

            var idleResult = await idleBackups.CreateScheduledBackupIfDueAsync(now, CancellationToken.None);
            Assert.NotNull(idleResult);
            Assert.NotEmpty(idleBackups.ListBackups());
        }
        finally
        {
            if (Directory.Exists(dataDirectory))
            {
                Directory.Delete(dataDirectory, recursive: true);
            }
        }
    }

    [Fact]
    public async Task ScheduledBackupDuplicatesDailyToWeeklyWhenBothDue()
    {
        var dataDirectory = TestPaths.CreateDataDirectory();
        Directory.CreateDirectory(dataDirectory);
        var databasePath = Path.Combine(dataDirectory, "tarven.db");
        var options = new DbContextOptionsBuilder<TarvenDbContext>()
            .UseSqlite($"Data Source={databasePath}")
            .Options;

        try
        {
            await using (var database = new TarvenDbContext(options))
            {
                await database.Database.MigrateAsync();
                await database.Database.ExecuteSqlRawAsync("PRAGMA journal_mode=WAL;");
            }

            var runtime = ServerRuntimeOptions.Resolve(
                new ConfigurationBuilder().Build(),
                ["--data-dir", dataDirectory]);

            var backups = new DatabaseBackupService(runtime);
            var now = DateTimeOffset.UtcNow;

            // Initially both daily and weekly are due; this creates daily and duplicates to weekly
            var latestPath = await backups.CreateScheduledBackupIfDueAsync(now, CancellationToken.None);
            Assert.NotNull(latestPath);

            var allBackups = backups.ListBackups();
            var daily = allBackups.SingleOrDefault(b => b.Kind == DatabaseBackupKind.Daily);
            var weekly = allBackups.SingleOrDefault(b => b.Kind == DatabaseBackupKind.Weekly);

            Assert.NotNull(daily);
            Assert.NotNull(weekly);
            Assert.True(File.Exists(daily.Path));
            Assert.True(File.Exists(weekly.Path));
            Assert.Equal(new FileInfo(daily.Path).Length, new FileInfo(weekly.Path).Length);
        }
        finally
        {
            if (Directory.Exists(dataDirectory))
            {
                Directory.Delete(dataDirectory, recursive: true);
            }
        }
    }

    [Fact]
    public void NextScheduledBackupComputesDailyHourIntervalAndDisabledSchedules()
    {
        var local = TimeZoneInfo.Local;
        DateTimeOffset At(int day, int hour, int minute = 0)
        {
            var time = new DateTime(2026, 12, day, hour, minute, 0, DateTimeKind.Unspecified);
            return new DateTimeOffset(time, local.GetUtcOffset(time));
        }

        var disabled = new ServerHostSettings(2, "Test", false, 8443, AutomaticBackupsEnabled: false);
        Assert.Null(DatabaseBackupService.NextScheduledBackupAt(At(13, 10), At(13, 3), disabled));

        var fixedHour = new ServerHostSettings(2, "Test", false, 8443, BackupIntervalHours: 6, BackupHour: 3);
        // Ran today at 03:05 -> next is tomorrow at 03:00.
        Assert.Equal(At(14, 3, 0), DatabaseBackupService.NextScheduledBackupAt(At(13, 15, 0), At(13, 3, 5), fixedHour));
        // Yesterday's ran at 03:05, now is 01:00 today -> next is today at 03:00.
        Assert.Equal(At(13, 3, 0), DatabaseBackupService.NextScheduledBackupAt(At(13, 1, 0), At(12, 3, 5), fixedHour));
        // Overdue (yesterday ran, now is 10:00 today) -> due now.
        Assert.Equal(At(13, 10, 0), DatabaseBackupService.NextScheduledBackupAt(At(13, 10, 0), At(12, 3, 5), fixedHour));

        var interval = new ServerHostSettings(2, "Test", false, 8443, BackupIntervalHours: 6, BackupHour: -1);
        Assert.Equal(At(13, 9, 0), DatabaseBackupService.NextScheduledBackupAt(At(13, 5, 0), At(13, 3, 0), interval));
    }

    [Fact]
    public async Task StageAndRecoverLocalDatabaseBackupRestoresPriorStateAndSavesPreRestoreCopy()
    {
        var dataDirectory = TestPaths.CreateDataDirectory();
        Directory.CreateDirectory(dataDirectory);
        var databasePath = Path.Combine(dataDirectory, "tarven.db");
        var options = new DbContextOptionsBuilder<TarvenDbContext>()
            .UseSqlite($"Data Source={databasePath};Pooling=False")
            .Options;

        try
        {
            var ownerId = Guid.NewGuid();
            var sessionId = Guid.NewGuid();
            await using (var database = new TarvenDbContext(options))
            {
                await database.Database.MigrateAsync();
                var owner = new ServerUser
                {
                    Id = ownerId,
                    Username = "owner",
                    NormalizedUsername = "OWNER",
                    PasswordHash = "synthetic-hash",
                    Role = Tarven.Contracts.UserRole.Owner,
                    CreatedAt = DateTimeOffset.UtcNow,
                };
                database.Users.Add(owner);
                database.DeviceSessions.Add(new DeviceSession
                {
                    Id = sessionId,
                    User = owner,
                    UserId = ownerId,
                    DeviceName = "Synthetic Mac",
                    TokenHash = new string('b', 64),
                    CreatedAt = DateTimeOffset.UtcNow,
                    LastSeenAt = DateTimeOffset.UtcNow,
                    ExpiresAt = DateTimeOffset.UtcNow.AddDays(30),
                });
                database.LibraryRoots.Add(new LibraryRoot
                {
                    Id = Guid.NewGuid(),
                    Name = "Before Restore",
                    Path = "/synthetic/before",
                    NormalizedPath = "/SYNTHETIC/BEFORE",
                    CreatedAt = DateTimeOffset.UtcNow,
                });
                await database.SaveChangesAsync();
            }

            var runtime = ServerRuntimeOptions.Resolve(new ConfigurationBuilder().Build(), ["--data-dir", dataDirectory]);
            var backups = new DatabaseBackupService(runtime);
            var backupPath = await backups.CreateBackupAsync(DatabaseBackupKind.Daily, CancellationToken.None);

            // Mutate active database after the backup.
            await using (var database = new TarvenDbContext(options))
            {
                var root = await database.LibraryRoots.SingleAsync();
                root.Name = "After Mutation";
                await database.SaveChangesAsync();
            }

            // Stage restore -> creates PreRestore backup and leaves marker for next startup.
            await backups.StageRestoreAsync(backupPath, CancellationToken.None);
            Assert.True(File.Exists(Path.Combine(dataDirectory, ".database-restore.pending")));
            Assert.Contains(backups.ListBackups(), file => file.Kind == DatabaseBackupKind.PreRestore);

            // Simulate server startup activation (Program.cs RecoverPendingRestoreAsync).
            await backups.RecoverPendingRestoreAsync(CancellationToken.None);
            Assert.False(File.Exists(Path.Combine(dataDirectory, ".database-restore.pending")));

            await using (var database = new TarvenDbContext(options))
            {
                Assert.Equal("Before Restore", (await database.LibraryRoots.SingleAsync()).Name);
                Assert.NotNull((await database.DeviceSessions.SingleAsync()).RevokedAt);
            }
        }
        finally
        {
            SqliteConnection.ClearAllPools();
            if (Directory.Exists(dataDirectory))
            {
                Directory.Delete(dataDirectory, recursive: true);
            }
        }
    }

    [Fact]
    public async Task BackupsEndpointReturnsLegacyArrayAndDetailsOverviewAndGuardsLocalRestore()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);

        using var createReq = ApiTestClient.Authorized(HttpMethod.Post, "/api/v1/server/backups/database", owner.Token);
        using var createResp = await ApiTestClient.SendAsync(client, createReq);
        createResp.EnsureSuccessStatusCode();

        // Default GET /backups keeps legacy JSON array for existing clients.
        using var legacyReq = ApiTestClient.Authorized(HttpMethod.Get, "/api/v1/server/backups", owner.Token);
        using var legacyResp = await ApiTestClient.SendAsync(client, legacyReq);
        legacyResp.EnsureSuccessStatusCode();
        var legacyList = await ApiTestClient.ReadAsync<List<Tarven.Contracts.ServerBackupEntry>>(legacyResp);
        var created = Assert.Single(legacyList, entry => entry.Kind == "manual");

        // GET /backups?details=true returns full status, next scheduled time, and backup list.
        using var detailsReq = ApiTestClient.Authorized(HttpMethod.Get, "/api/v1/server/backups?details=true", owner.Token);
        using var detailsResp = await ApiTestClient.SendAsync(client, detailsReq);
        detailsResp.EnsureSuccessStatusCode();
        var overview = await ApiTestClient.ReadAsync<Tarven.Contracts.ServerBackupsOverview>(detailsResp);
        Assert.True(overview.AutomaticEnabled);
        Assert.False(overview.LastAttemptFailed);
        Assert.NotNull(overview.LastSucceededAt);
        Assert.NotNull(overview.NextScheduledAt);
        Assert.True(overview.TotalBytes > 0);
        Assert.Contains(overview.Backups, entry => entry.Name == created.Name);

        // Local restore requires management approval and logs a security change.
        var httpContext = new Microsoft.AspNetCore.Http.DefaultHttpContext();
        httpContext.Request.Method = "POST";
        httpContext.Request.Path = $"/api/v1/server/backups/{created.Name}/restore";
        Assert.True(ServerRequestGuard.RequiresApproval(httpContext.Request));
        Assert.Equal("backup_restored", SecurityChangeClassifier.Classify("POST", httpContext.Request.Path)?.Kind);

        // Without native host / Linux package restart channel, endpoint refuses cleanly without staging.
        using var restoreReq = ApiTestClient.Authorized(HttpMethod.Post, $"/api/v1/server/backups/{created.Name}/restore", owner.Token);
        using var restoreResp = await ApiTestClient.SendAsync(client, restoreReq);
        Assert.Equal(System.Net.HttpStatusCode.Conflict, restoreResp.StatusCode);
    }
}
