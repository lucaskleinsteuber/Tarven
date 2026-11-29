using Tarven.Contracts;
using Tarven.Linux.Core.Management;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Tarven.Linux.Management.AdminScope;
using static Tarven.Linux.Settings.SettingsRows;

namespace Tarven.Linux.Management;

/// <summary>
/// Server › Where AI Runs for the owner ("ai-helper-v1"): subtitles from speech and translations run
/// on the server, or on a Mac or Linux PC with Tarven that offered to help; any helper that is on, or
/// one chosen; and whether the server does the work itself when that PC was away for a day.
/// </summary>
public static class AiPlacesSection
{
    public const string Title = "Where AI Runs";

    public static async Task<Control> BuildAsync(AdminScope scope)
    {
        var problem = Message();
        AiPlaceSettings? settings = null;
        await scope.RunAsync(async () => settings = await scope.Client.AiPlacesAsync(), problem);
        if (settings is null) return Section(Title, Block(problem));
        var rows = new StackPanel();
        var helpers = new StackPanel { Spacing = 8, Margin = new Avalonia.Thickness(16, 6, 16, 10) };
        async Task Save(UpdateAiPlaceRequest request)
        {
            AiPlaceSettings? saved = null;
            if (await scope.RunAsync(async () => saved = await scope.Client.SaveAiPlacesAsync(request), problem) && saved is not null)
            {
                settings = saved;
                Render();
            }
        }
        UpdateAiPlaceRequest Request(AiPlaceSettings current) => new(current.SpeechPlace, current.TranslationPlace, current.HelperDeviceId, current.ServerFallback);
        IReadOnlyList<(string Value, string Label)> places = [(AiPlaces.Server, "On the Server"), (AiPlaces.Helper, "On a Mac or Linux PC")];
        void Render()
        {
            var current = settings!;
            rows.Children.Clear();
            rows.Children.Add(Padded(Note("A Mac or Linux PC with Tarven can do the server's AI subtitles, often much faster. It fetches the work over its own connection; sound and text stay in memory there too. Turn it on in Settings › AI Helper on that PC.")));
            if (scope.Client.Library.Supports(ServerFeatures.ServerSpeech))
                rows.Children.Add(Choice("Subtitles from Speech", null, places, current.SpeechPlace, value => _ = Save(Request(current) with { SpeechPlace = value })));
            if (scope.Client.Library.Supports(ServerFeatures.SubtitleTranslation))
                rows.Children.Add(Choice("Translation", null, places, current.TranslationPlace, value => _ = Save(Request(current) with { TranslationPlace = value })));
            var usesHelper = current.SpeechPlace == AiPlaces.Helper || current.TranslationPlace == AiPlaces.Helper;
            IReadOnlyList<(Guid? Value, string Label)> computers = [(null, "Any That Is On"), .. current.Helpers.Select(helper => ((Guid?)helper.DeviceId, helper.Name))];
            var which = Choice("Which Computer", "The PC that does the work.", computers, current.HelperDeviceId, value => _ = Save(Request(current) with { HelperDeviceId = value }));
            which.IsEnabled = usesHelper;
            rows.Children.Add(which);
            var fallback = Toggle("If the Computer Is Away for a Day, the Server Does It", "Otherwise the work waits until the PC is back.",
                current.ServerFallback, value => _ = Save(Request(current) with { ServerFallback = value }));
            fallback.IsEnabled = usesHelper;
            rows.Children.Add(fallback);
            FillHelpers(current);
        }
        void FillHelpers(AiPlaceSettings current)
        {
            helpers.Children.Clear();
            helpers.Children.Add(new TextBlock { Text = "Helpers", FontWeight = FontWeight.SemiBold });
            if (current.Helpers.Count == 0)
                helpers.Children.Add(Note("No PC offered to help yet. Only a Mac or Linux PC signed in by the owner can."));
            foreach (var helper in current.Helpers) helpers.Children.Add(HelperRow(helper));
            helpers.Children.Add(problem);
        }
        Render();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
        timer.Tick += async (_, _) =>
        {
            try
            {
                settings = await Core.Api.TarvenApi.InBackgroundAsync(() => scope.Client.AiPlacesAsync());
                FillHelpers(settings);
            }
            catch (Core.Api.TarvenApiException) { }
        };
        var section = Section(Title, rows, helpers);
        section.AttachedToVisualTree += (_, _) => timer.Start();
        section.DetachedFromVisualTree += (_, _) => timer.Stop();
        return section;
    }

    /// <summary>"Lucas's ThinkPad · Linux PC · On · Speech: Small · Translation: Qwen 3.5 Standard".</summary>
    internal static string HelperLine(AiHelperDevice helper)
    {
        var parts = new List<string> { DeviceApprovalViews.PlatformName(helper.Platform), helper.Online ? "On" : "Last seen " + Date(helper.LastSeenAt) };
        if (helper.Acceleration == "metal") parts.Add("Apple graphics chip");
        parts.Add(helper.SpeechModels.Count > 0 ? "Speech: " + string.Join(", ", helper.SpeechModels) : "No speech model");
        parts.Add(helper.TranslationModels.Count > 0 ? "Translation: " + string.Join(", ", helper.TranslationModels) : "No translation model");
        return string.Join(" · ", parts);
    }

    private static StackPanel HelperRow(AiHelperDevice helper) => new()
    {
        Spacing = 2,
        Children =
        {
            new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Spacing = 8,
                Children =
                {
                    new Avalonia.Controls.Shapes.Ellipse
                    {
                        Width = 8,
                        Height = 8,
                        VerticalAlignment = VerticalAlignment.Center,
                        Fill = helper.Online ? new SolidColorBrush(Color.Parse("#4CD964")) : new SolidColorBrush(Color.FromArgb(0x66, 0xFF, 0xFF, 0xFF)),
                    },
                    new TextBlock { Text = helper.Name },
                },
            },
            new TextBlock { Text = HelperLine(helper), Classes = { "subdued" }, FontSize = 12, TextWrapping = TextWrapping.Wrap },
        },
    };
}
