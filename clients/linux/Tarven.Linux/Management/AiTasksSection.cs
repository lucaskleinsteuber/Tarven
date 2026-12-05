using Avalonia.Controls;
using Avalonia.Threading;
using Tarven.Contracts;
using Tarven.Linux.Core.Management;
using Tarven.Linux.Core.Playback;
using static Tarven.Linux.Management.AdminScope;
using static Tarven.Linux.Settings.SettingsRows;

namespace Tarven.Linux.Management;

/// <summary>
/// Settings › AI Subtitles › Tasks ("ai-tasks-v1"), as on the Mac: the titles waiting for subtitles
/// from speech or a translation, Pause All, Clear Finished and, for the owner, rules for new titles.
/// </summary>
public static class AiTasksSection
{
    public const string Title = "Tasks";
    private const int MaxRules = 10;

    public static async Task<Control> BuildAsync(AdminScope scope)
    {
        var problem = Message();
        AiTasksResponse? tasks = null;
        AiTaskRules? rules = null;
        await scope.RunAsync(async () => tasks = await scope.Client.AiTasksAsync(), problem);
        if (scope.IsOwner) await scope.RunAsync(async () => rules = await scope.Client.AiTaskRulesAsync(), problem);
        var list = Block();
        var rulePanel = Block();
        var section = Section(Title,
            Padded(Note("Give a movie, a season or a whole series subtitles from its speech or a translation: start it from a title's menu on the Mac or in the browser. Each title waits its turn here and pauses while anyone watches.")),
            list, scope.IsOwner ? rulePanel : null, Block(problem));

        async Task Load()
        {
            AiTasksResponse? value = null;
            if (await scope.RunAsync(async () => value = await scope.Client.AiTasksAsync(), problem) && value is not null)
            {
                tasks = value;
                RenderTasks();
            }
        }

        void RenderTasks()
        {
            list.Children.Clear();
            if (tasks is not { } current) return;
            list.Children.Add(Note($"Speech: {AiTaskText.Worker(current.SpeechWorker)} · Translation: {AiTaskText.Worker(current.TranslationWorker)}"));
            var buttons = new List<Control>
            {
                Button(current.Paused ? "Resume" : "Pause All", async () =>
                {
                    AiTasksResponse? value = null;
                    if (await scope.RunAsync(async () => value = await scope.Client.SetAiTasksPausedAsync(!current.Paused), problem) && value is not null)
                    {
                        tasks = value;
                        RenderTasks();
                    }
                }),
            };
            if (current.Items.Any(item => !AiTaskText.Active(item)))
                buttons.Add(Button("Clear Finished", async () =>
                {
                    foreach (var item in current.Items.Where(item => !AiTaskText.Active(item)))
                        await scope.RunAsync(() => scope.Client.CancelAiTaskAsync(item.MediaId, item.Kind), problem);
                    await Load();
                }));
            list.Children.Add(Buttons([.. buttons]));
            if (current.Paused) list.Children.Add(Note("Paused: nothing is worked on until you choose Resume."));
            if (current.Preparing > 0) list.Children.Add(Note(current.Preparing == 1 ? "Looking at 1 title…" : $"Looking at {current.Preparing} titles…"));
            if (current.Items.Count == 0 && current.Preparing == 0) list.Children.Add(Note("Nothing to do right now."));
            foreach (var item in current.Items)
            {
                var text = new StackPanel { Spacing = 2 };
                text.Children.Add(new TextBlock { Text = $"{item.Title} · {AiTaskText.What(item)}", TextWrapping = Avalonia.Media.TextWrapping.Wrap });
                if (item.State is "working" or "saving")
                    text.Children.Add(new ProgressBar { Minimum = 0, Maximum = 1, Value = Math.Clamp(item.Progress, 0, 1), Height = 4 });
                if (AiTaskText.Detail(item) is { } detail) text.Children.Add(Note(detail));
                var active = AiTaskText.Active(item);
                var stop = Button(active ? "Stop" : "Remove", async () =>
                {
                    await scope.RunAsync(() => scope.Client.CancelAiTaskAsync(item.MediaId, item.Kind), problem);
                    await Load();
                });
                Avalonia.Automation.AutomationProperties.SetName(stop, $"{(active ? "Stop" : "Remove")} {item.Title}");
                var state = new TextBlock { Text = AiTaskText.State(item), Classes = { "subdued" }, VerticalAlignment = Avalonia.Layout.VerticalAlignment.Center };
                var row = new DockPanel { LastChildFill = true };
                DockPanel.SetDock(stop, Dock.Right);
                DockPanel.SetDock(state, Dock.Right);
                state.Margin = new Avalonia.Thickness(12, 0);
                row.Children.Add(stop);
                row.Children.Add(state);
                row.Children.Add(text);
                list.Children.Add(row);
            }
        }

        async Task SaveRules(IReadOnlyList<AiTaskRule> next)
        {
            AiTaskRules? saved = null;
            if (await scope.RunAsync(async () => saved = await scope.Client.SaveAiTaskRulesAsync(new AiTaskRules(next)), problem) && saved is not null)
            {
                rules = saved;
                RenderRules();
            }
        }

        void RenderRules()
        {
            rulePanel.Children.Clear();
            var current = rules?.Rules ?? [];
            rulePanel.Children.Add(new TextBlock { Text = "For New Titles", FontWeight = Avalonia.Media.FontWeight.SemiBold });
            rulePanel.Children.Add(Note("Rules give movies and episodes that arrive from now on their subtitles by themselves. Titles that have subtitles in that language already are left out."));
            for (var index = 0; index < current.Count; index++)
            {
                var at = index;
                var remove = Button("Remove", () => SaveRules([.. current.Where((_, other) => other != at)]));
                Avalonia.Automation.AutomationProperties.SetName(remove, "Remove This Rule");
                var row = new DockPanel();
                DockPanel.SetDock(remove, Dock.Right);
                row.Children.Add(remove);
                row.Children.Add(new TextBlock { Text = AiTaskText.Rule(current[index]), TextWrapping = Avalonia.Media.TextWrapping.Wrap, VerticalAlignment = Avalonia.Layout.VerticalAlignment.Center });
                rulePanel.Children.Add(row);
            }
            if (current.Count >= MaxRules) return;
            // A new rule: what to do, the languages, the quality and for which new titles.
            var kind = AiTaskKind.Translate;
            var source = "en";
            var target = PlaybackPreferences.LanguageChoices.Any(choice => choice.Code == System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName)
                ? System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName : "en";
            // English into English would refuse to start: "Into" begins at the first other language.
            var into = target != source ? target : PlaybackPreferences.LanguageChoices.First(choice => choice.Code != source).Code;
            var quality = TranslationQuality.Fast;
            var movies = true;
            var episodes = true;
            IReadOnlyList<(string Value, string Label)> languages = [.. PlaybackPreferences.LanguageChoices.Select(choice => (choice.Code, choice.Label))];
            var form = new StackPanel { Spacing = 0 };
            void RenderForm()
            {
                form.Children.Clear();
                form.Children.Add(Choice("Do", null, [(AiTaskKind.Translate, "Translate Subtitles"), (AiTaskKind.Speech, "Write Subtitles from Speech")], kind, value => { kind = value; RenderForm(); }));
                if (kind == AiTaskKind.Translate)
                {
                    form.Children.Add(Choice("From", null, languages, source, value => source = value));
                    form.Children.Add(Choice("Into", null, languages, into, value => into = value));
                    form.Children.Add(Choice("Quality", "Accurate keeps names and forms of address the same, at about half the speed.",
                        [(TranslationQuality.Fast, "Fast"), (TranslationQuality.Accurate, "Accurate")], quality, value => quality = value));
                }
                else
                {
                    form.Children.Add(Choice("Spoken Language", null, languages, target, value => target = value));
                }
                form.Children.Add(Toggle("New Movies", null, movies, value => movies = value));
                form.Children.Add(Toggle("New Episodes", null, episodes, value => episodes = value));
                form.Children.Add(Padded(Buttons(Button("Add Rule", async () =>
                {
                    if (!movies && !episodes) { problem.Text = "Choose new movies, new episodes or both."; return; }
                    if (kind == AiTaskKind.Translate && source == into) { problem.Text = "Choose two different languages."; return; }
                    await SaveRules([.. current, new AiTaskRule(kind, kind == AiTaskKind.Translate ? into : target, kind == AiTaskKind.Translate ? source : null, movies, episodes,
                        kind == AiTaskKind.Translate ? quality : TranslationQuality.Fast)]);
                }))));
            }
            RenderForm();
            // Shown, not folded away (owner, 30.11.2026: nothing hides behind a disclosure).
            rulePanel.Children.Add(new TextBlock { Text = "Add a Rule", FontWeight = Avalonia.Media.FontWeight.SemiBold, Margin = new Avalonia.Thickness(0, 6, 0, 0) });
            rulePanel.Children.Add(form);
        }

        RenderTasks();
        if (scope.IsOwner) RenderRules();
        // Quicker while something is worked on, so the bar moves.
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
        timer.Tick += async (_, _) =>
        {
            await Load();
            timer.Interval = TimeSpan.FromSeconds(tasks is { } value && (value.Preparing > 0 || value.Items.Any(AiTaskText.Active)) ? 2 : 15);
        };
        section.AttachedToVisualTree += (_, _) => timer.Start();
        section.DetachedFromVisualTree += (_, _) => timer.Stop();
        return section;
    }
}
