using System.Net;
using System.Net.Http.Json;
using Tarven.Contracts;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>Sidebar and Home choices that follow a profile to every app ("profile-preferences-v1").</summary>
public sealed class ProfilePreferenceTests
{
    [Fact]
    public async Task EachProfileKeepsItsOwnChoicesAndAWriteChangesOnlyTheFieldsItNames()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        var empty = await ReadAsync<ProfilePreferencesResponse>(await SendAsync(client, owner.Token, HttpMethod.Get, "/api/v1/profile/preferences"));
        Assert.Null(empty.UpdatedAt);
        Assert.Null(empty.Preferences.SidebarHidden);

        var first = await ReadAsync<ProfilePreferencesResponse>(await SendAsync(client, owner.Token, HttpMethod.Put, "/api/v1/profile/preferences",
            new ProfilePreferences(SidebarHidden: ["history", "statistics"], StartScreen: "series")));
        Assert.NotNull(first.UpdatedAt);
        var second = await ReadAsync<ProfilePreferencesResponse>(await SendAsync(client, owner.Token, HttpMethod.Put, "/api/v1/profile/preferences",
            new ProfilePreferences(ContinueWatchingMonths: 3)));
        Assert.Equal(["history", "statistics"], second.Preferences.SidebarHidden);
        Assert.Equal("series", second.Preferences.StartScreen);
        Assert.Equal(3, second.Preferences.ContinueWatchingMonths);

        // Another profile reads only its own choices.
        var sam = await ReadAsync<UserSummary>(await SendAsync(client, owner.Token, HttpMethod.Post, "/api/v1/users", new CreateUserRequest("Sam", null, UserRole.User, ApiTestClient.TestPin)));
        using var login = await client.PostAsJsonAsync("/api/v1/auth/login", new LoginRequest("lucas", "correct horse battery staple", "Second device"), ApiTestClient.JsonOptions);
        login.EnsureSuccessStatusCode();
        var device = await ApiTestClient.ReadAsync<AuthenticationResponse>(login);
        var viewer = await ApiTestClient.UnlockDeviceAsync(client, device, sam.Id);
        var other = await ReadAsync<ProfilePreferencesResponse>(await SendAsync(client, viewer.Token, HttpMethod.Get, "/api/v1/profile/preferences"));
        Assert.Null(other.Preferences.SidebarHidden);
    }

    [Fact]
    public async Task UnknownValuesAndHugeListsAreRefused()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        foreach (var bad in new[]
                 {
                     new ProfilePreferences(SidebarHidden: ["history", "history"]),
                     new ProfilePreferences(SidebarOrder: ["no spaces"]),
                     new ProfilePreferences(HomeRowOrder: [.. Enumerable.Range(0, 41).Select(index => $"row{index}")]),
                     new ProfilePreferences(ContinueWatchingMonths: 2),
                 })
        {
            using var response = await SendAsync(client, owner.Token, HttpMethod.Put, "/api/v1/profile/preferences", bad);
            Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        }
        using var anonymous = await client.GetAsync("/api/v1/profile/preferences");
        Assert.Equal(HttpStatusCode.Unauthorized, anonymous.StatusCode);
    }

    [Fact]
    public void AMergeKeepsWhatTheChangeLeavesOut()
    {
        var stored = new ProfilePreferences(SidebarHidden: ["history"], ShowWatchedInRows: false);
        var merged = ProfilePreferenceService.Merge(stored, new ProfilePreferences(StartScreen: "home"));
        Assert.Equal(["history"], merged.SidebarHidden);
        Assert.False(merged.ShowWatchedInRows);
        Assert.Equal("home", merged.StartScreen);
    }

    private static async Task<HttpResponseMessage> SendAsync(HttpClient client, string token, HttpMethod method, string path, object? body = null)
    {
        using var request = ApiTestClient.Authorized(method, path, token, body);
        return await ApiTestClient.SendAsync(client, request);
    }

    private static async Task<T> ReadAsync<T>(HttpResponseMessage response)
    {
        using (response)
        {
            response.EnsureSuccessStatusCode();
            return await ApiTestClient.ReadAsync<T>(response);
        }
    }
}
