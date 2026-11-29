using System.Globalization;
using System.Runtime.InteropServices;
using Tarven.Contracts;

namespace Tarven.Server.Services.AiTools;

/// <summary>
/// What the server runs on, for choosing a speech or translation model and for telling a slow home
/// server from a fast desktop ("server-hardware-v1"). Read from .NET only: the processor count, the
/// memory the process may use (a container's limit counts) and whether Apple's graphics chip runs
/// the models (whisper.cpp and llama.cpp are built with Metal for Apple Silicon only).
/// </summary>
public static class ServerHardware
{
    public const string Docker = "docker";

    public static ServerHardwareInfo Describe(ServerRuntimeOptions runtime) =>
        Describe(Machine(runtime), Environment.ProcessorCount, GC.GetGCMemoryInfo().TotalAvailableMemoryBytes,
            OperatingSystem.IsMacOS() && RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? "metal" : "cpu");

    public static ServerHardwareInfo Describe(string machine, int cores, long memoryBytes, string acceleration)
    {
        var place = machine switch
        {
            ServerHosting.MacApp => "Mac",
            ServerHosting.LinuxApp => "Linux PC",
            Docker => "Docker",
            _ => "Home server",
        };
        var gigabytes = Math.Max(1, (int)Math.Round(memoryBytes / (double)(1L << 30)));
        var summary = string.Create(CultureInfo.InvariantCulture,
            $"{place} · {cores} {(cores == 1 ? "core" : "cores")} · {gigabytes} GB · {(acceleration == "metal" ? "graphics chip" : "processor only")}");
        return new(machine, cores, memoryBytes, acceleration, summary);
    }

    /// <summary>Like <see cref="ServerHosting.Kind"/>, but Docker tells itself apart (its image sets TARVEN_DOCKER).</summary>
    public static string Machine(ServerRuntimeOptions runtime)
    {
        var kind = ServerHosting.Kind(runtime);
        return kind == ServerHosting.Server && Environment.GetEnvironmentVariable("TARVEN_DOCKER") == "1" ? Docker : kind;
    }
}

/// <summary>
/// Which models suit this machine, and roughly how long an episode takes. The times are guide values
/// from measurements of the CPU builds on a four-core PC, scaled by cores (up to eight help) and four
/// times faster on Apple's graphics chip; they are shown as estimates. "Recommended" is the most
/// accurate model that fits in memory and does an episode in about 20 minutes, or else the fastest.
/// </summary>
public static class AiModelAdvice
{
    public const string Recommended = "recommended";
    public const string Fits = "fits";
    public const string TooBig = "tooBig";
    private const double GoodMinutes = 20;
    private const double EpisodeMinutes = 45;

    /// <summary>Minutes for an episode on four CPU cores; whisper as times faster than real time.</summary>
    private static readonly Dictionary<string, double> FourCoreMinutes = new(StringComparer.Ordinal)
    {
        ["base"] = EpisodeMinutes / 12,
        ["small"] = EpisodeMinutes / 4,
        ["medium"] = EpisodeMinutes / 1.4,
        ["large-v3-turbo-q5_0"] = EpisodeMinutes / 3,
        // About 600 lines and 9,000 words written per episode.
        ["qwen3.5-0.8b"] = 5,
        ["qwen3.5-2b"] = 10,
        ["qwen3.5-4b"] = 21,
    };

    /// <summary>From least to most accurate.</summary>
    private static readonly string[] Accuracy = ["base", "small", "medium", "large-v3-turbo-q5_0", "qwen3.5-0.8b", "qwen3.5-2b", "qwen3.5-4b"];

    public static double? Minutes(string model, ServerHardwareInfo hardware)
    {
        if (!FourCoreMinutes.TryGetValue(model, out var minutes)) return null;
        var speed = Math.Clamp(hardware.Cores, 2, 8) / 4.0 * (hardware.Acceleration == "metal" ? 4 : 1);
        return minutes / speed;
    }

    /// <summary>The memory a model needs while it works: about one and a half times its file, plus room to work.</summary>
    public static long NeededBytes(long fileBytes) => fileBytes * 3 / 2 + (512L << 20);

    /// <summary>Whether it fits beside the server and the system: at most 70 % of the memory.</summary>
    public static bool FitsInMemory(long fileBytes, ServerHardwareInfo hardware) =>
        NeededBytes(fileBytes) <= hardware.MemoryBytes * 7 / 10;

    public static IReadOnlyList<SpeechModelChoice> Annotate(IReadOnlyList<SpeechModelChoice> choices, ServerHardwareInfo hardware)
    {
        var recommended = RecommendedName(choices, hardware);
        return choices.Select(choice => choice with
        {
            Fit = choice.Name == recommended ? Recommended : FitsInMemory(choice.Bytes, hardware) ? Fits : TooBig,
            Estimate = Estimate(choice, hardware),
        }).ToList();
    }

    public static string? RecommendedName(IReadOnlyList<SpeechModelChoice> choices, ServerHardwareInfo hardware)
    {
        var fitting = choices.Where(choice => FitsInMemory(choice.Bytes, hardware) && Minutes(choice.Name, hardware) is not null).ToList();
        if (fitting.Count == 0) return null;
        var good = fitting.Where(choice => Minutes(choice.Name, hardware) <= GoodMinutes)
            .OrderBy(choice => Array.IndexOf(Accuracy, choice.Name)).LastOrDefault();
        return (good ?? fitting.OrderBy(choice => Minutes(choice.Name, hardware)).First()).Name;
    }

    private static string? Estimate(SpeechModelChoice choice, ServerHardwareInfo hardware)
    {
        if (!FitsInMemory(choice.Bytes, hardware))
            return string.Create(CultureInfo.InvariantCulture,
                $"Needs about {Math.Ceiling(NeededBytes(choice.Bytes) / (double)(1L << 30))} GB of memory; this machine has {Math.Round(hardware.MemoryBytes / (double)(1L << 30))} GB.");
        if (Minutes(choice.Name, hardware) is not { } minutes) return null;
        var rounded = minutes < 1 ? 1 : (int)Math.Round(minutes);
        return string.Create(CultureInfo.InvariantCulture, $"About {rounded} {(rounded == 1 ? "minute" : "minutes")} per episode here (estimate).");
    }

    /// <summary>
    /// A hint when a home server is slow for this work: its best fitting model then takes more than
    /// 20 minutes an episode, or is only the smallest one. A Mac or Linux PC hosting Tarven itself
    /// gets none; it is the computer that would help.
    /// </summary>
    public static string? Advice(IReadOnlyList<SpeechModelChoice> choices, ServerHardwareInfo hardware, string work)
    {
        if (ServerHosting.ByApp(hardware.Machine)) return null;
        var recommended = RecommendedName(choices, hardware);
        var smallest = choices.OrderBy(choice => choice.Bytes).FirstOrDefault()?.Name;
        if (recommended is not null && recommended != smallest && Minutes(recommended, hardware) <= GoodMinutes) return null;
        return $"This server is slow for {work}. A Mac or Linux PC with Tarven can do it faster and more accurately; choose it under Settings › Server › Where AI Runs.";
    }
}
