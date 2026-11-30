using System.Text.Json;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Library;
using Tarven.Linux.Management;
using Avalonia.Controls;
using Avalonia.Headless.XUnit;
using Xunit;

namespace Tarven.Linux.Tests;

public sealed class PreparedDetailTests
{
    [AvaloniaFact]
    public void FocusingATitlePreparesItsMetadataWithoutOpeningAVideoStream()
    {
        var server = FakeLibrary.Create(pictures: false);
        var main = FakeLibrary.ShowLibrary(server);
        var store = main.Session.Library!;
        var item = store.Catalog.Single(i => i.Id == FakeLibrary.SeriesId);
        var context = new LibraryContext(store, main.Shell!);
        var card = MediaCards.Poster(context, item, 160);
        var window = new Window { Width = 400, Height = 500, Content = card };
        window.Show();
        Assert.True(card.Focus());
        FakeLibrary.Pump(() => store.PreparedDetail(item.Id) is not null);
        Assert.NotNull(store.PreparedDetail(item.Id));
        Assert.NotNull(new DetailPage(context, item).Detail);
        Assert.Contains($"GET /api/v1/catalog/items/{item.Id}", server.Requests);
        Assert.Contains($"GET /api/v1/media/{item.Id}/playback-plan", server.Requests);
        Assert.DoesNotContain(server.Requests, request => request.StartsWith("POST ", StringComparison.Ordinal));
        Assert.DoesNotContain(server.Requests, request => request.Contains("/streams/", StringComparison.Ordinal));
        window.Close();
        main.Session.Rest();
        main.Close();
    }

    [AvaloniaFact]
    public void APreparedTitleOpensCompleteWithoutAskingTheServerAgain()
    {
        var server = FakeLibrary.Create(pictures: false);
        var main = FakeLibrary.ShowLibrary(server);
        var store = main.Session.Library!;
        var item = store.Catalog.Single(i => i.Id == FakeLibrary.SeriesId);
        var preparing = store.PrepareDetailAsync(item, CancellationToken.None);
        FakeLibrary.Pump(() => preparing.IsCompleted);
        var detailRequest = $"GET /api/v1/catalog/items/{item.Id}";
        var asked = server.Requests.Count(request => request == detailRequest);

        main.Shell!.OpenDetail(item);
        FakeLibrary.Pump(() => false, rounds: 20);
        var page = Assert.IsType<DetailPage>(main.Shell.CurrentPage);
        Assert.NotNull(page.Detail);
        Assert.Empty(Avalonia.VisualTree.VisualExtensions.GetVisualDescendants(page).OfType<Tarven.Linux.Controls.Spinner>());
        Assert.Equal(asked, server.Requests.Count(request => request == detailRequest));

        // A page someone comes back to loads again: it may have been played meanwhile.
        main.Shell.OpenDetail(store.Catalog.Single(i => i.Id == FakeLibrary.MovieA));
        FakeLibrary.Pump(() => false, rounds: 10);
        main.Shell.Back();
        FakeLibrary.Pump(() => server.Requests.Count(request => request == detailRequest) > asked);
        Assert.Equal(asked + 1, server.Requests.Count(request => request == detailRequest));
        main.Session.Rest();
        main.Close();
    }

    [AvaloniaFact]
    public void LeavingATitleBeforeTheDelayCancelsPreparation()
    {
        var server = FakeLibrary.Create(pictures: false);
        var main = FakeLibrary.ShowLibrary(server);
        var store = main.Session.Library!;
        var item = store.Catalog.Single(i => i.Id == FakeLibrary.SeriesId);
        var card = MediaCards.Poster(new LibraryContext(store, main.Shell!), item, 160);
        var other = new Button { Content = "Other control" };
        var window = new Window { Width = 400, Height = 500, Content = new StackPanel { Children = { card, other } } };
        window.Show();
        Assert.True(card.Focus());
        Assert.True(other.Focus());
        FakeLibrary.Pump(() => false, rounds: 50);
        Assert.DoesNotContain($"GET /api/v1/catalog/items/{item.Id}", server.Requests);
        Assert.Null(store.PreparedDetail(item.Id));
        window.Close();
        main.Session.Rest();
        main.Close();
    }

    [AvaloniaFact]
    public async Task PreparationIsBoundedReusedAndInvalidatedWhenTheCatalogChanges()
    {
        var server = FakeLibrary.Create(pictures: false);
        var main = FakeLibrary.ShowLibrary(server);
        var store = main.Session.Library!;
        var cancellation = TestContext.Current.CancellationToken;
        var original = await store.Client.DetailAsync(FakeLibrary.SeriesId, cancellation);
        var plan = await store.Client.PlaybackPlanAsync(FakeLibrary.SeriesId, cancellation);
        var ids = new List<Guid>();
        for (var index = 0; index < 14; index++)
        {
            var id = Guid.NewGuid();
            ids.Add(id);
            var item = original.Item with { Id = id, Title = "Synthetic title " + index };
            server.Answer("GET", $"/api/v1/catalog/items/{id}", JsonSerializer.Serialize(original with { Item = item }, TarvenJson.Options))
                .Answer("GET", $"/api/v1/media/{id}/playback-plan", JsonSerializer.Serialize(plan with { Target = item }, TarvenJson.Options));
            await store.PrepareDetailAsync(item, cancellation);
            await store.PrepareDetailAsync(item, cancellation);
            Assert.Equal(1, server.Requests.Count(request => request == $"GET /api/v1/catalog/items/{id}"));
        }
        Assert.Null(store.PreparedDetail(ids[0]));
        Assert.NotNull(store.PreparedDetail(ids[^1]));
        Assert.Equal(12, ids.Count(id => store.PreparedDetail(id) is not null));
        await store.RefreshAsync();
        Assert.Null(store.PreparedDetail(ids[^1]));
        main.Session.Rest();
        main.Close();
    }

    [Fact]
    public void AReloadWithTheSameAnswerIsNotPutInAgain()
    {
        var plan = new Tarven.Contracts.PlaybackPlanResponse(null, null, [], Tarven.Contracts.PlaybackPlanAction.Play, true);
        var again = new Tarven.Contracts.PlaybackPlanResponse(null, null, [], Tarven.Contracts.PlaybackPlanAction.Play, true);
        Assert.True(DetailReload.Same(plan, again));
        Assert.False(DetailReload.Same(plan, again with { Action = Tarven.Contracts.PlaybackPlanAction.Resume }));
        Assert.False(DetailReload.Same<Tarven.Contracts.PlaybackPlanResponse>(null, again));
    }

    [Fact]
    public void CastAndCrewFindsPeopleByNameOrRole()
    {
        Tarven.Contracts.EditorCredit Person(string name, string? character, string? job = null) =>
            new(Guid.NewGuid(), name, job is null ? "Acting" : "Directing", job, character, null);
        var list = new List<Tarven.Contracts.EditorCredit> { Person("Mara Quill", "Captain"), Person("Ivo Brandt", null, "Director"), Person("Lena Hart", "Quill's Sister") };
        Assert.Equal([0, 1, 2], MetadataEditorSheet.MatchingCredits(list, "  "));
        Assert.Equal([0, 2], MetadataEditorSheet.MatchingCredits(list, "quill"));
        Assert.Equal([1], MetadataEditorSheet.MatchingCredits(list, "director"));
        Assert.Equal(50, MetadataEditorSheet.CreditPage);
    }
}
