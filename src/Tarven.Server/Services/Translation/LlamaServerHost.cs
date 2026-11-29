using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using Tarven.Server.Services.AiTools;
using Tarven.Server.Services.FileChecks;

namespace Tarven.Server.Services.Translation;

/// <summary>A running translation engine at an OpenAI-compatible address on this computer.</summary>
public interface IRunningEngine : IAsyncDisposable
{
    Uri Address { get; }

    /// <summary>Stops and resumes the engine while someone watches; false where it can't.</summary>
    bool Pause(bool paused);
}

/// <summary>Starts the built-in engine for one translation; tests use a fake.</summary>
public interface ITranslationEngineHost
{
    bool Available { get; }

    Task<IRunningEngine> StartAsync(string modelPath, CancellationToken cancellationToken);
}

/// <summary>
/// llama.cpp's server, shipped beside Tarven's server on every system, started only for one
/// translation: without a shell, at idle priority, listening on 127.0.0.1 only, with the model
/// from the data folder. It is stopped when the translation ends, which frees its memory.
/// </summary>
public sealed partial class LlamaServerHost(ILogger<LlamaServerHost> logger, ServerRuntimeOptions? runtime = null) : ITranslationEngineHost
{
    private static readonly TimeSpan StartTimeout = TimeSpan.FromMinutes(3);
    private readonly Lazy<string?> program = new(() => ToolLocator.Locate("llama", "llama-server", SystemPaths()));
    private readonly string? quietDirectory = runtime is null ? null : Path.Combine(runtime.DataDirectory, "Converter");

    public bool Available => program.Value is not null;

    private static IEnumerable<string> SystemPaths()
    {
        if (OperatingSystem.IsLinux()) return ["/usr/bin/llama-server", "/usr/local/bin/llama-server"];
        if (OperatingSystem.IsMacOS()) return ["/opt/homebrew/bin/llama-server", "/usr/local/bin/llama-server"];
        return [];
    }

    /// <summary>
    /// The model goes on Apple's graphics chip when the Mac build has Metal (Apple Silicon), which is
    /// several times faster; everywhere else the processor runs it.
    /// </summary>
    public static IReadOnlyList<string> Arguments(string modelPath, int port, int threads, bool graphicsChip = false) =>
    [
        "-m", modelPath, "--host", "127.0.0.1", "--port", port.ToString(CultureInfo.InvariantCulture),
        "-c", "8192", "-np", "1", "-t", threads.ToString(CultureInfo.InvariantCulture), "--no-webui",
        "-ngl", graphicsChip ? "99" : "0",
    ];

    private static bool GraphicsChip => OperatingSystem.IsMacOS() && System.Runtime.InteropServices.RuntimeInformation.ProcessArchitecture
        == System.Runtime.InteropServices.Architecture.Arm64;

    public async Task<IRunningEngine> StartAsync(string modelPath, CancellationToken cancellationToken)
    {
        var path = program.Value ?? throw new InvalidOperationException("llama.cpp isn't installed on this server.");
        var port = FreePort();
        var start = new ProcessStartInfo(path)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        foreach (var argument in Arguments(modelPath, port, Math.Clamp(Environment.ProcessorCount - 1, 1, 8), GraphicsChip)) start.ArgumentList.Add(argument);
        if (!OperatingSystem.IsWindows())
        {
            start.Environment.Clear();
            start.Environment["PATH"] = "/usr/bin:/bin";
            if (quietDirectory is not null && Directory.Exists(quietDirectory))
            {
                start.WorkingDirectory = quietDirectory;
                start.Environment["HOME"] = quietDirectory;
                start.Environment["TMPDIR"] = quietDirectory;
            }
        }
        var process = Process.Start(start) ?? throw new InvalidOperationException("llama.cpp could not be started.");
        BackgroundPriority.ApplyToProcess(process, idle: true);
        // Its log goes nowhere; reading it keeps the pipes from filling up.
        _ = process.StandardOutput.BaseStream.CopyToAsync(Stream.Null, CancellationToken.None);
        _ = process.StandardError.BaseStream.CopyToAsync(Stream.Null, CancellationToken.None);
        var engine = new Running(process, new Uri($"http://127.0.0.1:{port.ToString(CultureInfo.InvariantCulture)}/"));
        try
        {
            await WaitUntilReadyAsync(engine, cancellationToken);
            return engine;
        }
        catch
        {
            await engine.DisposeAsync();
            throw;
        }
    }

    private async Task WaitUntilReadyAsync(Running engine, CancellationToken cancellationToken)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(5) };
        var deadline = DateTime.UtcNow + StartTimeout;
        while (DateTime.UtcNow < deadline)
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (engine.Process.HasExited)
            {
                LogExited(logger, engine.Process.ExitCode);
                throw new InvalidOperationException("llama.cpp stopped while loading the model. The model may not suit this version.");
            }
            try
            {
                using var response = await http.GetAsync(new Uri(engine.Address, "health"), cancellationToken);
                if (response.StatusCode == HttpStatusCode.OK) return;
            }
            catch (HttpRequestException) { }
            catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested) { }
            await Task.Delay(TimeSpan.FromMilliseconds(500), cancellationToken);
        }
        throw new TimeoutException("llama.cpp took too long to load the model.");
    }

    private static int FreePort()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        return ((IPEndPoint)listener.LocalEndpoint).Port;
    }

    private sealed class Running(Process process, Uri address) : IRunningEngine
    {
        public Process Process { get; } = process;

        public Uri Address { get; } = address;

        public bool Pause(bool paused) => paused ? ProcessPause.Suspend(Process) : ProcessPause.Resume(Process);

        public async ValueTask DisposeAsync()
        {
            try
            {
                ProcessPause.Resume(Process);
                if (!Process.HasExited)
                {
                    Process.Kill(entireProcessTree: true);
                    await Process.WaitForExitAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(10));
                }
            }
            catch (Exception exception) when (exception is InvalidOperationException or TimeoutException or System.ComponentModel.Win32Exception) { }
            finally
            {
                Process.Dispose();
            }
        }
    }

    [LoggerMessage(Level = LogLevel.Warning, Message = "llama.cpp exited with code {ExitCode} while loading the translation model.")]
    private static partial void LogExited(ILogger logger, int exitCode);
}
