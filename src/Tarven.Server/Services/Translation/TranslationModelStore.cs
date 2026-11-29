using Tarven.Contracts;
using Tarven.Server.Services.AiTools;

namespace Tarven.Server.Services.Translation;

/// <summary>
/// The translation model for llama.cpp, downloaded once when the owner asks for it and kept in the
/// server's data folder ("TranslationModels"), with its size visible and removable at any time. The
/// same models are offered on the Mac, on Linux and in Docker. One model is kept; another replaces it.
/// Subtitles and their text are never stored here.
/// </summary>
public sealed partial class TranslationModelStore
{
    public const string FolderName = "TranslationModels";
    public const string OwnName = "own";

    /// <summary>Who made the built-in models and under which license, shown with each choice.</summary>
    public const string Attribution = "By the Qwen team at Alibaba Cloud, Apache 2.0, downloaded from Hugging Face.";

    /// <summary>
    /// Qwen 3.5 by the Qwen team at Alibaba Cloud (Apache 2.0) in llama.cpp's GGUF form, each at a
    /// fixed revision with its size and SHA-256 as published: llama.cpp reads the file as native
    /// code, so a swapped file is never kept. The Qwen team publishes the models but no GGUF files;
    /// 0.8B and 4B come from ggml-org (the makers of llama.cpp), 2B from unsloth, each a 4-bit
    /// conversion of the official Qwen/Qwen3.5 model under the same license. The server downloads
    /// a file from Hugging Face only when the owner asks; Tarven doesn't distribute the models.
    /// </summary>
    public static readonly IReadOnlyList<PinnedModel> Pinned =
    [
        new("qwen3.5-0.8b",
            new Uri("https://huggingface.co/ggml-org/Qwen3.5-0.8B-GGUF/resolve/1c0b5292de5ccd62235595d1557c0d70d46c3d9d/Qwen3.5-0.8B-Q4_0.gguf"),
            563_036_064, "57d1997790d1744fba5b40a7317df71ea5e2acee28c47e78f0cce39c0703f8cf"),
        new("qwen3.5-2b",
            new Uri("https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/f6d5376be1edb4d416d56da11e5397a961aca8ae/Qwen3.5-2B-Q4_K_M.gguf"),
            1_280_835_840, "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223"),
        new("qwen3.5-4b",
            new Uri("https://huggingface.co/ggml-org/Qwen3.5-4B-GGUF/resolve/8d43d974efc48399cb58957ad49c8b26bf5a109c/Qwen3.5-4B-Q4_K_M.gguf"),
            3_032_091_584, "217002fa8008ef4fc6d548353a3aebef055a96e6ff8e0e2c0953ef8254a89c14"),
    ];

    public static readonly IReadOnlyList<SpeechModelChoice> Choices =
    [
        new("qwen3.5-0.8b", "Qwen 3.5 Small", 563_036_064, "Fast and light, fine for simple dialogue. About 560 MB. " + Attribution),
        new("qwen3.5-2b", "Qwen 3.5 Standard", 1_280_835_840, "Good translations at a fair speed; the best choice for most servers. About 1.3 GB. " + Attribution),
        new("qwen3.5-4b", "Qwen 3.5 Large", 3_032_091_584, "The best translations here, slow on a small server. About 3 GB. " + Attribution),
    ];

    private readonly string folder;
    private readonly HttpClient http;
    private readonly ILogger<TranslationModelStore> logger;
    private readonly TimeSpan inactivity;
    private readonly object gate = new();
    private CancellationTokenSource? downloading;

    public TranslationModelStore(ServerRuntimeOptions runtime, ILogger<TranslationModelStore> logger, HttpClient? http = null, TimeSpan? inactivity = null)
    {
        ArgumentNullException.ThrowIfNull(runtime);
        folder = Path.Combine(runtime.DataDirectory, FolderName);
        this.logger = logger;
        this.inactivity = inactivity ?? TimeSpan.FromSeconds(60);
        this.http = http ?? new HttpClient { Timeout = Timeout.InfiniteTimeSpan };
        if (http is null) this.http.DefaultRequestHeaders.UserAgent.ParseAdd("Tarven v" + ServerProductVersion.Current);
    }

    public SpeechModelDownload? Download { get; private set; }

    public string? DownloadError { get; private set; }

    private string PathOf(string name) => Path.Combine(folder, name + ".gguf");

    /// <summary>The downloaded model, or null.</summary>
    public (string Name, string Path, long Bytes)? Current
    {
        get
        {
            foreach (var name in Pinned.Select(model => model.Name).Append(OwnName))
            {
                var path = PathOf(name);
                if (File.Exists(path)) return (name, path, new FileInfo(path).Length);
            }
            return null;
        }
    }

    /// <summary>Starts downloading a built-in model in the background; a running download is replaced.</summary>
    public void StartDownload(string name)
    {
        var model = Pinned.FirstOrDefault(candidate => candidate.Name == name)
            ?? throw new ArgumentOutOfRangeException(nameof(name), "Unknown translation model.");
        Start(name, model.Source, model, model.Bytes);
    }

    /// <summary>
    /// Starts downloading the owner's own GGUF model from <paramref name="address"/>: https anywhere,
    /// or plain http only inside the home network. It is checked for being a GGUF file, not more.
    /// </summary>
    public void StartOwnDownload(Uri address) => Start(OwnName, address, null, 0);

    private void Start(string name, Uri source, PinnedModel? pinned, long expected)
    {
        CancellationTokenSource cancellation;
        lock (gate)
        {
            downloading?.Cancel();
            downloading = cancellation = new CancellationTokenSource();
            Download = new SpeechModelDownload(name, 0, expected);
            DownloadError = null;
        }
        _ = Task.Run(() => DownloadAsync(name, source, pinned, cancellation));
    }

    private async Task DownloadAsync(string name, Uri source, PinnedModel? pinned, CancellationTokenSource cancellation)
    {
        try
        {
            var client = source.Scheme == Uri.UriSchemeHttps ? http : OwnHttp;
            var target = PathOf(name) + ".ready";
            await ModelDownloader.DownloadAsync(client, source, target, pinned, ModelDownloader.IsGguf,
                (received, total) => { lock (gate) if (downloading == cancellation) Download = new SpeechModelDownload(name, received, total); },
                inactivity, cancellation.Token);
            lock (gate)
            {
                if (downloading != cancellation)
                {
                    File.Delete(target);
                    return;
                }
                foreach (var other in Directory.EnumerateFiles(folder, "*.gguf")) File.Delete(other);
                File.Move(target, PathOf(name), overwrite: true);
                Download = null;
                downloading = null;
            }
        }
        catch (Exception exception) when (exception is HttpRequestException or IOException or InvalidDataException or OperationCanceledException or TimeoutException or UnauthorizedAccessException)
        {
            lock (gate)
            {
                if (downloading == cancellation)
                {
                    Download = null;
                    downloading = null;
                    DownloadError = exception is OperationCanceledException && cancellation.IsCancellationRequested ? null : ModelDownloader.Problem(exception);
                }
            }
            if (exception is not OperationCanceledException || !cancellation.IsCancellationRequested) LogFailed(logger, exception.GetType().Name);
        }
    }

    /// <summary>A plain-http model address must be in the home network.</summary>
    private static readonly HttpClient OwnHttp = new(HomeNetworkGuard.CreateHandler()) { Timeout = Timeout.InfiniteTimeSpan };

    /// <summary>Removes the model and stops a download.</summary>
    public void Remove()
    {
        lock (gate)
        {
            downloading?.Cancel();
            downloading = null;
            Download = null;
        }
        if (!Directory.Exists(folder)) return;
        foreach (var file in Directory.EnumerateFiles(folder)) File.Delete(file);
    }

    [LoggerMessage(Level = LogLevel.Warning, Message = "The translation model download failed: {Error}")]
    private static partial void LogFailed(ILogger logger, string error);
}
