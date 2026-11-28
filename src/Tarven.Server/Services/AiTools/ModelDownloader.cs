using System.Security.Cryptography;

namespace Tarven.Server.Services.AiTools;

/// <summary>A model file a store offers: where it comes from, its exact size and published SHA-256.</summary>
public sealed record PinnedModel(string Name, Uri Source, long Bytes, string Sha256);

/// <summary>
/// Downloads one model file to a private partial file and moves it into place only when it is
/// complete: a pinned model must match its size and SHA-256, an owner's own model its file type
/// and a size limit. Shared by the speech and translation model stores.
/// </summary>
public static class ModelDownloader
{
    public const long OwnModelLimit = 16L * 1024 * 1024 * 1024;

    /// <summary>GGUF files (llama.cpp) start with "GGUF".</summary>
    public static bool IsGguf(string path) => Magic(path) == 0x46554747;

    /// <summary>whisper.cpp files start with the GGML magic number.</summary>
    public static bool IsGgml(string path) => Magic(path) == 0x67676d6c;

    private static uint? Magic(string path)
    {
        using var file = File.OpenRead(path);
        Span<byte> magic = stackalloc byte[4];
        return file.Read(magic) == 4 ? BitConverter.ToUInt32(magic) : null;
    }

    /// <summary>
    /// Downloads <paramref name="source"/> to <paramref name="target"/>. With <paramref name="pinned"/>
    /// the file must be exactly that model; without, it must pass <paramref name="isModel"/> and stay
    /// under <see cref="OwnModelLimit"/>. <paramref name="progress"/> gets the bytes received and the
    /// expected total.
    /// </summary>
    public static async Task DownloadAsync(HttpClient http, Uri source, string target, PinnedModel? pinned, Func<string, bool> isModel,
        Action<long, long> progress, TimeSpan inactivity, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(http);
        ArgumentNullException.ThrowIfNull(isModel);
        ArgumentNullException.ThrowIfNull(progress);
        var limit = pinned is null ? OwnModelLimit : pinned.Bytes * 2;
        var partial = target + $".{Guid.NewGuid():N}.partial";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            HttpResponseMessage response;
            using (var connect = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
            {
                connect.CancelAfter(inactivity);
                try
                {
                    response = await http.GetAsync(source, HttpCompletionOption.ResponseHeadersRead, connect.Token);
                }
                catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
                {
                    throw new TimeoutException("The model download timed out waiting for an answer.");
                }
            }
            using var owned = response;
            owned.EnsureSuccessStatusCode();
            var total = owned.Content.Headers.ContentLength ?? pinned?.Bytes ?? 0;
            if (total > limit) throw new InvalidDataException("The model is larger than expected.");
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            long received = 0;
            await using (var input = await owned.Content.ReadAsStreamAsync(cancellationToken))
            await using (var output = File.Create(partial))
            {
                var buffer = new byte[1 << 20];
                while (true)
                {
                    int read;
                    using (var stall = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
                    {
                        stall.CancelAfter(inactivity);
                        try { read = await input.ReadAsync(buffer, stall.Token); }
                        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
                        {
                            throw new TimeoutException("The model download stalled without receiving data.");
                        }
                    }
                    if (read <= 0) break;
                    await output.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                    hash.AppendData(buffer, 0, read);
                    received += read;
                    if (received > limit) throw new InvalidDataException("The model is larger than expected.");
                    progress(received, total);
                }
            }
            var digest = Convert.ToHexStringLower(hash.GetHashAndReset());
            if (pinned is not null && (received != pinned.Bytes || digest != pinned.Sha256))
                throw new InvalidDataException("The download is not the published model.");
            if (!isModel(partial)) throw new InvalidDataException("The download is not a model file Tarven can use.");
            File.Move(partial, target, overwrite: true);
        }
        finally
        {
            try { if (File.Exists(partial)) File.Delete(partial); }
            catch (IOException) { }
        }
    }

    /// <summary>A short message the owner can act on; never the address or the exception text.</summary>
    public static string Problem(Exception exception) => exception switch
    {
        TimeoutException => "The model download timed out. Check the server's internet connection and try again.",
        InvalidDataException invalid => invalid.Message,
        _ => "The model could not be downloaded. Check the address and the server's connection and try again.",
    };
}
