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
}
