using System.Net;
using Tarven.Contracts;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>The languages chosen while setting the server up, where every new app starts.</summary>
public sealed class HouseholdLanguagesTests
{
    [Fact]
    public async Task TheOwnerChoosesThemAndEveryDeviceReadsThem()
    {
        using var factory = new TarvenServerFactory();
        using var client = factory.CreateClient();
        using (var anonymous = await client.GetAsync("/api/v1/household/languages"))
            Assert.Equal(HttpStatusCode.Unauthorized, anonymous.StatusCode);
        var owner = await ApiTestClient.SetupOwnerAsync(client);
        Assert.Equal(new HouseholdLanguages(null, null), await ReadAsync(client, owner.Token));

        using (var save = ApiTestClient.Authorized(HttpMethod.Put, "/api/v1/server/languages", owner.Token, new HouseholdLanguages("DE", "off")))
        using (var saved = await client.SendAsync(save))
        {
            saved.EnsureSuccessStatusCode();
            Assert.Equal(new HouseholdLanguages("de", "off"), await ApiTestClient.ReadAsync<HouseholdLanguages>(saved));
        }
        Assert.Equal(new HouseholdLanguages("de", "off"), await ReadAsync(client, owner.Token));

        using var wrong = ApiTestClient.Authorized(HttpMethod.Put, "/api/v1/server/languages", owner.Token, new HouseholdLanguages("german", null));
        using var refused = await client.SendAsync(wrong);
        Assert.Equal(HttpStatusCode.BadRequest, refused.StatusCode);
    }

    [Fact]
    public void AnOddFileStartsWithTheOriginalSound()
    {
        var directory = TestPaths.CreateDataDirectory();
        Directory.CreateDirectory(directory);
        try
        {
            var runtime = new ServerRuntimeOptions(directory, Path.Combine(directory, "t.db"), "http://127.0.0.1:43110", "T", false, 43111, "", "", null);
            File.WriteAllText(Path.Combine(directory, HouseholdLanguagesStore.FileName), "{\"audio\":\"../../etc\",\"subtitles\":\"fr\"}");
            Assert.Equal(new HouseholdLanguages(null, "fr"), new HouseholdLanguagesStore(runtime).Read());
            File.WriteAllText(Path.Combine(directory, HouseholdLanguagesStore.FileName), "not json");
            Assert.Equal(new HouseholdLanguages(null, null), new HouseholdLanguagesStore(runtime).Read());
        }
        finally { Directory.Delete(directory, recursive: true); }
    }

    private static async Task<HouseholdLanguages> ReadAsync(HttpClient client, string token)
    {
        using var request = ApiTestClient.Authorized(HttpMethod.Get, "/api/v1/household/languages", token);
        using var response = await client.SendAsync(request);
        response.EnsureSuccessStatusCode();
        return await ApiTestClient.ReadAsync<HouseholdLanguages>(response);
    }
}
