using Tarven.Contracts;
using Tarven.Linux.Core.Management;
using Tarven.Linux.Core.Playback;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Threading;
using static Tarven.Linux.Management.AdminScope;
using static Tarven.Linux.Settings.SettingsRows;

namespace Tarven.Linux.Management;

/// <summary>The owner's own model file and own home-network service, for speech and translation.</summary>
public static class AiForms
{
    /// <summary>What the server runs on and a hint when it is slow for this ("server-hardware-v1").</summary>
    public static void Hardware(StackPanel panel, ServerHardwareInfo? hardware, string? advice, bool summary)
    {
        if (summary && hardware is not null)
            panel.Children.Add(new TextBlock { Text = "This server: " + hardware.Summary, TextWrapping = Avalonia.Media.TextWrapping.Wrap });
        if (!string.IsNullOrWhiteSpace(advice)) panel.Children.Add(Note(advice));
    }

    /// <summary>One model to choose, marked "Recommended here", with its time per episode and a warning when too big.</summary>
    public static RadioButton ModelChoice(SpeechModelChoice entry, string group, bool chosen, Action select)
    {
        var text = new StackPanel
        {
            Spacing = 2,
            Children =
            {
                new TextBlock { Text = ModelChoiceText.Heading(entry), FontWeight = ModelChoiceText.IsRecommended(entry) ? Avalonia.Media.FontWeight.SemiBold : Avalonia.Media.FontWeight.Normal, TextWrapping = Avalonia.Media.TextWrapping.Wrap },
                new TextBlock { Text = entry.Description, Classes = { "subdued" }, FontSize = 12, TextWrapping = Avalonia.Media.TextWrapping.Wrap },
            },
        };
        if (ModelChoiceText.Warning(entry) is { } warning)
            text.Children.Add(new TextBlock { Text = warning, Foreground = new Avalonia.Media.SolidColorBrush(Avalonia.Media.Color.Parse("#FFB36B")), FontSize = 12, TextWrapping = Avalonia.Media.TextWrapping.Wrap });
        var radio = new RadioButton { GroupName = group, Content = text, IsChecked = chosen };
        AutomationProperties.SetName(radio, entry.Label);
        radio.IsCheckedChanged += (_, _) => { if (radio.IsChecked == true) select(); };
        return radio;
    }

    public static Expander OwnModel(string hint, Func<string, Task> download)
    {
        var address = new TextBox { PlaceholderText = "https://huggingface.co/…", MinWidth = 320 };
        AutomationProperties.SetName(address, "Model File Address");
        var start = Button("Download Model File", () => string.IsNullOrWhiteSpace(address.Text) ? Task.CompletedTask : download(address.Text.Trim()));
        return new Expander
        {
            Header = "Use Your Own Model File",
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Content = new StackPanel
            {
                Spacing = 8,
                Children = { Note(hint + " Tarven checks only that it is a model file; it replaces the model above."), new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { address, start } } },
            },
        };
    }

    public static Expander Service(AiServiceSettings service, string hint, string modelPlaceholder, Func<UpdateAiServiceRequest, Task> save)
    {
        var use = new CheckBox { Content = "Use this service instead of Tarven's model", IsChecked = service.Mode == AiEngineMode.Service };
        var address = new TextBox { PlaceholderText = "http://192.168.1.20:11434", Text = service.Address ?? "", MinWidth = 320 };
        var model = new TextBox { PlaceholderText = modelPlaceholder, Text = service.Model ?? "", MinWidth = 200 };
        var key = new TextBox { PlaceholderText = service.HasKey ? "Saved; type to replace" : "Optional", PasswordChar = '•', MinWidth = 200 };
        AutomationProperties.SetName(address, "Service Address");
        AutomationProperties.SetName(model, "Model Name");
        AutomationProperties.SetName(key, "Key");
        UpdateAiServiceRequest Request(bool removeKey) => new(use.IsChecked == true ? AiEngineMode.Service : AiEngineMode.BuiltIn,
            string.IsNullOrWhiteSpace(address.Text) ? null : address.Text.Trim(), string.IsNullOrWhiteSpace(model.Text) ? null : model.Text.Trim(),
            removeKey || string.IsNullOrWhiteSpace(key.Text) ? null : key.Text.Trim(), removeKey);
        var buttons = Buttons(Button("Save Service", () => save(Request(false)), "primary"));
        if (service.HasKey) buttons.Children.Add(Button("Forget Key", () => save(Request(true))));
        return new Expander
        {
            Header = "Use Your Own Service",
            IsExpanded = service.Mode == AiEngineMode.Service,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Content = new StackPanel
            {
                Spacing = 8,
                Children =
                {
                    Note(hint), use,
                    Row("Address", null, address), Row("Model", null, model), Row("Key", null, key),
                    Note("Only addresses in your home network are used: this computer, another one at home, or one reached through Tailscale. The key stays on the server."),
                    buttons,
                },
            },
        };
    }
}

internal static class TranslationText
{
    public static bool Running(TranslationJobStatus? job) => job?.State is TranslationJobState.Waiting or TranslationJobState.Translating or TranslationJobState.Saving;

    public static string Line(TranslationJobStatus job)
    {
        var percent = (int)Math.Round(job.Progress * 100);
        return job.State switch
        {
            TranslationJobState.Waiting => "Waiting for the server…",
            TranslationJobState.Translating => job.PausedForPlayback ? $"Paused while someone watches · {percent} % translated" : $"Translating… {percent} %",
            TranslationJobState.Saving => "Saving the subtitles…",
            TranslationJobState.Done => job.Message ?? "Saved.",
            TranslationJobState.Failed => job.Message ?? "The server couldn't translate these subtitles.",
            _ => "Stopped.",
        };
    }
}

/// <summary>Server › Translation for the owner: llama.cpp with a small Qwen model, an own model file or an own service.</summary>
public static class ServerTranslationSection
{
    public static async Task<Control> BuildAsync(AdminScope scope)
    {
        var problem = Message();
        ServerTranslationSettings? settings = null;
        await scope.RunAsync(async () => settings = await scope.Client.ServerTranslationAsync(), problem);
        if (settings is null) return Section("Translation", Block(problem));
        var panel = Block();
        var choice = ModelChoiceText.Preselected(settings.Models, "qwen3.5-2b");
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
        async Task Act(Func<Task<ServerTranslationSettings>> action)
        {
            ServerTranslationSettings? value = null;
            if (await scope.RunAsync(async () => value = await action(), problem) && value is not null) Render(value);
        }
        void Render(ServerTranslationSettings value)
        {
            settings = value;
            panel.Children.Clear();
            panel.Children.Add(Note("The server translates subtitles into another language with a small Qwen model and llama.cpp, the same on every system. Text stays in memory; only the finished subtitles are kept, as “Translated”."));
            AiForms.Hardware(panel, value.Hardware, value.Advice, summary: !scope.Client.Library.Supports(ServerFeatures.ServerSpeech));
            if (value.Service.Mode == AiEngineMode.Service)
            {
                panel.Children.Add(new TextBlock { Text = $"Using your own service at {value.Service.Address}{(value.Service.Model is { } name ? " · " + name : "")}.", TextWrapping = Avalonia.Media.TextWrapping.Wrap });
            }
            else if (!value.Available)
            {
                panel.Children.Add(Note("llama.cpp isn't beside this server. Servers from now on bring their own; until then you can use your own service below."));
            }
            else if (value.Downloading is { } download)
            {
                panel.Children.Add(new ProgressBar { Minimum = 0, Maximum = Math.Max(1, download.TotalBytes), Value = download.ReceivedBytes, Height = 6 });
                panel.Children.Add(Note($"Downloading the {(download.Name == "own" ? "model file" : "model")}… {SpeechText.Bytes(download.ReceivedBytes)}"));
                panel.Children.Add(Buttons(Button("Stop Download", () => Act(scope.Client.RemoveTranslationModelAsync))));
            }
            else if (value.Model is { } model)
            {
                var label = model == "own" ? "Your own model file" : value.Models.FirstOrDefault(entry => entry.Name == model)?.Label ?? model;
                panel.Children.Add(new TextBlock { Text = $"Model: {label} · {SpeechText.Bytes(value.ModelBytes)}" });
                panel.Children.Add(Buttons(Button("Remove Model", async () =>
                {
                    if (await scope.Sheets.ConfirmAsync("Remove the translation model?", "Translation stays off until a model is downloaded again. Subtitles already translated stay.", "Remove Model", destructive: true))
                        await Act(scope.Client.RemoveTranslationModelAsync);
                }, "destructive")));
            }
            else
            {
                foreach (var entry in value.Models)
                    panel.Children.Add(AiForms.ModelChoice(entry, "translation-model", entry.Name == choice, () => choice = entry.Name));
                panel.Children.Add(Buttons(Button("Download Model", () => Act(() => scope.Client.DownloadTranslationModelAsync(choice)), "primary")));
            }
            if (value.DownloadError is { } error) panel.Children.Add(Note(error));
            if (value.Available && value.Service.Mode == AiEngineMode.BuiltIn && value.Downloading is null)
                panel.Children.Add(AiForms.OwnModel("The address of a GGUF model file for llama.cpp, such as another Qwen from Hugging Face.",
                    address => Act(() => scope.Client.DownloadTranslationModelAsync(null, address))));
            panel.Children.Add(AiForms.Service(value.Service,
                "An OpenAI-compatible service such as Ollama, LM Studio or llama.cpp's server, at an address in your home network, for example http://192.168.1.20:11434 with the model qwen3.5:2b.",
                "qwen3.5:2b", request => Act(() => scope.Client.SaveTranslationServiceAsync(request))));
            foreach (var job in value.Jobs.Where(TranslationText.Running))
            {
                var cancel = Button("Cancel", async () =>
                {
                    if (await scope.RunAsync(() => scope.Client.CancelTranslationAsync(job.MediaId), problem)) await Act(scope.Client.ServerTranslationAsync);
                });
                panel.Children.Add(new DockPanel
                {
                    Children =
                    {
                        cancel.Also(b => DockPanel.SetDock(b, Dock.Right)),
                        new TextBlock { Text = $"Translating {job.Title} · {TranslationText.Line(job)}", VerticalAlignment = VerticalAlignment.Center },
                    },
                });
            }
            panel.Children.Add(problem);
        }
        Render(settings);
        // Only downloads and jobs need following; a form being typed in is not rebuilt meanwhile.
        timer.Tick += async (_, _) =>
        {
            if (settings?.Downloading is null && settings?.Jobs.Any(TranslationText.Running) != true) return;
            try { Render(await Core.Api.TarvenApi.InBackgroundAsync(() => scope.Client.ServerTranslationAsync())); }
            catch (Core.Api.TarvenApiException) { }
        };
        var section = Section("Translation", panel);
        section.AttachedToVisualTree += (_, _) => timer.Start();
        section.DetachedFromVisualTree += (_, _) => timer.Stop();
        return section;
    }
}

/// <summary>
/// Edit Metadata › Subtitles › Translate Subtitles: one of the title's subtitle tracks into another
/// language, on the server in the background. The result is saved as "… · Translated".
/// </summary>
public sealed class TranslationPanel : StackPanel
{
    private readonly AdminScope scope;
    private readonly Guid mediaId;
    private readonly ComboBox target = new() { MinWidth = 160 };
    private readonly ComboBox tracks = new() { MinWidth = 220 };
    private readonly TextBlock problem = Message();
    private readonly DispatcherTimer poll = new() { Interval = TimeSpan.FromSeconds(2) };
    private readonly Func<Task> reloadSubtitles;
    private List<LiveSubtitleTrack> subtitleTracks = [];

    public TranslationPanel(AdminScope scope, Guid mediaId, Func<Task> reloadSubtitles)
    {
        this.scope = scope;
        this.mediaId = mediaId;
        this.reloadSubtitles = reloadSubtitles;
        Spacing = 8;
        AutomationProperties.SetName(target, "Translate Into");
        AutomationProperties.SetName(tracks, "Subtitles to Translate");
        target.ItemsSource = SubtitleLanguages.Choices.Select(SubtitleLanguages.Name).ToList();
        target.SelectedIndex = Math.Max(0, SubtitleLanguages.Choices.ToList().IndexOf(System.Globalization.CultureInfo.CurrentCulture.TwoLetterISOLanguageName));
        poll.Tick += async (_, _) =>
        {
            using (Core.Api.TarvenApi.Background()) await RefreshAsync();
        };
        DetachedFromVisualTree += (_, _) => poll.Stop();
        Children.Add(Note("Checking the server's translation…"));
        _ = StartAsync();
    }

    private async Task StartAsync()
    {
        MediaTranslationResponse? state = null;
        if (!await scope.RunAsync(async () => state = await scope.Client.MediaTranslationAsync(mediaId), problem) || state is null)
        {
            Children.Clear();
            Children.Add(problem);
            return;
        }
        if (state is { Available: true, Ready: true }) await LoadTracksAsync();
        Show(state);
    }

    private async Task LoadTracksAsync()
    {
        if (scope.Session.Library is not { } library) return;
        var playback = new PlaybackClient(scope.Session.Api, library.Client);
        try
        {
            var ticket = await playback.StartAsync(mediaId, CancellationToken.None);
            try { subtitleTracks = [.. (await playback.SubtitlesAsync(ticket, CancellationToken.None)).Where(track => track.Supported)]; }
            finally { await playback.RevokeAsync(ticket.Id, CancellationToken.None); }
        }
        catch (Core.Api.TarvenApiException)
        {
            subtitleTracks = [];
        }
        tracks.ItemsSource = subtitleTracks.Select(track => string.Join(" · ", new[] { track.Title, track.Language }.Where(part => !string.IsNullOrWhiteSpace(part))) is { Length: > 0 } name ? name : "Subtitles").ToList();
        tracks.SelectedIndex = subtitleTracks.Count > 0 ? 0 : -1;
    }

    private async Task RefreshAsync()
    {
        try
        {
            var state = await scope.Client.MediaTranslationAsync(mediaId);
            if (!TranslationText.Running(state.Job)) await reloadSubtitles();
            Show(state);
        }
        catch (Core.Api.TarvenApiException) { }
    }

    private void Show(MediaTranslationResponse state)
    {
        Children.Clear();
        Children.Add(new TextBlock { Text = "Translate Subtitles", FontWeight = Avalonia.Media.FontWeight.SemiBold });
        if (!state.Available || !state.Ready)
        {
            poll.Stop();
            Children.Add(Note(state.Available
                ? "Download a translation model first: Server › Translation."
                : "This server has no translation engine yet. The owner can use their own service in Server › Translation."));
            return;
        }
        if (TranslationText.Running(state.Job))
        {
            Children.Add(new ProgressBar { Minimum = 0, Maximum = 1, Value = state.Job!.Progress, Height = 6 });
            Children.Add(Note(TranslationText.Line(state.Job)));
            Children.Add(Buttons(Button("Stop", async () =>
            {
                if (await scope.RunAsync(() => scope.Client.CancelTranslationAsync(mediaId), problem)) await RefreshAsync();
            })));
            Children.Add(problem);
            poll.Start();
            return;
        }
        poll.Stop();
        if (state.Job is { } finished) Children.Add(Note(TranslationText.Line(finished)));
        var translate = Button("Translate", () =>
        {
            if (tracks.SelectedIndex < 0 || tracks.SelectedIndex >= subtitleTracks.Count) return Task.CompletedTask;
            var track = subtitleTracks[tracks.SelectedIndex];
            var source = track.Language is { Length: >= 2 } code ? code[..2] : null;
            return BeginAsync(new StartTranslationRequest(track.Index, SubtitleLanguages.Choices[Math.Max(0, target.SelectedIndex)], source));
        }, "primary");
        translate.IsEnabled = subtitleTracks.Count > 0;
        Children.Add(new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 10,
            Children = { new TextBlock { Text = "Subtitles", VerticalAlignment = VerticalAlignment.Center }, tracks, new TextBlock { Text = "Into", VerticalAlignment = VerticalAlignment.Center }, target, translate },
        });
        Children.Add(Note("The server translates in the background and pauses while anyone watches. The translation keeps the original's times and is saved beside it; the original stays."));
        Children.Add(problem);
    }

    private async Task BeginAsync(StartTranslationRequest request)
    {
        MediaTranslationResponse? state = null;
        if (await scope.RunAsync(async () => state = await scope.Client.StartTranslationAsync(mediaId, request), problem) && state is not null) Show(state);
    }
}
