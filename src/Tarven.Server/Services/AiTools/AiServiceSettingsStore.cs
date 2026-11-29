using System.Text.Json;
using Tarven.Contracts;

namespace Tarven.Server.Services.AiTools;

/// <summary>What an engine uses: Tarven's own, or the owner's service with its key.</summary>
public sealed record AiServiceConfiguration(AiEngineMode Mode, Uri? Address, string? Model, string? ApiKey)
{
    public bool UsesService => Mode == AiEngineMode.Service && Address is not null;

    public AiServiceSettings Public => new(Mode, Address?.ToString(), Model, !string.IsNullOrEmpty(ApiKey));
}

/// <summary>
/// The owner's own services for speech and translation in <c>ai-services.json</c>; their keys live in
/// private files under <c>Secrets/</c> and are never sent to a client.
/// </summary>
public sealed class AiServiceSettingsStore(ServerRuntimeOptions runtime)
{
    public const string Speech = "speech";
    public const string Translation = "translation";
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly object gate = new();
    private ServerHardwareInfo? hardware;

    /// <summary>What this server runs on ("server-hardware-v1"); read once.</summary>
    public ServerHardwareInfo Hardware => hardware ??= ServerHardware.Describe(runtime);

    private string SettingsPath => Path.Combine(runtime.DataDirectory, "ai-services.json");
    private string KeyPath(string engine) => Path.Combine(runtime.DataDirectory, "Secrets", $"{engine}-service-key");

    public AiServiceConfiguration Load(string engine)
    {
        lock (gate)
        {
            var stored = Read()?.GetValueOrDefault(engine);
            var address = HomeNetworkGuard.TryParse(stored?.Address, out var parsed) ? parsed : null;
            var key = File.Exists(KeyPath(engine)) ? File.ReadAllText(KeyPath(engine)).Trim() : null;
            return new AiServiceConfiguration(stored?.Mode ?? AiEngineMode.BuiltIn, address, stored?.Model, string.IsNullOrEmpty(key) ? null : key);
        }
    }

    /// <summary>Saves an engine's service; the address must be in the home network.</summary>
    public async Task SaveAsync(string engine, UpdateAiServiceRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        Uri? address = null;
        if (!string.IsNullOrWhiteSpace(request.Address))
        {
            if (!HomeNetworkGuard.TryParse(request.Address, out var parsed))
                throw new MetadataException("invalid_service_address", "Enter the service's address, such as http://192.168.1.20:11434.", StatusCodes.Status400BadRequest);
            if (!await HomeNetworkGuard.PointsHomeAsync(parsed, cancellationToken))
                throw new MetadataException("service_not_home", "Only a service in your home network can be used: this computer, another one at home, or one reached through Tailscale.", StatusCodes.Status400BadRequest);
            address = parsed;
        }
        if (request.Mode == AiEngineMode.Service && address is null)
            throw new MetadataException("service_address_required", "Enter the service's address first.", StatusCodes.Status400BadRequest);
        var model = string.IsNullOrWhiteSpace(request.Model) ? null : request.Model.Trim();
        if (model is { Length: > 200 })
            throw new MetadataException("invalid_service_model", "The model name is too long.", StatusCodes.Status400BadRequest);
        var key = request.ApiKey?.Trim();
        if (key is { Length: > 512 } || (key?.Any(char.IsControl) ?? false))
            throw new MetadataException("invalid_service_key", "The key is not valid.", StatusCodes.Status400BadRequest);
        lock (gate)
        {
            var all = Read() ?? [];
            all[engine] = new StoredService(request.Mode, address?.ToString(), model);
            SubtitleProviderSettingsStore.AtomicWrite(SettingsPath, JsonSerializer.Serialize(all, JsonOptions));
            if (request.RemoveKey && File.Exists(KeyPath(engine))) File.Delete(KeyPath(engine));
            else if (!string.IsNullOrEmpty(key)) SubtitleProviderSettingsStore.AtomicWrite(KeyPath(engine), key);
        }
    }

    private Dictionary<string, StoredService>? Read()
    {
        if (!File.Exists(SettingsPath)) return null;
        try { return JsonSerializer.Deserialize<Dictionary<string, StoredService>>(File.ReadAllText(SettingsPath), JsonOptions); }
        catch (JsonException) { return null; }
    }

    private sealed record StoredService(AiEngineMode Mode, string? Address, string? Model);
}
