using Tarven.Contracts;
using Tarven.Linux.Core.Library;
using Tarven.Linux.Core.Settings;

namespace Tarven.Linux.Core.AiHelper;

/// <summary>
/// The AI helper for the window: it runs the worker while a profile is open and the person turned it
/// on, and keeps the models, their downloads and the last catalog the server sent. Only on a server
/// with "ai-helper-v1".
/// </summary>
public sealed class AiHelperHost : ObservableObject, IDisposable
{
    private readonly ISettingsStore store;
    private readonly Func<bool> playing;
    private readonly Func<IAiHelperTransport, AiHelperWorker> createWorker;
    private readonly Dictionary<string, long> downloading = [];
    private CancellationTokenSource? running;
    private LibraryClient? client;
    private AiHelperWorker? worker;
    private IReadOnlyList<AiHelperModel> catalog = [];
    private string? downloadProblem;

    /// <param name="playing">Whether Tarven plays something on this PC now; the helper waits meanwhile.</param>
    /// <param name="createWorker">Makes the worker for a connection; tests pass one with fake engines.</param>
    public AiHelperHost(ISettingsStore store, AiModelStore models, IPowerSupply power, Func<bool> playing,
        Func<IAiHelperTransport, AiHelperWorker>? createWorker = null)
    {
        this.store = store;
        AiTools.MaximumCores = AiHelperPreferences.Load(store).MaximumCores;
        Models = models;
        Power = power;
        this.playing = playing;
        this.createWorker = createWorker ?? (transport => new AiHelperWorker(transport, models,
            AiTools.Llama is { } llama ? new LlamaChatEngine(llama) : null,
            AiTools.Whisper is { } whisper ? new WhisperSpeechEngine(whisper) : null,
            PauseReason));
    }

    public AiModelStore Models { get; }

    public IPowerSupply Power { get; }

    /// <summary>This build brings whisper.cpp and llama.cpp beside the app.</summary>
    public static bool ToolsAvailable => AiTools.Whisper is not null || AiTools.Llama is not null;

    public AiHelperPreferences Preferences
    {
        get => AiHelperPreferences.Load(store);
        set
        {
            value.Save(store);
            AiTools.MaximumCores = value.MaximumCores;
            OnPropertyChanged();
            Restart();
        }
    }

    /// <summary>Why the helper doesn't take work now, or null.</summary>
    public string? PauseReason() => AiHelperPause.Reason(Preferences, Power, playing());

    /// <summary>The running worker, while the helper is on and a profile is open.</summary>
    public AiHelperWorker? Worker
    {
        get => worker;
        private set => SetProperty(ref worker, value);
    }

    /// <summary>The models the server offers, from its last answer.</summary>
    public IReadOnlyList<AiHelperModel> Catalog
    {
        get => catalog;
        private set => SetProperty(ref catalog, value);
    }

    /// <summary>The state line for Settings › AI Helper.</summary>
    public string State => Worker?.State ?? (Preferences.Enabled ? "Waiting for a profile to be open." : "Off.");

    /// <summary>Bytes received of each model being downloaded, by name.</summary>
    public IReadOnlyDictionary<string, long> Downloading => downloading;

    public string? DownloadProblem
    {
        get => downloadProblem;
        private set => SetProperty(ref downloadProblem, value);
    }

    /// <summary>A profile opened or closed; the worker follows it.</summary>
    public void Attach(LibraryClient? opened)
    {
        client = opened is not null && opened.Supports(ServerFeatures.AiHelper) ? opened : null;
        Restart();
    }

    private void Restart()
    {
        running?.Cancel();
        running = null;
        if (Worker is { } old) old.PropertyChanged -= OnWorkerChanged;
        Worker = null;
        OnPropertyChanged(nameof(State));
        if (client is not { } open || !Preferences.Enabled) return;
        var created = createWorker(new ServerAiHelperTransport(open));
        created.PropertyChanged += OnWorkerChanged;
        Worker = created;
        var stop = new CancellationTokenSource();
        running = stop;
        // Off the interface thread: building the sound for whisper.cpp takes a moment.
        _ = Task.Run(() => created.RunAsync(stop.Token));
        OnPropertyChanged(nameof(State));
    }

    private void OnWorkerChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(AiHelperWorker.State)) OnPropertyChanged(nameof(State));
        if (e.PropertyName == nameof(AiHelperWorker.Catalog) && sender is AiHelperWorker source && source.Catalog.Count > 0) Catalog = source.Catalog;
    }

    /// <summary>Downloads a model, checked by its exact size and SHA-256.</summary>
    public async Task DownloadAsync(AiHelperModel model)
    {
        if (downloading.ContainsKey(model.Name)) return;
        downloading[model.Name] = 0;
        DownloadProblem = null;
        OnPropertyChanged(nameof(Downloading));
        try
        {
            await Models.DownloadAsync(model, new Progress<long>(received =>
            {
                downloading[model.Name] = received;
                OnPropertyChanged(nameof(Downloading));
            }), CancellationToken.None);
        }
        catch (Exception failure) when (failure is ModelVerificationException or HttpRequestException or IOException or UnauthorizedAccessException or TaskCanceledException)
        {
            DownloadProblem = failure is ModelVerificationException ? failure.Message : $"{model.Label} couldn't be downloaded. Check the connection and try again.";
        }
        finally
        {
            downloading.Remove(model.Name);
            OnPropertyChanged(nameof(Downloading));
        }
    }

    public void Remove(AiHelperModel model)
    {
        try
        {
            Models.Remove(model.Kind, model.Name);
        }
        catch (Exception failure) when (failure is IOException or UnauthorizedAccessException)
        {
            DownloadProblem = $"{model.Label} couldn't be removed.";
        }
        OnPropertyChanged(nameof(Downloading));
    }

    public void Dispose()
    {
        running?.Cancel();
        running = null;
    }
}
