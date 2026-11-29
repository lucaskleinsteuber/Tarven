using System.Text.Json;
using Tarven.Contracts;

namespace Tarven.Server.Services;

/// <summary>
/// The household's languages, chosen once while setting the server up ("household-languages-v1"):
/// the audio and subtitles a new app starts with. Each app keeps its own choice afterwards; this
/// is only where it starts. Kept in household-languages.json in the data folder.
/// </summary>
public sealed class HouseholdLanguagesStore(ServerRuntimeOptions runtime)
{
    public const string FileName = "household-languages.json";
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly object gate = new();

    private string Path => System.IO.Path.Combine(runtime.DataDirectory, FileName);

    public HouseholdLanguages Read()
    {
        lock (gate)
        {
            try
            {
                var info = new FileInfo(Path);
                if (!info.Exists || info.LinkTarget is not null || info.Length > 4096) return new(null, null);
                var saved = JsonSerializer.Deserialize<HouseholdLanguages>(File.ReadAllText(info.FullName), Json);
                return saved is null ? new(null, null) : Normalized(saved);
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or JsonException)
            {
                return new(null, null);
            }
        }
    }

    public HouseholdLanguages Update(HouseholdLanguages requested)
    {
        if (!Valid(requested.Audio, allowOff: false) || !Valid(requested.Subtitles, allowOff: true))
            throw new AccountException("invalid_language", "Choose a language by its two letters, such as \"de\".", 400);
        var languages = Normalized(requested);
        lock (gate)
        {
            PrivateFilePermissions.CreatePrivateDirectory(runtime.DataDirectory);
            var temporary = Path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            using (var file = PrivateFilePermissions.OpenNewPrivateFile(temporary))
                JsonSerializer.Serialize(file, languages, Json);
            File.Move(temporary, Path, overwrite: true);
        }
        return languages;
    }

    private static HouseholdLanguages Normalized(HouseholdLanguages languages) => new(
        Valid(languages.Audio, false) ? languages.Audio?.ToLowerInvariant() : null,
        Valid(languages.Subtitles, true) ? languages.Subtitles?.ToLowerInvariant() : null);

    /// <summary>Null (the original sound, or automatic subtitles), two letters, or "off" for subtitles.</summary>
    private static bool Valid(string? value, bool allowOff) =>
        value is null || value.Length == 2 && value.All(char.IsAsciiLetter) || allowOff && value == "off";
}
