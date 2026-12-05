using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Tarven.Contracts;
using Tarven.Linux.Core.Management;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Management;
using static Tarven.Linux.Management.AdminScope;
using static Tarven.Linux.Settings.SettingsRows;

namespace Tarven.Linux.Library;

/// <summary>
/// The Mac's AITaskStartSheet ("ai-tasks-v1"): a title menu's "Translate Subtitles…" or "Write Subtitles
/// from Speech…" for a movie, an episode, a season or a whole series. The work waits its turn on the
/// server and is followed in Settings › AI Subtitles.
/// </summary>
public sealed class AiTaskStartSheet : UserControl
{
    private readonly AdminScope scope;
    private readonly Guid mediaId;
    private readonly int? seasonNumber;
    private readonly bool isSeries;
    private readonly Action openSettings;
    private readonly StackPanel form = new() { Spacing = 0 };
    private readonly TextBlock problem = Message();
    private readonly Button start = new() { Content = "Start", Classes = { "primary" }, IsDefault = true };
    private readonly Button cancel = new() { Content = "Cancel", Classes = { "chip" }, IsCancel = true };
    private bool anySource;
    private bool again;
    private bool working;
    private StartAiTaskResponse? queued;

    public AiTaskStartSheet(AdminScope scope, CatalogItemSummary item, int? seasonNumber, AiTaskKind kind, Action openSettings)
    {
        ArgumentNullException.ThrowIfNull(scope);
        ArgumentNullException.ThrowIfNull(item);
        this.scope = scope;
        mediaId = item.Id;
        this.seasonNumber = seasonNumber;
        isSeries = item.Kind == MediaKind.Series;
        this.openSettings = openSettings;
        Kind = kind;
        Language = AiTaskText.PreferredLanguage();
        if (kind == AiTaskKind.Translate) Language = AiTaskText.TranslationTarget(Language, Source);
        start.Click += async (_, _) =>
        {
            if (queued is not null) scope.Sheets.Close(true);
            else await StartAsync();
        };
        cancel.Click += (_, _) => scope.Sheets.Close(queued is not null);
        Content = new StackPanel
        {
            Spacing = 12,
            Width = 500,
            Children =
            {
                new TextBlock { Text = kind == AiTaskKind.Translate ? "Translate Subtitles" : "Subtitles from Speech", FontSize = 18, FontWeight = FontWeight.Bold },
                new TextBlock { Text = seasonNumber is { } season ? $"{item.Title} · Season {season}" : item.Title, Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap },
                form,
                problem,
                new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, HorizontalAlignment = HorizontalAlignment.Right, Children = { cancel, start } },
            },
        };
        Render();
    }

    public AiTaskKind Kind { get; }

    /// <summary>"Into" for a translation, the spoken language for speech.</summary>
    public string Language { get; private set; }

    public string Source { get; private set; } = "en";

    public TranslationQuality Quality { get; private set; } = TranslationQuality.Fast;

    /// <summary>What Start sends to the server.</summary>
    public StartAiTaskRequest Request => AiTaskText.StartRequest(mediaId, Kind, Language, seasonNumber, anySource, Source, again, Quality);

    private void Render()
    {
        form.Children.Clear();
        IReadOnlyList<(string Value, string Label)> languages = [.. PlaybackPreferences.LanguageChoices.Select(choice => (choice.Code, choice.Label))];
        if (queued is { } answer)
        {
            form.Children.Add(Padded(new TextBlock { Text = AiTaskText.Queued(answer), TextWrapping = TextWrapping.Wrap }));
            var open = new Button { Content = "Open AI Subtitles", Classes = { "chip" } };
            open.Click += (_, _) =>
            {
                scope.Sheets.Close(true);
                openSettings();
            };
            form.Children.Add(Padded(Buttons(open)));
        }
        else
        {
            if (Kind == AiTaskKind.Translate)
            {
                form.Children.Add(Toggle("Translate from Any Language", null, anySource, value => { anySource = value; Render(); }));
                if (!anySource) form.Children.Add(Choice("From", null, languages, Source, value => { Source = value; Update(); }));
                form.Children.Add(Choice("Into", null, languages, Language, value => { Language = value; Update(); }));
                form.Children.Add(Choice("Quality", "Accurate keeps names and forms of address the same, at about half the speed.",
                    [(TranslationQuality.Fast, "Fast"), (TranslationQuality.Accurate, "Accurate")], Quality, value => Quality = value));
                form.Children.Add(Padded(Note("Uses the title's own subtitles in that language, full ones before forced or hearing-impaired ones.")));
            }
            else
            {
                form.Children.Add(Choice("Spoken Language", null, languages, Language, value => Language = value));
            }
            form.Children.Add(Toggle("Also Titles That Have These Subtitles", null, again, value => again = value));
            form.Children.Add(Padded(Note(isSeries || seasonNumber is not null
                ? "Each episode waits its turn. The work pauses while anyone watches."
                : "The work waits its turn and pauses while anyone watches.")));
        }
        Update();
    }

    private void Update()
    {
        start.Content = queued is null ? working ? "Starting…" : "Start" : "Done";
        start.IsEnabled = queued is not null || (!working && AiTaskText.CanStart(Kind, anySource, Source, Language));
        cancel.IsVisible = queued is null;
    }

    private async Task StartAsync()
    {
        if (!AiTaskText.CanStart(Kind, anySource, Source, Language)) return;
        working = true;
        Update();
        StartAiTaskResponse? answer = null;
        var request = Request;
        if (await scope.RunAsync(async () => answer = await scope.Client.StartAiTaskAsync(request), problem) && answer is not null) queued = answer;
        working = false;
        Render();
    }
}
