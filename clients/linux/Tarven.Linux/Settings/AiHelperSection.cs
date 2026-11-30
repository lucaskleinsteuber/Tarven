using Tarven.Contracts;
using Tarven.Linux.Core.AiHelper;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Tarven.Linux.Settings.SettingsRows;

namespace Tarven.Linux.Settings;

/// <summary>
/// Settings › Advanced › AI Helper ("ai-helper-v1"): the server may use this PC for subtitles from
/// speech and translations while Tarven is open here (Settings › Subtitles and Intros › This Computer). Off until turned on; on a laptop only while it
/// is plugged in, unless that is turned off. The models come from the server's list, each with its
/// size, to download (checked by size and SHA-256) or remove. Linux builds run them on the processor,
/// so the smaller ones are recommended.
/// </summary>
internal static class AiHelperSection
{
    public const string Title = "This Computer";

    public static StackPanel Build(AiHelperHost host)
    {
        var state = new TextBlock { Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap };
        AutomationProperties.SetName(state, "AI Helper State");
        var models = new StackPanel { Spacing = 10 };
        var cores = Environment.ProcessorCount;
        void Refresh()
        {
            state.Text = host.State;
            FillModels(host, models, cores);
        }
        var current = host.Preferences;
        var plugged = Toggle("Only While Plugged In", "On its battery, this PC doesn't take work.", current.OnlyWhilePluggedIn,
            value => host.Preferences = host.Preferences with { OnlyWhilePluggedIn = value });
        plugged.IsVisible = host.Power.HasBattery;
        var enabled = Toggle("Help the Server with Subtitles", "The server sends this PC speech recognition and translation while Tarven is open here. It pauses while Tarven plays something on this PC.",
            current.Enabled, value => host.Preferences = host.Preferences with { Enabled = value });
        var hourChoices = Enumerable.Range(0, 24).Select(hour => (hour, $"{hour:00}:00")).ToList();
        var from = Choice("From", null, hourChoices, current.HoursFrom, value => host.Preferences = host.Preferences with { HoursFrom = value });
        var to = Choice("To", null, hourChoices, current.HoursTo, value => host.Preferences = host.Preferences with { HoursTo = value });
        from.IsVisible = to.IsVisible = current.OnlyBetweenHours;
        var hours = Toggle("Only Between Certain Hours", "Outside these hours the work waits; 22:00 to 07:00 lets it run at night.", current.OnlyBetweenHours,
            value =>
            {
                host.Preferences = host.Preferences with { OnlyBetweenHours = value };
                from.IsVisible = to.IsVisible = value;
            });
        var coreChoices = new List<(int, string)> { (0, "Automatic") };
        coreChoices.AddRange(Enumerable.Range(1, Math.Max(1, cores)).Select(count => (count, $"At Most {count}")));
        var limit = Choice("Processor Cores", "Fewer cores leave more for everything else on this PC; the work takes longer.", coreChoices, current.MaximumCores,
            value => host.Preferences = host.Preferences with { MaximumCores = value });
        var notes = Padded(
            AdminNote("Subtitles from speech and translations can run here instead of on the server, often much faster. This PC fetches the work over its own connection; sound and text stay in memory, and only the server keeps the finished subtitles."),
            state);
        if (!AiHelperHost.ToolsAvailable) notes.Children.Add(AdminNote("This Tarven build has no AI programs beside it. Install Tarven from its package to help."));
        var section = Section(Title, enabled, plugged, hours, from, to, limit, notes, Padded(models));
        void OnChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e) => Dispatcher.UIThread.Post(Refresh);
        section.AttachedToVisualTree += (_, _) => host.PropertyChanged += OnChanged;
        section.DetachedFromVisualTree += (_, _) => host.PropertyChanged -= OnChanged;
        Refresh();
        return section;
    }

    private static TextBlock AdminNote(string text) => new() { Text = text, Classes = { "subdued" }, FontSize = 12, TextWrapping = TextWrapping.Wrap };

    /// <summary>The models the server offers: size, "Recommended here" for this PC, and Download or Remove.</summary>
    private static void FillModels(AiHelperHost host, StackPanel models, int cores)
    {
        models.Children.Clear();
        models.Children.Add(new TextBlock { Text = "Models on This PC", FontWeight = FontWeight.SemiBold });
        if (host.Catalog.Count == 0)
        {
            models.Children.Add(AdminNote(host.Preferences.Enabled
                ? "The server's models show here once it answers."
                : "Turn the helper on to see the models the server uses."));
            return;
        }
        models.Children.Add(AdminNote("Linux builds run the models on the processor, so the smaller ones are recommended here. "
            + $"In use: {AiModelStore.Size(host.Models.UsedBytes())}."));
        foreach (var model in host.Catalog.OrderBy(model => model.Kind).ThenBy(model => model.Bytes))
        {
            var installed = host.Models.IsInstalled(model);
            Control action;
            if (host.Downloading.TryGetValue(model.Name, out var received))
            {
                action = new StackPanel
                {
                    Width = 160,
                    Spacing = 4,
                    Children =
                    {
                        new ProgressBar { Minimum = 0, Maximum = Math.Max(1, model.Bytes), Value = received, Height = 6 },
                        new TextBlock { Text = $"{AiModelStore.Size(received)} of {AiModelStore.Size(model.Bytes)}", Classes = { "subdued" }, FontSize = 11 },
                    },
                };
            }
            else
            {
                var button = new Button { Content = installed ? "Remove" : "Download", Classes = { installed ? "destructive" : "chip" } };
                AutomationProperties.SetName(button, (installed ? "Remove " : "Download ") + model.Label);
                button.Click += async (_, _) =>
                {
                    if (installed) host.Remove(model);
                    else await host.DownloadAsync(model);
                };
                action = button;
            }
            var recommended = AiHelperRecommendation.IsRecommended(model, cores);
            models.Children.Add(new DockPanel
            {
                Children =
                {
                    action.Also(a => { DockPanel.SetDock(a, Dock.Right); a.VerticalAlignment = VerticalAlignment.Center; a.Margin = new Thickness(12, 0, 0, 0); }),
                    new StackPanel
                    {
                        Spacing = 2,
                        Children =
                        {
                            new TextBlock
                            {
                                Text = $"{model.Label} · {(model.Kind == AiModelStore.Speech ? "Speech" : "Translation")} · {AiModelStore.Size(model.Bytes)}"
                                    + (recommended ? " · Recommended here" : "") + (installed ? " · On this PC" : ""),
                                FontWeight = recommended ? FontWeight.SemiBold : FontWeight.Normal,
                                TextWrapping = TextWrapping.Wrap,
                            },
                            AdminNote(model.Description),
                        },
                    },
                },
            });
        }
        if (host.DownloadProblem is { } problem)
            models.Children.Add(new TextBlock { Text = problem, Foreground = new SolidColorBrush(Color.Parse("#FF8A8A")), TextWrapping = TextWrapping.Wrap });
    }
}
