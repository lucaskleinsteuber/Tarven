using System.Text.Json;

namespace Tarven.Server.Services.AiTools;

/// <summary>
/// Pause All in Settings › AI Subtitles (owner, 30.11.2026): speech recognition and translation
/// wait as they do while someone watches, also in the middle of a title, until Resume. Kept in the
/// data folder so a paused server stays paused after a restart.
/// </summary>
public sealed class AiWorkPause(ServerRuntimeOptions runtime)
{
    public const string FileName = "ai-pause.json";
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly object gate = new();
    private bool? paused;

    private sealed record Stored(bool Paused);

    private string PathName => Path.Combine(runtime.DataDirectory, FileName);

    public bool Paused
    {
        get
        {
            lock (gate)
            {
                paused ??= Load();
                return paused.Value;
            }
        }
    }

    public void Set(bool value)
    {
        lock (gate)
        {
            Directory.CreateDirectory(runtime.DataDirectory);
            var temporary = PathName + ".tmp";
            File.WriteAllText(temporary, JsonSerializer.Serialize(new Stored(value), Json));
            File.Move(temporary, PathName, overwrite: true);
            paused = value;
        }
    }

    private bool Load()
    {
        try
        {
            return File.Exists(PathName) && (JsonSerializer.Deserialize<Stored>(File.ReadAllText(PathName), Json)?.Paused ?? false);
        }
        catch (Exception exception) when (exception is JsonException or IOException or UnauthorizedAccessException)
        {
            return false;
        }
    }
}
