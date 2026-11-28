using Tarven.Contracts;
using Tarven.Linux.Core.Flow;
using Tarven.Linux.Core.Settings;
using Xunit;

namespace Tarven.Linux.Tests;

public sealed class DefaultProfileTests
{
    private static WatchingProfile Profile(string name, bool needsPinSetup = false, DateTimeOffset? closedUntil = null) =>
        new(Guid.NewGuid(), name, UserRole.User, needsPinSetup, ClosedUntil: closedUntil);

    [Fact]
    public void StartsWithTheChosenProfileOrTheOnlyOne()
    {
        var anna = Profile("Anna");
        var ben = Profile("Ben");
        Assert.Null(DefaultProfile.Starting([anna, ben], []));
        Assert.Equal(ben, DefaultProfile.Starting([anna, ben], [ben.Id]));
        Assert.Equal(anna, DefaultProfile.Starting([anna], []));
        Assert.Null(DefaultProfile.Starting([anna, ben], [Guid.NewGuid()]));
    }

    [Fact]
    public void AProfileThatCannotOpenIsNotStarted()
    {
        var closed = Profile("Kid", closedUntil: DateTimeOffset.UtcNow.AddHours(8));
        Assert.Null(DefaultProfile.Starting([closed, Profile("Anna")], [closed.Id]));
        Assert.Null(DefaultProfile.Starting([Profile("New", needsPinSetup: true)], []));
    }

    [Fact]
    public void EachServerKeepsOneDefaultInThisPcsSettings()
    {
        var store = new MemorySettingsStore();
        var anna = Profile("Anna");
        var ben = Profile("Ben");
        var otherServer = Guid.NewGuid();
        store.Write(DefaultProfile.StorageKey, new List<Guid> { otherServer });
        DefaultProfile.Set(store, anna, true, [anna, ben]);
        Assert.Equal([anna.Id, otherServer], DefaultProfile.Chosen(store));
        DefaultProfile.Set(store, ben, true, [anna, ben]);
        Assert.Equal([ben.Id, otherServer], DefaultProfile.Chosen(store));
        DefaultProfile.Set(store, ben, false, [anna, ben]);
        Assert.Equal([otherServer], DefaultProfile.Chosen(store));
    }
}
