using Microsoft.AspNetCore.Identity;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Tarven.Contracts;
using Tarven.Server.Data;

namespace Tarven.Server.Services;

/// <summary>
/// "I forgot the owner's PIN or the Server Password" on the server computer itself, for a server
/// without a screen (Linux, Docker). Whoever can run this as the server's own user can already
/// read and replace its whole data folder, so it asks for nothing old. It runs only while the
/// server is stopped (it holds the server's lock), changes only the owner's PIN or the Server
/// Password, keeps every paired device, and leaves an entry in the security log.
/// </summary>
public static class OwnerRecoveryCommand
{
    public const string Detail = "On the server computer";

    public static async Task<int> RunAsync(ServerCommandLine commandLine, ServerRuntimeOptions runtime, CancellationToken token)
    {
        if (commandLine.Action is null or "help" || commandLine.HasFlag("--help"))
        {
            PrintUsage();
            return commandLine.Action is null ? 2 : 0;
        }
        if (commandLine.Action is not ("reset-pin" or "reset-password"))
        {
            PrintUsage();
            return 2;
        }
        try
        {
            using var instanceLock = AcquireStopped(runtime.DataDirectory);
            if (!File.Exists(runtime.DatabasePath)) throw new InvalidOperationException("This data folder has no Tarven server yet. Set it up first.");
            var options = new DbContextOptionsBuilder<TarvenDbContext>().UseSqlite(SqliteConnections.ConnectionString(runtime.DatabasePath)).Options;
            await using var database = new TarvenDbContext(options);
            if ((await database.Database.GetPendingMigrationsAsync(token)).Any())
                throw new InvalidOperationException("This server was just updated. Start it once, stop it again, then repeat this command.");
            var owner = await FindOwnerAsync(database, commandLine.Option("--name"), token);
            Console.WriteLine($"Owner profile: {owner.DisplayName ?? owner.Username} (signs in as {owner.Username})");
            if (commandLine.Action == "reset-pin")
            {
                var pin = ReadTwice(commandLine, "New viewing PIN (4–8 digits): ", "Enter the new PIN again: ");
                if (!ProfileService.IsPin(pin)) throw new ArgumentException("Use a PIN with 4 to 8 digits.");
                await ResetPinAsync(database, owner, pin, token);
                Console.WriteLine("The owner's PIN was replaced. Paired devices stay signed in; open the owner profile with the new PIN.");
            }
            else
            {
                var password = ReadTwice(commandLine, "New Server Password (at least 12 characters): ", "Enter the new Server Password again: ");
                if (password.Length is < 12 or > 1024) throw new ArgumentException("The Server Password must contain at least 12 characters.");
                await ResetPasswordAsync(database, owner, password, token);
                Console.WriteLine("The Server Password was replaced. Paired devices stay signed in; use the new password the next time one asks.");
            }
            return 0;
        }
        catch (Exception exception) when (exception is InvalidOperationException or ArgumentException or IOException
            or UnauthorizedAccessException or SqliteException)
        {
            Console.Error.WriteLine(exception.Message);
            return 1;
        }
    }

    public static async Task ResetPinAsync(TarvenDbContext database, ServerUser owner, string pin, CancellationToken token)
    {
        if (!ProfileService.IsPin(pin)) throw new ArgumentException("Use a PIN with 4 to 8 digits.");
        owner.PinHash = Hasher.HashPassword(owner, pin);
        owner.PinProtectionEnabled = true;
        Record(database, "pin_reset", owner);
        await database.SaveChangesAsync(token);
    }

    public static async Task ResetPasswordAsync(TarvenDbContext database, ServerUser owner, string password, CancellationToken token)
    {
        if (password.Length is < 12 or > 1024) throw new ArgumentException("The Server Password must contain at least 12 characters.");
        var hash = Hasher.HashPassword(owner, password);
        // The owner signs in with it, and server management asks for it; both were set together.
        owner.PasswordHash = hash;
        if (await database.AdministrationCredentials.SingleOrDefaultAsync(token) is { } credential) credential.PasswordHash = hash;
        else database.AdministrationCredentials.Add(new ServerAdministrationCredential { PasswordHash = hash });
        Record(database, "password_reset", owner);
        await database.SaveChangesAsync(token);
    }

    public static async Task<ServerUser> FindOwnerAsync(TarvenDbContext database, string? name, CancellationToken token)
    {
        var owners = await database.Users.Where(user => user.Role == UserRole.Owner && user.IsEnabled).ToListAsync(token);
        if (!string.IsNullOrWhiteSpace(name))
        {
            var wanted = name.Trim();
            return owners.SingleOrDefault(user => string.Equals(user.Username, wanted, StringComparison.OrdinalIgnoreCase)
                    || string.Equals(user.DisplayName, wanted, StringComparison.OrdinalIgnoreCase))
                ?? throw new ArgumentException($"No owner profile is called {wanted}.");
        }
        return owners.Count switch
        {
            1 => owners[0],
            0 => throw new InvalidOperationException("This server has no owner yet. Set it up first."),
            _ => throw new ArgumentException("This server has several owners. Name one with --name: "
                + string.Join(", ", owners.Select(user => user.Username).Order(StringComparer.OrdinalIgnoreCase))),
        };
    }

    private static readonly PasswordHasher<ServerUser> Hasher = new(Microsoft.Extensions.Options.Options.Create(
        new PasswordHasherOptions { CompatibilityMode = PasswordHasherCompatibilityMode.IdentityV3, IterationCount = 210_000 }));

    private static void Record(TarvenDbContext database, string kind, ServerUser owner) =>
        database.SecurityEvents.Add(new SecurityEvent
        {
            Id = Guid.NewGuid(),
            At = DateTimeOffset.UtcNow,
            Kind = kind,
            Outcome = SecurityLog.Changed,
            UserId = owner.Id,
            UserName = owner.DisplayName ?? owner.Username,
            DeviceName = Environment.MachineName.Length <= 128 ? Environment.MachineName : Environment.MachineName[..128],
            Detail = Detail,
        });

    private static ServerInstanceLock AcquireStopped(string dataDirectory)
    {
        try { return ServerInstanceLock.Acquire(dataDirectory); }
        catch (InvalidOperationException)
        {
            throw new InvalidOperationException("Tarven Server is running. Stop it first (on Linux: sudo tarven reset-pin does that for you).");
        }
    }

    private static string ReadTwice(ServerCommandLine commandLine, string first, string again)
    {
        var value = commandLine.ReadSecret(first);
        var confirmation = commandLine.ReadSecret(again);
        if (value != confirmation) throw new ArgumentException("The two entries don't match. Nothing was changed.");
        return value;
    }

    private static void PrintUsage()
    {
        Console.WriteLine("Tarven owner recovery (on the server computer, while the server is stopped):");
        Console.WriteLine("  owner reset-pin [--name OWNER] [--data-dir PATH]        Set a new viewing PIN for the owner");
        Console.WriteLine("  owner reset-password [--name OWNER] [--data-dir PATH]   Set a new Server Password");
        Console.WriteLine("  Each asks for the new value twice. Paired devices stay signed in.");
    }
}
