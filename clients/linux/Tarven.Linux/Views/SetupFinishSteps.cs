using Tarven.Contracts;
using Tarven.Linux.Core.Flow;
using Tarven.Linux.Core.Hosting;
using Tarven.Linux.Core.Platform;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Core.Settings;
using Tarven.Linux.Management;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;

namespace Tarven.Linux.Views;

/// <summary>
/// The short steps after Your Media on a PC that hosts the server: when the server runs, the
/// household's languages, and the AI subtitle models that suit this machine. Each can be skipped.
/// </summary>
public sealed partial class SetupFinishView
{
    private readonly ISettingsStore? settings;
    private readonly IHostingSystem? hosting;

    /// <summary>The step showing now.</summary>
    internal SetupStep Step { get; private set; }

    /// <summary>Hosting on this PC as its owner: the steps for power, languages and AI subtitles come first.</summary>
    private bool OffersHostSteps => flow.Mode == OperatingMode.Host && session.Profile?.User.Role == UserRole.Owner;

    /// <summary>Shows the step after <paramref name="finishedStep"/>.</summary>
    internal void After(SetupStep finishedStep)
    {
        var steps = flow.Guide.Steps(flow.Mode, session.Capabilities);
        var index = steps.ToList().IndexOf(finishedStep);
        foreach (var next in steps.Skip(index + 1))
        {
            switch (next)
            {
                case SetupStep.Power when OffersHostSteps && settings is not null:
                    ShowPower();
                    return;
                case SetupStep.Languages when OffersHostSteps && session.Capabilities.Contains(ServerFeatures.HouseholdLanguages):
                    ShowLanguages();
                    return;
                case SetupStep.AiSubtitles when OffersHostSteps && session.Capabilities.Contains(ServerFeatures.SubtitleTranslation):
                    _ = ShowAiAsync();
                    return;
                case SetupStep.People when OffersPeople:
                    ShowPeople();
                    return;
                case SetupStep.Done:
                    ShowDone();
                    return;
            }
        }
        ShowDone();
    }

    private StackPanel StepPage(string symbol, string title, string detail, Control body, SetupStep step, Func<Task>? save, string saveLabel = "Continue")
    {
        var go = new Button { Content = saveLabel, Classes = { "primary" }, HorizontalAlignment = HorizontalAlignment.Center, MinWidth = 180, IsDefault = true };
        AutomationProperties.SetName(go, saveLabel);
        go.Click += async (_, _) =>
        {
            go.IsEnabled = false;
            if (save is not null) await save();
            go.IsEnabled = true;
            After(step);
        };
        var skip = new Button { Content = "Skip for Now", Classes = { "link" }, HorizontalAlignment = HorizontalAlignment.Center };
        AutomationProperties.SetName(skip, "Skip for Now");
        skip.Click += (_, _) => After(step);
        var page = new StackPanel
        {
            Spacing = 22,
            Children =
            {
                ScreenParts.Symbol(symbol, 50),
                new StackPanel { Spacing = 8, Children = { ScreenParts.Title(title), ScreenParts.Detail(detail) } },
                body,
                new StackPanel { Spacing = 8, Children = { go, skip } },
            },
        };
        Show(page, step);
        return page;
    }

    // Power: a desktop app's server runs while Tarven is open, or also when it is closed, as in Settings › Power.
    private void ShowPower()
    {
        var current = HostingSettings.Read(settings!);
        var keepRunning = current.KeepRunning;
        var problem = AdminScope.Message();
        var whileOpen = WelcomeView.Choice("While Tarven Is Open", "The server stops when you quit Tarven.", "IconTarven", recommended: !keepRunning);
        var always = WelcomeView.Choice("Also When Tarven Is Closed", "Starts when you log in and keeps running in the background.", "IconServer", recommended: keepRunning);
        void Mark()
        {
            whileOpen.Classes.Set("recommended", !keepRunning);
            always.Classes.Set("recommended", keepRunning);
        }
        whileOpen.Click += (_, _) => { keepRunning = false; Mark(); };
        always.Click += (_, _) => { keepRunning = true; Mark(); };
        var awake = new ToggleSwitch { IsChecked = current.KeepAwake, OnContent = "", OffContent = "" };
        AutomationProperties.SetName(awake, "Keep This PC Awake While the Server Runs");
        var body = new StackPanel
        {
            Spacing = 14,
            Children =
            {
                whileOpen,
                always,
                new DockPanel
                {
                    Children =
                    {
                        awake.Also(a => DockPanel.SetDock(a, Dock.Right)),
                        new TextBlock { Text = "Keep this PC awake while the server runs", VerticalAlignment = VerticalAlignment.Center },
                    },
                },
                problem,
            },
        };
        StepPage("IconSleep", "When Should the Server Run?", "Other devices can watch only while it runs and this PC is awake. You can change this in Settings › Power.",
            body, SetupStep.Power, async () =>
            {
                var chosen = new HostingPreferences(keepRunning, keepRunning, awake.IsChecked == true);
                try
                {
                    if (hosting is not null && (chosen.KeepRunning != current.KeepRunning || chosen.StartAtSignIn != current.StartAtSignIn))
                        await hosting.ConfigureBackgroundAsync(chosen.KeepRunning, chosen.StartAtSignIn);
                    HostingSettings.Write(settings!, chosen);
                }
                catch (Exception failure) when (failure is IOException or UnauthorizedAccessException or InvalidOperationException or Tmds.DBus.Protocol.DBusExceptionBase)
                {
                    // The desktop refused starting at login; the server still runs while Tarven is open.
                    HostingSettings.Write(settings!, chosen with { StartAtSignIn = false });
                }
            });
    }

    // Languages: what every new app starts with, and this PC too.
    private void ShowLanguages()
    {
        var playback = settings is null ? new PlaybackPreferences() : PlaybackPreferences.Load(settings);
        (string? Code, string Label)[] sounds = [(null, "Original"), .. PlaybackPreferences.LanguageChoices.Select(choice => ((string?)choice.Code, choice.Label))];
        (string? Code, string Label)[] subtitles = [(null, "When Another Language Is Spoken"), ("off", "Off"), .. PlaybackPreferences.LanguageChoices.Select(choice => ((string?)choice.Code, choice.Label))];
        var audio = playback.DefaultAudioLanguage == "original" ? null : playback.DefaultAudioLanguage;
        string? shown = playback.DefaultSubtitleLanguage == "off" ? null : playback.DefaultSubtitleLanguage;
        var problem = AdminScope.Message();
        var body = new Border
        {
            Classes = { "card" },
            Padding = new Thickness(4, 6),
            Child = new StackPanel
            {
                Children =
                {
                    Settings.SettingsRows.Choice("Sound", "The language a title plays in when it has several.", sounds, audio, value => audio = value),
                    Settings.SettingsRows.Choice("Subtitles", "Which subtitles show by themselves.", subtitles, shown, value => shown = value),
                    problem,
                },
            },
        };
        StepPage("IconSubtitles", "Which Languages Do You Watch In?", "Every new Tarven app at home starts with these. Each person can change them later in Settings › Playback.",
            body, SetupStep.Languages, async () =>
            {
                var chosen = new HouseholdLanguages(audio, shown);
                if (await scope.RunAsync(() => scope.Client.SaveHouseholdLanguagesAsync(chosen), problem) && settings is not null)
                    HouseholdLanguageDefaults.Adopt(settings, chosen);
            });
    }

    // AI Subtitles: what the server runs on, and the models that suit it.
    private async Task ShowAiAsync()
    {
        var problem = AdminScope.Message();
        ServerTranslationSettings? translation = null;
        ServerSpeechSettings? speech = null;
        Show(new StackPanel { Children = { ScreenParts.Detail("Checking what the server runs on…") } }, SetupStep.AiSubtitles);
        await scope.RunAsync(async () =>
        {
            translation = await scope.Client.ServerTranslationAsync();
            if (session.Capabilities.Contains(ServerFeatures.ServerSpeech)) speech = await scope.Client.ServerSpeechAsync();
        }, problem);
        var hardware = translation?.Hardware ?? speech?.Hardware;
        var wantedTranslation = Recommended(translation?.Models, translation?.Model, translation?.Available == true);
        var wantedSpeech = Recommended(speech?.Models, speech?.Model, speech?.Available == true);
        var body = new StackPanel { Spacing = 12 };
        var card = new StackPanel { Spacing = 10 };
        if (hardware is not null) card.Children.Add(new TextBlock { Text = hardware.Summary, FontWeight = FontWeight.SemiBold, TextWrapping = TextWrapping.Wrap });
        if ((translation?.Advice ?? speech?.Advice) is { } advice) card.Children.Add(AdminScope.Note(advice));
        if (wantedSpeech is not null) card.Children.Add(new TextBlock { Text = $"Subtitles from speech: {wantedSpeech.Label} · {AdminScope.Bytes(wantedSpeech.Bytes)}", TextWrapping = TextWrapping.Wrap });
        if (wantedTranslation is not null) card.Children.Add(new TextBlock { Text = $"Translated subtitles: {wantedTranslation.Label} · {AdminScope.Bytes(wantedTranslation.Bytes)}", TextWrapping = TextWrapping.Wrap });
        if (wantedSpeech is null && wantedTranslation is null)
            card.Children.Add(AdminScope.Note(translation?.Model is not null || speech?.Model is not null
                ? "The server already has its models."
                : "This server has nothing to download here. Settings › Server shows its choices."));
        card.Children.Add(AdminScope.Note("Models are downloaded once into the server's data folder and can be removed in Settings › Server. Sound and text stay in memory; only the finished subtitles are kept."));
        body.Children.Add(new Border { Classes = { "card" }, Padding = new Thickness(20, 16), Child = card });
        body.Children.Add(problem);
        var page = StepPage("IconSparkle", "Subtitles With AI", "Tarven can write subtitles from what is said and translate subtitles into your language, on the server itself.",
            body, SetupStep.AiSubtitles, wantedSpeech is null && wantedTranslation is null ? null : async () =>
            {
                await scope.RunAsync(async () =>
                {
                    if (wantedTranslation is not null) await scope.Client.DownloadTranslationModelAsync(wantedTranslation.Name);
                    if (wantedSpeech is not null) await scope.Client.DownloadSpeechModelAsync(wantedSpeech.Name);
                }, problem);
            }, wantedSpeech is null && wantedTranslation is null ? "Continue" : "Download the Recommended Models");
        // "Not Now" says what skipping means here: nothing is downloaded.
        if (page.Children[^1] is StackPanel { Children: [_, Button skip] }) skip.Content = "Not Now";
    }

    /// <summary>The model the server marks as recommended (or its first that fits), unless it has one already.</summary>
    internal static SpeechModelChoice? Recommended(IReadOnlyList<SpeechModelChoice>? models, string? installed, bool available)
    {
        if (!available || installed is not null || models is null) return null;
        return models.FirstOrDefault(model => model.Fit == "recommended")
            ?? (models.Any(model => model.Fit is not null) ? null : models.FirstOrDefault(model => model.Name is "qwen3.5-2b" or "large-v3-turbo-q5_0"));
    }
}
