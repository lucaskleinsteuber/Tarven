using Avalonia.Input;

namespace Tarven.Linux.Playback;

/// <summary>What Enter (or S for the intro) presses in the player, like the Mac app.</summary>
public static class PlayerConfirmKey
{
    public enum Target
    {
        None,
        SkipIntro,
        PlayUpNext,
        WatchSuggestion,
    }

    /// <summary>
    /// Enter or S skips the intro while Skip Intro is offered; Enter presses the Up Next card's
    /// first button: Play Now for the next episode, Watch Now for a suggestion.
    /// </summary>
    public static Target For(Key key, KeyModifiers modifiers, bool showsSkipIntro, bool showsUpNext, bool showsSuggestion)
    {
        if (modifiers != KeyModifiers.None) return Target.None;
        var enter = key is Key.Enter or Key.Return;
        if (showsSkipIntro && (enter || key == Key.S)) return Target.SkipIntro;
        if (!enter) return Target.None;
        if (showsUpNext) return Target.PlayUpNext;
        return showsSuggestion ? Target.WatchSuggestion : Target.None;
    }
}
