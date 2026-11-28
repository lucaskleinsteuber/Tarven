namespace Tarven.Server.Services.AiTools;

/// <summary>
/// The AI programs Tarven ships beside its server on every system (whisper.cpp and llama.cpp, both
/// MIT): the Mac app keeps them in Resources/Server/&lt;tool&gt;, the Linux packages in
/// /opt/tarven/&lt;tool&gt; or next to the server. A program installed on the system is the fallback.
/// </summary>
public static class ToolLocator
{
    public static IEnumerable<string> Candidates(string folder, string program, IEnumerable<string> systemPaths)
    {
        var name = OperatingSystem.IsWindows() ? program + ".exe" : program;
        yield return Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", folder, name));
        yield return Path.Combine(AppContext.BaseDirectory, folder, name);
        foreach (var path in systemPaths) yield return path;
    }

    public static string? Locate(string folder, string program, IEnumerable<string> systemPaths) =>
        Candidates(folder, program, systemPaths).FirstOrDefault(File.Exists);
}
