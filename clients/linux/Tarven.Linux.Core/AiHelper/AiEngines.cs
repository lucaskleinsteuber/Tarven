using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Http.Json;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Tarven.Contracts;

namespace Tarven.Linux.Core.AiHelper;

/// <summary>Answers one chat for a translation; the helper uses llama.cpp, tests a fake.</summary>
public interface IChatEngine : IAsyncDisposable
{
    Task<string> ChatAsync(string modelPath, string system, string user, CancellationToken cancellation);

    /// <summary>Stops the engine when no work came for a while, which frees its memory.</summary>
    ValueTask StopIfIdleAsync();
}

/// <summary>Hears the words in 16 kHz mono sound; the helper uses whisper.cpp, tests a fake.</summary>
public interface ISpeechEngine
{
    Task<IReadOnlyList<AiHelperWord>> RecognizeAsync(string modelPath, short[] samples, string language, CancellationToken cancellation);
}

/// <summary>
/// The programs Tarven brings beside this app (whisper.cpp and llama.cpp, MIT License), in
/// <c>/usr/lib/tarven-desktop</c> for the packages or the Flatpak's own folder.
/// </summary>
public static partial class AiTools
{
    public static string? Whisper => Locate("whisper", "whisper-cli");

    public static string? Llama => Locate("llama", "llama-server");

    /// <summary>Beside the app first (as the hosted server's are), then the packages' place.</summary>
    public static string? Locate(string folder, string name)
    {
        string[] candidates = [Path.Combine(AppContext.BaseDirectory, folder, name), Path.Combine("/usr/lib/tarven-desktop", folder, name)];
        return candidates.FirstOrDefault(File.Exists);
    }

    public static int Threads => ThreadsFor(Environment.ProcessorCount, MaximumCores);

    /// <summary>At most this many processor cores, as chosen in Settings; 0 lets Tarven choose.</summary>
    public static int MaximumCores { get; set; }

    /// <summary>One core less than the PC has, at most 8, and never more than the person allowed.</summary>
    public static int ThreadsFor(int cores, int maximum)
    {
        var automatic = Math.Clamp(cores - 1, 1, 8);
        return maximum > 0 ? Math.Min(automatic, maximum) : automatic;
    }

    /// <summary>
    /// A helper program as Tarven starts every tool: without a shell, with an empty environment
    /// except a plain PATH, its output read by Tarven. Called before starting; see <see cref="Lower"/>.
    /// </summary>
    public static ProcessStartInfo StartInfo(string program, IEnumerable<string> arguments, bool input)
    {
        var start = new ProcessStartInfo(program)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = input,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
            WorkingDirectory = "/",
        };
        foreach (var argument in arguments) start.ArgumentList.Add(argument);
        start.Environment.Clear();
        start.Environment["PATH"] = "/usr/bin:/bin";
        return start;
    }

    /// <summary>The lowest priority there is: nice 19 and the idle disk class, so watching and the desktop come first.</summary>
    public static void Lower(Process process)
    {
        try
        {
            process.PriorityClass = ProcessPriorityClass.Idle;
        }
        catch (Exception failure) when (failure is InvalidOperationException or System.ComponentModel.Win32Exception)
        {
        }
        if (!OperatingSystem.IsLinux()) return;
        var number = RuntimeInformation.ProcessArchitecture switch
        {
            Architecture.X64 => 251L,
            Architecture.Arm64 => 30L,
            _ => -1L,
        };
        // ioprio_set(IOPRIO_WHO_PROCESS, pid, IOPRIO_CLASS_IDLE << 13)
        if (number >= 0)
        {
            try { _ = Syscall(number, 1, process.Id, 3 << 13); }
            catch (Exception failure) when (failure is DllNotFoundException or EntryPointNotFoundException or InvalidOperationException) { }
        }
    }

    [LibraryImport("libc", EntryPoint = "syscall")]
    private static partial long Syscall(long number, long first, long second, long third);

    /// <summary>The reply without Qwen's thinking, as the server's OpenAI-compatible client reads it.</summary>
    public static string WithoutThinking(string text) => ThinkingPattern().Replace(text, "").Trim();

    [GeneratedRegex(@"<think>.*?</think>", RegexOptions.Singleline)]
    private static partial Regex ThinkingPattern();

    /// <summary>
    /// Words from whisper.cpp's lines "[00:00:01.230 --> 00:00:01.560]  word", as the server reads
    /// them: lines without speech such as "[Music]" are left out, and punctuation joins the word before.
    /// </summary>
    public static IReadOnlyList<AiHelperWord> ParseWords(string output)
    {
        var words = new List<AiHelperWord>();
        foreach (var raw in output.Split('\n'))
        {
            var match = LinePattern().Match(raw.TrimEnd('\r'));
            if (!match.Success) continue;
            var text = match.Groups[3].Value.Trim();
            if (text.Length == 0 || (text.StartsWith('[') && text.EndsWith(']')) || (text.StartsWith('(') && text.EndsWith(')'))) continue;
            if (Time(match.Groups[1].Value) is not { } start || Time(match.Groups[2].Value) is not { } end) continue;
            if (words.Count > 0 && text.All(char.IsPunctuation))
            {
                words[^1] = words[^1] with { Text = words[^1].Text + text, End = Math.Max(words[^1].End, end) };
                continue;
            }
            words.Add(new AiHelperWord(text, start, Math.Max(start, end)));
        }
        return words;
    }

    private static double? Time(string text)
    {
        var parts = text.Split(':');
        if (parts.Length != 3) return null;
        if (!int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out var hours)
            || !int.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var minutes)
            || !double.TryParse(parts[2].Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out var seconds)) return null;
        return hours * 3600 + minutes * 60 + seconds;
    }

    [GeneratedRegex(@"^\s*\[(\d+:\d+:\d+[.,]\d+)\s*-->\s*(\d+:\d+:\d+[.,]\d+)\]\s?(.*)$")]
    private static partial Regex LinePattern();

    /// <summary>16-bit little-endian sound as samples.</summary>
    public static short[] Samples(ReadOnlySpan<byte> bytes)
    {
        var samples = new short[bytes.Length / 2];
        for (var index = 0; index < samples.Length; index++) samples[index] = (short)(bytes[index * 2] | (bytes[index * 2 + 1] << 8));
        return samples;
    }

    /// <summary>16-bit mono PCM as a WAV file in memory, for whisper.cpp's standard input.</summary>
    public static byte[] Wav(ReadOnlySpan<short> samples, int sampleRate = 16_000)
    {
        var data = samples.Length * 2;
        var bytes = new byte[44 + data];
        void Text(int at, string value) => Encoding.ASCII.GetBytes(value).CopyTo(bytes, at);
        void Int(int at, int value) => BitConverter.TryWriteBytes(bytes.AsSpan(at, 4), value);
        void Short(int at, short value) => BitConverter.TryWriteBytes(bytes.AsSpan(at, 2), value);
        Text(0, "RIFF");
        Int(4, 36 + data);
        Text(8, "WAVE");
        Text(12, "fmt ");
        Int(16, 16);
        Short(20, 1);
        Short(22, 1);
        Int(24, sampleRate);
        Int(28, sampleRate * 2);
        Short(32, 2);
        Short(34, 16);
        Text(36, "data");
        Int(40, data);
        for (var index = 0; index < samples.Length; index++) BitConverter.TryWriteBytes(bytes.AsSpan(44 + index * 2, 2), samples[index]);
        return bytes;
    }
}

/// <summary>
/// whisper.cpp's command-line program: the sound goes in as WAV on its standard input and the
/// words come out on its standard output, with one word per line. Nothing is written to disk.
/// </summary>
public sealed class WhisperSpeechEngine(string program) : ISpeechEngine
{
    /// <summary>The arguments the server uses too: one word per line, in the given language, without a translation.</summary>
    public static IReadOnlyList<string> Arguments(string modelPath, string language, int threads) =>
    [
        "-m", modelPath, "-f", "-", "-l", language, "-t", threads.ToString(CultureInfo.InvariantCulture),
        "-ml", "1", "-sow", "-np",
    ];

    public async Task<IReadOnlyList<AiHelperWord>> RecognizeAsync(string modelPath, short[] samples, string language, CancellationToken cancellation)
    {
        using var process = Process.Start(AiTools.StartInfo(program, Arguments(modelPath, language, AiTools.Threads), input: true))
            ?? throw new InvalidOperationException("whisper.cpp did not start.");
        AiTools.Lower(process);
        using var stop = cancellation.Register(() =>
        {
            try { process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { }
        });
        var output = process.StandardOutput.ReadToEndAsync(cancellation);
        var errors = process.StandardError.ReadToEndAsync(cancellation);
        try
        {
            await using (var input = process.StandardInput.BaseStream)
                await input.WriteAsync(AiTools.Wav(samples), cancellation);
        }
        catch (IOException) when (!cancellation.IsCancellationRequested)
        {
            // The program ended early; its exit code says why.
        }
        await process.WaitForExitAsync(cancellation);
        var text = await output;
        _ = await errors;
        if (process.ExitCode != 0) throw new InvalidOperationException("The speech recognizer on this PC stopped with an error.");
        return AiTools.ParseWords(text);
    }
}

/// <summary>
/// llama.cpp's server for translations, started only while work comes: without a shell, at the
/// lowest priority, listening on 127.0.0.1 only on a free port, with the model from this app's data
/// folder. It keeps running between pieces of work and stops two minutes after the last one.
/// </summary>
public sealed class LlamaChatEngine(string program, TimeProvider? time = null) : IChatEngine
{
    public static readonly TimeSpan IdleStop = TimeSpan.FromMinutes(2);
    private static readonly TimeSpan StartTimeout = TimeSpan.FromMinutes(3);
    private readonly TimeProvider clock = time ?? TimeProvider.System;
    private readonly SemaphoreSlim gate = new(1, 1);
    // Straight to 127.0.0.1, never through a proxy.
    private readonly HttpClient http = new(new SocketsHttpHandler { UseProxy = false }) { Timeout = TimeSpan.FromMinutes(10) };
    private Process? process;
    private Uri? address;
    private string? loaded;
    private DateTimeOffset lastUsed;

    /// <summary>The same arguments the server uses, processor only (-ngl 0).</summary>
    public static IReadOnlyList<string> Arguments(string modelPath, int port, int threads) =>
    [
        "-m", modelPath, "--host", "127.0.0.1", "--port", port.ToString(CultureInfo.InvariantCulture),
        "-c", "8192", "-np", "1", "-t", threads.ToString(CultureInfo.InvariantCulture), "--no-webui", "-ngl", "0",
    ];

    /// <summary>The request the server sends too: Qwen 3.5 is told not to think aloud.</summary>
    public static JsonObject Request(string system, string user) => new()
    {
        ["model"] = "default",
        ["messages"] = new JsonArray(
            new JsonObject { ["role"] = "system", ["content"] = system },
            new JsonObject { ["role"] = "user", ["content"] = user }),
        ["temperature"] = 0.2,
        ["stream"] = false,
        ["chat_template_kwargs"] = new JsonObject { ["enable_thinking"] = false },
        ["think"] = false,
    };

    public async Task<string> ChatAsync(string modelPath, string system, string user, CancellationToken cancellation)
    {
        await gate.WaitAsync(cancellation);
        try
        {
            var running = await EnsureRunningAsync(modelPath, cancellation);
            using var response = await http.PostAsJsonAsync(new Uri(running, "v1/chat/completions"), Request(system, user), cancellation);
            if (!response.IsSuccessStatusCode) throw new InvalidOperationException($"llama.cpp on this PC answered {(int)response.StatusCode}.");
            var answer = await response.Content.ReadFromJsonAsync<JsonObject>(cancellation);
            var text = answer?["choices"]?[0]?["message"]?["content"]?.GetValue<string>() ?? "";
            lastUsed = clock.GetUtcNow();
            return AiTools.WithoutThinking(text);
        }
        finally
        {
            gate.Release();
        }
    }

    public async ValueTask StopIfIdleAsync()
    {
        if (process is null || clock.GetUtcNow() - lastUsed < IdleStop) return;
        await gate.WaitAsync();
        try
        {
            if (process is not null && clock.GetUtcNow() - lastUsed >= IdleStop) await StopAsync();
        }
        finally
        {
            gate.Release();
        }
    }

    private async Task<Uri> EnsureRunningAsync(string modelPath, CancellationToken cancellation)
    {
        if (process is { HasExited: false } && address is { } known && loaded == modelPath) return known;
        await StopAsync();
        var port = FreePort();
        var started = Process.Start(AiTools.StartInfo(program, Arguments(modelPath, port, AiTools.Threads), input: false))
            ?? throw new InvalidOperationException("llama.cpp could not be started.");
        AiTools.Lower(started);
        // Its log goes nowhere; reading it keeps the pipes from filling up.
        _ = started.StandardOutput.BaseStream.CopyToAsync(Stream.Null, CancellationToken.None);
        _ = started.StandardError.BaseStream.CopyToAsync(Stream.Null, CancellationToken.None);
        process = started;
        loaded = modelPath;
        address = new Uri($"http://127.0.0.1:{port.ToString(CultureInfo.InvariantCulture)}/");
        lastUsed = clock.GetUtcNow();
        var deadline = clock.GetUtcNow() + StartTimeout;
        while (clock.GetUtcNow() < deadline)
        {
            cancellation.ThrowIfCancellationRequested();
            if (started.HasExited)
            {
                await StopAsync();
                throw new InvalidOperationException("llama.cpp stopped while loading the model.");
            }
            try
            {
                using var health = await http.GetAsync(new Uri(address, "health"), cancellation);
                if (health.StatusCode == HttpStatusCode.OK) return address;
            }
            catch (HttpRequestException) { }
            catch (TaskCanceledException) when (!cancellation.IsCancellationRequested) { }
            await Task.Delay(TimeSpan.FromMilliseconds(500), cancellation);
        }
        await StopAsync();
        throw new TimeoutException("llama.cpp took too long to load the model.");
    }

    private async Task StopAsync()
    {
        var running = process;
        process = null;
        address = null;
        loaded = null;
        if (running is null) return;
        try
        {
            if (!running.HasExited)
            {
                running.Kill(entireProcessTree: true);
                await running.WaitForExitAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(10));
            }
        }
        catch (Exception failure) when (failure is InvalidOperationException or TimeoutException or System.ComponentModel.Win32Exception)
        {
        }
        finally
        {
            running.Dispose();
        }
    }

    private static int FreePort()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        return ((IPEndPoint)listener.LocalEndpoint).Port;
    }

    public async ValueTask DisposeAsync()
    {
        await gate.WaitAsync();
        try
        {
            await StopAsync();
        }
        finally
        {
            gate.Release();
        }
        http.Dispose();
    }
}
