using System.Net;
using System.Text.Json;
using Tarven.Contracts;
using Tarven.Linux.Core;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Connection;
using Tarven.Linux.Core.Flow;
using Tarven.Linux.Views;
using Avalonia.Headless.XUnit;
using Xunit;

namespace Tarven.Linux.Tests;

/// <summary>
/// When the server ends a profile, the app goes back to "Who's watching?", opens a profile without
/// a PIN again by itself, and never takes a late refusal of the old profile for a removed device.
/// </summary>
public sealed class ProfileExpiryTests
{
    private static readonly Guid ChildId = Guid.Parse("22222222-0000-4000-8000-000000000002");
    private static readonly UserSummary Child = new(ChildId, "Mia", UserRole.User, DateTimeOffset.UtcNow);
    private static readonly UserSummary Owner = new(FakeLibrary.OwnerId, "Lucas", UserRole.Owner, DateTimeOffset.UtcNow);

    private static string Json<T>(T value) => JsonSerializer.Serialize(value, TarvenJson.Options);

    private static ProfileSession Session(UserSummary user, string token) => new(user, Guid.NewGuid(), token, DateTimeOffset.UtcNow.AddHours(12));

    private static (MainWindow Window, FakeServer Server, MemoryCredentialStore Keyring) Open(UserSummary user, bool childHasPin = false, bool child = true)
    {
        var server = FakeLibrary.Create(pictures: false);
        // The first profile list is the owner's (with a PIN) as on any start; later lists hold the child.
        if (child) server.Answer("GET", "/api/v1/profiles", $$"""
                {"formatVersion":2,"minimumClientVersion":"1.0","managementSetupRequired":false,"profiles":[
                  {"id":"{{ChildId}}","name":"Mia","role":"user","needsPinSetup":false,"pinProtectionEnabled":{{(childHasPin ? "true" : "false")}}}]}
                """);
        server.Answer("POST", $"/api/v1/profiles/{ChildId}/unlock",
            Json(new ProfileSessionResponse(Child, Guid.NewGuid(), "synthetic-reopened-profile-token-000000001", DateTimeOffset.UtcNow.AddHours(12))));
        var keyring = new MemoryCredentialStore
        {
            Server = new StoredServer(FakeServer.ServerId, "Living Room Server", new Uri("https://192.168.1.20:43111"), FakeServer.Fingerprint,
                "device-token-synthetic-0000000000000000000001", Guid.NewGuid(), DateTimeOffset.UtcNow.AddDays(30)),
        };
        var window = TestWindows.Show(AppServices.ForTests(transport: server, credentials: keyring));
        FakeLibrary.Pump(() => window.Flow.Screen == AppScreen.ProfilePicker);
        window.Session.OpenProfile(Session(user, "synthetic-first-profile-token-00000000000001"));
        FakeLibrary.Pump(() => window.Session.Library?.Home is not null);
        return (window, server, keyring);
    }

    [AvaloniaFact]
    public void ALateRefusalOfTheEndedProfileKeepsThePairing()
    {
        var (window, server, keyring) = Open(Owner);
        window.Session.HandleSessionFailure(new TarvenApiException(401, "profile_session_expired", "The profile session ended."));
        Assert.Null(window.Session.Profile);
        var listsBefore = server.Requests.Count(request => request == "GET /api/v1/profiles");
        // An answer to a request that still carried the old profile arrives after the picker opened.
        window.Session.HandleSessionFailure(new TarvenApiException(401, null, "Unknown or expired credential."));
        FakeLibrary.Pump(() => server.Requests.Count(request => request == "GET /api/v1/profiles") > listsBefore);
        FakeLibrary.Pump(() => false, rounds: 20);
        Assert.Equal(AppScreen.ProfilePicker, window.Flow.Screen);
        Assert.NotNull(window.Session.Server);
        Assert.NotNull(keyring.Server);
        window.Close();
    }

    [AvaloniaFact]
    public void ADeviceTheServerReallyRefusesIsAskedToPairAgain()
    {
        var (window, server, _) = Open(Owner, child: false);
        // The picker's list still works; the device's own check afterwards is refused.
        server.Answer("GET", "/api/v1/profiles", "{}", HttpStatusCode.Unauthorized);
        var listsBefore = server.Requests.Count(request => request == "GET /api/v1/profiles");
        window.Session.HandleSessionFailure(new TarvenApiException(401, "profile_session_expired", "The profile session ended."));
        FakeLibrary.Pump(() => server.Requests.Count(request => request == "GET /api/v1/profiles") > listsBefore);
        window.Session.HandleSessionFailure(new TarvenApiException(401, null, "Unknown or expired credential."));
        FakeLibrary.Pump(() => window.Flow.Screen == AppScreen.Connection);
        Assert.Equal(AppScreen.Connection, window.Flow.Screen);
        window.Close();
    }

    [AvaloniaFact]
    public void AProfileWithoutAPinThatTheServerEndedOpensAgain()
    {
        var (window, server, _) = Open(Child);
        window.Session.HandleSessionFailure(new TarvenApiException(401, "profile_session_expired", "The profile session ended."));
        FakeLibrary.Pump(() => window.Session.Profile is not null);
        Assert.Equal(ChildId, window.Session.Profile?.User.Id);
        Assert.Equal("synthetic-reopened-profile-token-000000001", window.Session.Profile?.Token);
        Assert.Contains($"POST /api/v1/profiles/{ChildId}/unlock", server.Requests);
        window.Close();
    }

    [AvaloniaFact]
    public void AProfileThatSomeoneEndedOnPurposeStaysClosed()
    {
        var (window, server, _) = Open(Child);
        window.Session.HandleSessionFailure(new TarvenApiException(401, "profile_session_revoked", "The profile was closed."));
        FakeLibrary.Pump(() => false, rounds: 60);
        Assert.Null(window.Session.Profile);
        Assert.DoesNotContain($"POST /api/v1/profiles/{ChildId}/unlock", server.Requests);
        window.Close();
    }

    [AvaloniaFact]
    public void AProfileWithAPinWaitsForItsPin()
    {
        var (window, server, _) = Open(Child, childHasPin: true);
        window.Session.HandleSessionFailure(new TarvenApiException(401, "profile_session_expired", "The profile session ended."));
        FakeLibrary.Pump(() => false, rounds: 60);
        Assert.Null(window.Session.Profile);
        Assert.DoesNotContain($"POST /api/v1/profiles/{ChildId}/unlock", server.Requests);
        window.Close();
    }
}
