using Tarven.Server.Services;
using Tarven.Server.Services.AiTools;
using Tarven.Server.Services.Speech;
using Tarven.Server.Services.Translation;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>Which models suit a machine, and when a slow home server suggests a PC instead.</summary>
public sealed class ServerHardwareTests
{
    private const long GB = 1L << 30;

    [Fact]
    public void TheSummaryNamesTheMachine()
    {
        Assert.Equal("Home server · 4 cores · 8 GB · processor only",
            ServerHardware.Describe(ServerHosting.LinuxServer, 4, 8 * GB, "cpu").Summary);
        Assert.Equal("Mac · 10 cores · 16 GB · graphics chip",
            ServerHardware.Describe(ServerHosting.MacApp, 10, 16 * GB, "metal").Summary);
        Assert.Equal("Docker · 1 core · 2 GB · processor only",
            ServerHardware.Describe(ServerHardware.Docker, 1, 2 * GB, "cpu").Summary);
    }

    [Fact]
    public void AFourCoreHomeServerGetsTheStandardTranslationModel()
    {
        var hardware = ServerHardware.Describe(ServerHosting.LinuxServer, 4, 8 * GB, "cpu");
        var choices = AiModelAdvice.Annotate(TranslationModelStore.Choices, hardware);
        Assert.Equal(AiModelAdvice.Recommended, choices.Single(choice => choice.Name == "qwen3.5-2b").Fit);
        Assert.Equal(AiModelAdvice.Fits, choices.Single(choice => choice.Name == "qwen3.5-4b").Fit);
        Assert.Equal("About 10 minutes per episode here (estimate).", choices.Single(choice => choice.Name == "qwen3.5-2b").Estimate);
        Assert.Null(AiModelAdvice.Advice(TranslationModelStore.Choices, hardware, "translating subtitles"));
    }

    [Fact]
    public void AMacWithItsGraphicsChipGetsTheLargeModels()
    {
        var hardware = ServerHardware.Describe(ServerHosting.MacApp, 8, 16 * GB, "metal");
        Assert.Equal("qwen3.5-4b", AiModelAdvice.RecommendedName(TranslationModelStore.Choices, hardware));
        Assert.Equal("large-v3-turbo-q5_0", AiModelAdvice.RecommendedName(SpeechModelStore.Choices, hardware));
        // The computer that would help never gets the hint to use another one.
        Assert.Null(AiModelAdvice.Advice(SpeechModelStore.Choices, ServerHardware.Describe(ServerHosting.MacApp, 2, 4 * GB, "cpu"), "subtitles from speech"));
    }

    [Fact]
    public void ASmallServerIsToldAPcDoesItBetter()
    {
        var hardware = ServerHardware.Describe(ServerHosting.LinuxServer, 2, 4 * GB, "cpu");
        Assert.Equal("base", AiModelAdvice.RecommendedName(SpeechModelStore.Choices, hardware));
        Assert.Contains("Mac or Linux PC", AiModelAdvice.Advice(SpeechModelStore.Choices, hardware, "subtitles from speech"), StringComparison.Ordinal);
    }

    [Fact]
    public void AModelThatNeedsMoreMemoryIsMarkedTooBig()
    {
        var hardware = ServerHardware.Describe(ServerHardware.Docker, 4, 2 * GB, "cpu");
        var large = AiModelAdvice.Annotate(TranslationModelStore.Choices, hardware).Single(choice => choice.Name == "qwen3.5-4b");
        Assert.Equal(AiModelAdvice.TooBig, large.Fit);
        Assert.StartsWith("Needs about 5 GB of memory; this machine has 2 GB", large.Estimate, StringComparison.Ordinal);
    }

    [Fact]
    public void WithNothingFittingNothingIsRecommended()
    {
        var hardware = ServerHardware.Describe(ServerHosting.LinuxServer, 4, GB / 2, "cpu");
        Assert.Null(AiModelAdvice.RecommendedName(TranslationModelStore.Choices, hardware));
        Assert.All(AiModelAdvice.Annotate(TranslationModelStore.Choices, hardware), choice => Assert.Equal(AiModelAdvice.TooBig, choice.Fit));
        Assert.NotNull(AiModelAdvice.Advice(TranslationModelStore.Choices, hardware, "translating subtitles"));
    }

    [Fact]
    public void OnlyTheMacsGraphicsChipRunsTheModel()
    {
        var cpu = LlamaServerHost.Arguments("/m.gguf", 50000, 4);
        Assert.Equal("0", cpu[cpu.ToList().IndexOf("-ngl") + 1]);
        var metal = LlamaServerHost.Arguments("/m.gguf", 50000, 4, graphicsChip: true);
        Assert.Equal("99", metal[metal.ToList().IndexOf("-ngl") + 1]);
    }
}
