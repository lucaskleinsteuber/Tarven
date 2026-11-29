using System.Globalization;
using System.Security.Cryptography;
using Tarven.Contracts;

namespace Tarven.Linux.Core.AiHelper;

/// <summary>A model file of the helper that does not match the server's pinned size or checksum.</summary>
public sealed class ModelVerificationException(string message) : Exception(message);

/// <summary>
/// The AI helper's models in this app's own data folder (<c>$XDG_DATA_HOME/tarven-desktop/AIModels</c>,
/// inside the Flatpak's own data folder there): exactly the files the server would download, each
/// checked by its exact size and SHA-256 before it is used. Their size shows and each can be removed.
/// Nothing else is written there; sound and text never are.
/// </summary>
public sealed class AiModelStore
{
    public const string Speech = "speech";
    public const string Translation = "translation";

    private readonly Func<HttpClient> http;

    /// <param name="http">The client for downloads; tests pass one without a network.</param>
    public AiModelStore(string folder, Func<HttpClient>? http = null)
    {
        Folder = folder;
        this.http = http ?? (() => new HttpClient { Timeout = TimeSpan.FromHours(3) });
    }

    public string Folder { get; }

    /// <summary>Names a server may send: letters, digits, dots, dashes and underscores only, never a path.</summary>
    public static bool IsSafeName(string? name) => name is { Length: > 0 and <= 64 }
        && name.All(character => char.IsAsciiLetterOrDigit(character) || character is '.' or '-' or '_') && !name.StartsWith('.');

    public string PathOf(string kind, string name)
    {
        if (kind is not (Speech or Translation) || !IsSafeName(name)) throw new ArgumentException("Not a model name.", nameof(name));
        return Path.Combine(Folder, kind == Speech ? $"speech-{name}.bin" : $"translation-{name}.gguf");
    }

    /// <summary>The models of a kind that are here and as large as the catalog says.</summary>
    public IReadOnlyList<string> Installed(string kind, IReadOnlyList<AiHelperModel> catalog) =>
        [.. catalog.Where(model => model.Kind == kind && IsInstalled(model)).Select(model => model.Name)];

    public bool IsInstalled(AiHelperModel model)
    {
        if (!IsSafeName(model.Name) || model.Kind is not (Speech or Translation)) return false;
        var file = new FileInfo(PathOf(model.Kind, model.Name));
        return file.Exists && file.LinkTarget is null && file.Length == model.Bytes;
    }

    /// <summary>Space all models take here.</summary>
    public long UsedBytes()
    {
        try
        {
            return Directory.Exists(Folder)
                ? new DirectoryInfo(Folder).EnumerateFiles().Where(file => file.LinkTarget is null && !file.Name.EndsWith(".part", StringComparison.Ordinal)).Sum(file => file.Length)
                : 0;
        }
        catch (Exception failure) when (failure is IOException or UnauthorizedAccessException)
        {
            return 0;
        }
    }

    /// <summary>
    /// Downloads a model from its pinned address into a ".part" file, checks its exact size and
    /// SHA-256 while it arrives, and only then gives it its name. A file that doesn't match is removed.
    /// </summary>
    public async Task DownloadAsync(AiHelperModel model, IProgress<long>? progress, CancellationToken cancellation)
    {
        if (model.Source is not { Scheme: "https" } source) throw new ModelVerificationException("The model's address isn't a secure download.");
        if (model.Bytes <= 0 || model.Sha256 is not { Length: 64 }) throw new ModelVerificationException("The server gave no checksum for this model.");
        var target = PathOf(model.Kind, model.Name);
        Directory.CreateDirectory(Folder);
        var partial = target + ".part";
        try
        {
            using var client = http();
            using var response = await client.GetAsync(source, HttpCompletionOption.ResponseHeadersRead, cancellation);
            response.EnsureSuccessStatusCode();
            if (response.Content.Headers.ContentLength is { } announced && announced != model.Bytes)
                throw new ModelVerificationException("The model file has another size than the server expects.");
            await using (var body = await response.Content.ReadAsStreamAsync(cancellation))
            await using (var file = new FileStream(partial, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16, useAsync: true))
            {
                await CopyVerifiedAsync(body, file, model, progress, cancellation);
            }
            File.Move(partial, target, overwrite: true);
        }
        finally
        {
            try { if (File.Exists(partial)) File.Delete(partial); }
            catch (IOException) { }
        }
    }

    /// <summary>Copies at most the expected bytes and checks size and SHA-256; throws on any difference.</summary>
    public static async Task CopyVerifiedAsync(Stream source, Stream destination, AiHelperModel model, IProgress<long>? progress, CancellationToken cancellation)
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[1 << 16];
        long received = 0;
        while (true)
        {
            var read = await source.ReadAsync(buffer, cancellation);
            if (read == 0) break;
            received += read;
            if (received > model.Bytes) throw new ModelVerificationException("The model file is larger than the server expects.");
            hash.AppendData(buffer, 0, read);
            await destination.WriteAsync(buffer.AsMemory(0, read), cancellation);
            progress?.Report(received);
        }
        if (received != model.Bytes) throw new ModelVerificationException("The model file is smaller than the server expects.");
        var actual = Convert.ToHexString(hash.GetHashAndReset());
        if (!string.Equals(actual, model.Sha256, StringComparison.OrdinalIgnoreCase))
            throw new ModelVerificationException("The model file's checksum doesn't match. It was removed.");
    }

    public void Remove(string kind, string name)
    {
        var path = PathOf(kind, name);
        if (File.Exists(path)) File.Delete(path);
    }

    /// <summary>"570 MB", "1.3 GB".</summary>
    public static string Size(long bytes) => bytes >= 1_000_000_000
        ? (bytes / 1_000_000_000d).ToString("0.0", CultureInfo.InvariantCulture) + " GB"
        : Math.Max(1, (int)Math.Round(bytes / 1_000_000d)).ToString(CultureInfo.InvariantCulture) + " MB";
}

/// <summary>
/// Which models suit this PC. Linux builds run the models on the processor only, so the smaller
/// ones are recommended: Qwen 3.5 Standard for translation (Small on very few cores), and Large
/// Turbo for speech with eight cores or more, else Small.
/// </summary>
public static class AiHelperRecommendation
{
    public static string Speech(int cores) => cores >= 8 ? "large-v3-turbo-q5_0" : "small";

    public static string Translation(int cores) => cores >= 4 ? "qwen3.5-2b" : "qwen3.5-0.8b";

    public static bool IsRecommended(AiHelperModel model, int cores) =>
        model.Name == (model.Kind == AiModelStore.Speech ? Speech(cores) : Translation(cores));
}
