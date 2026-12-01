using Tarven.Contracts;
using Tarven.Linux.Core.Management;
using Xunit;

namespace Tarven.Linux.Tests;

/// <summary>Settings › AI Subtitles › Tasks reads as on the Mac and in the browser.</summary>
public sealed class AiTaskTextTests
{
    private static readonly AiTaskItem Working = new(Guid.NewGuid(), "Film", AiTaskKind.Translate, "de", "working", 0.426, false, null);

    [Fact]
    public void TasksSayWhatTheyDoAndWhyTheyWait()
    {
        Assert.Equal("Translate → German", AiTaskText.What(Working));
        Assert.Equal("43 %", AiTaskText.State(Working));
        Assert.Equal("Paused", AiTaskText.State(Working with { PausedBecause = "owner" }));
        Assert.Equal("Waits until you choose Resume.", AiTaskText.Detail(Working with { PausedBecause = "owner" }));
        Assert.Equal("Waits while someone watches.", AiTaskText.Detail(Working with { PausedForPlayback = true }));
        Assert.Equal("Already Fits", AiTaskText.State(Working with { State = "inSync" }));
        Assert.False(AiTaskText.Active(Working with { State = "done" }));
        Assert.Equal("This server", AiTaskText.Worker("server"));
    }

    [Fact]
    public void RulesReadAsSentences()
    {
        Assert.Equal("Translate English subtitles into German for new movies and episodes, accurately",
            AiTaskText.Rule(new AiTaskRule(AiTaskKind.Translate, "de", "en", true, true, TranslationQuality.Accurate)));
        Assert.Equal("Write English subtitles from speech for new episodes",
            AiTaskText.Rule(new AiTaskRule(AiTaskKind.Speech, "en", null, false, true)));
    }
}
