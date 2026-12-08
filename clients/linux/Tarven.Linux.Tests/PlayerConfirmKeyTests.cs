using Avalonia.Input;
using Tarven.Linux.Core.Connection;
using Tarven.Linux.Playback;
using Xunit;

namespace Tarven.Linux.Tests;

public sealed class PlayerConfirmKeyTests
{
    [Fact]
    public void EnterPressesPlayNowWhileUpNextShows()
    {
        // Avalonia's Key.Return is the same key as Key.Enter.
        const Key key = Key.Enter;
        Assert.Equal(PlayerConfirmKey.Target.PlayUpNext, PlayerConfirmKey.For(key, KeyModifiers.None, false, true, false));
        Assert.Equal(PlayerConfirmKey.Target.WatchSuggestion, PlayerConfirmKey.For(key, KeyModifiers.None, false, false, true));
        Assert.Equal(PlayerConfirmKey.Target.None, PlayerConfirmKey.For(key, KeyModifiers.None, false, false, false));
        Assert.Equal(PlayerConfirmKey.Target.None, PlayerConfirmKey.For(key, KeyModifiers.Control, false, true, false));
        // Skip Intro keeps Enter while it is offered.
        Assert.Equal(PlayerConfirmKey.Target.SkipIntro, PlayerConfirmKey.For(key, KeyModifiers.None, true, true, false));
    }

    [Fact]
    public void OnlyEnterPlaysNextAndSStillSkipsTheIntro()
    {
        Assert.Equal(PlayerConfirmKey.Target.None, PlayerConfirmKey.For(Key.S, KeyModifiers.None, false, true, false));
        Assert.Equal(PlayerConfirmKey.Target.SkipIntro, PlayerConfirmKey.For(Key.S, KeyModifiers.None, true, false, false));
        Assert.Equal(PlayerConfirmKey.Target.None, PlayerConfirmKey.For(Key.Space, KeyModifiers.None, false, true, false));
    }

    [Fact]
    public void AServerNameGetsLongerThanAnAddressBeforeItCountsAsAsleep()
    {
        Assert.Equal(ServerWakeUp.ProbeTimeout, ServerWakeUp.ProbeTimeoutFor(new Uri("https://192.168.178.88:43111")));
        Assert.Equal(ServerWakeUp.ProbeTimeout, ServerWakeUp.ProbeTimeoutFor(new Uri("https://[fd00::1]:43111")));
        Assert.Equal(ServerWakeUp.NameProbeTimeout, ServerWakeUp.ProbeTimeoutFor(new Uri("https://tarven.local:43111")));
    }
}
