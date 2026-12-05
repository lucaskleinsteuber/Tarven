using System.Text.Json;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Headless;
using Avalonia.Headless.XUnit;
using Avalonia.Interactivity;
using Avalonia.VisualTree;
using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Management;
using Tarven.Linux.Library;
using Tarven.Linux.Settings;
using Xunit;

namespace Tarven.Linux.Tests;

/// <summary>A title's "Subtitles with AI" ("ai-tasks-v1"), as on the Mac: the menu, the sheet and what it sends.</summary>
public sealed class AiTaskStartTests
{
    private static IEnumerable<T> All<T>(Control root) => root.GetVisualDescendants().OfType<T>();

    private static void Click(Control control) =>
        control.RaiseEvent(new RoutedEventArgs(control is MenuItem ? MenuItem.ClickEvent : Button.ClickEvent));

    [Fact]
    public void IntoNeverStartsAtTheSameLanguageAsFrom()
    {
        Assert.Equal("de", AiTaskText.PreferredLanguage("de"));
        Assert.Equal("en", AiTaskText.PreferredLanguage("xx"));
        Assert.Equal("de", AiTaskText.TranslationTarget("de", "en"));
        Assert.Equal("de", AiTaskText.TranslationTarget("en", "en"));
        Assert.Equal("en", AiTaskText.TranslationTarget("de", "de"));
        Assert.False(AiTaskText.CanStart(AiTaskKind.Translate, anySource: false, "en", "en"));
        Assert.True(AiTaskText.CanStart(AiTaskKind.Translate, anySource: true, "en", "en"));
        Assert.True(AiTaskText.CanStart(AiTaskKind.Speech, anySource: false, "en", "en"));
    }

    [Fact]
    public void TheRequestLeavesOutWhatDoesNotApply()
    {
        var id = Guid.NewGuid();
        var translate = AiTaskText.StartRequest(id, AiTaskKind.Translate, "de", 2, anySource: false, "en", true, TranslationQuality.Accurate);
        Assert.Equal(new StartAiTaskRequest(id, AiTaskKind.Translate, "de", 2, "en", true, TranslationQuality.Accurate), translate);
        Assert.Null(AiTaskText.StartRequest(id, AiTaskKind.Translate, "de", null, anySource: true, "en", false, TranslationQuality.Fast).SourceLanguage);
        var speech = AiTaskText.StartRequest(id, AiTaskKind.Speech, "fr", null, anySource: false, "en", false, TranslationQuality.Accurate);
        Assert.Null(speech.SourceLanguage);
        Assert.Equal(TranslationQuality.Fast, speech.Quality);
    }

    [Fact]
    public void QueuedWorkSaysWhereToFollowIt()
    {
        Assert.Equal("Queued. Follow it in Settings › AI Subtitles.", AiTaskText.Queued(new StartAiTaskResponse(1, [])));
        Assert.Equal("12 titles queued. Follow them in Settings › AI Subtitles.", AiTaskText.Queued(new StartAiTaskResponse(12, [])));
        Assert.Equal("Nothing was queued: It has German subtitles already.",
            AiTaskText.Queued(new StartAiTaskResponse(0, [new AiTaskSkip("Quiet Orbit", "It has German subtitles already.")])));
    }

    [AvaloniaFact]
    public void TitleMenusOfferSubtitlesWithAiOnlyWhereTheServerHasThem()
    {
        var plain = FakeLibrary.ShowLibrary(FakeLibrary.Create());
        var movie = plain.Session.Library!.Catalog.Single(item => item.Id == FakeLibrary.MovieA);
        Assert.DoesNotContain("Subtitles with AI", MediaMenu.Items(new LibraryContext(plain.Session.Library!, plain.Shell!), movie).OfType<MenuItem>().Select(m => m.Header as string));

        var window = FakeLibrary.ShowLibrary(FakeLibrary.Create(features: ServerFeatures.AiTasks));
        var store = window.Session.Library!;
        var context = new LibraryContext(store, window.Shell!);
        var headers = MediaMenu.Items(context, store.Catalog.Single(item => item.Id == FakeLibrary.MovieA)).OfType<MenuItem>().Select(m => m.Header as string).ToList();
        // Right after Add to Collection, as on the Mac.
        Assert.Equal(headers.IndexOf("Add to Collection") + 1, headers.IndexOf("Subtitles with AI"));
        var menu = MediaMenu.Items(context, store.Catalog.Single(item => item.Id == FakeLibrary.MovieA)).OfType<MenuItem>().Single(m => m.Header as string == "Subtitles with AI");
        Assert.Equal(["Translate Subtitles…", "Write Subtitles from Speech…"], menu.ItemsSource!.OfType<MenuItem>().Select(m => m.Header as string));

        // A season's menu gives that season its subtitles.
        var series = store.Catalog.Single(item => item.Kind == MediaKind.Series);
        window.Shell!.OpenDetail(series);
        FakeLibrary.Pump(() => (window.Shell.CurrentPage as DetailPage)?.Detail is not null);
        var picker = All<Button>(window.Shell.CurrentPage!).Single(button => button.Classes.Contains("seasonMenu"));
        Assert.Contains("Subtitles with AI for Season", Assert.IsType<MenuFlyout>(picker.Flyout).ItemsSource!.OfType<MenuItem>().Select(m => m.Header as string));
    }

    [AvaloniaFact]
    public void TheSheetStartsATranslationAndOpensAiSubtitles()
    {
        var server = FakeLibrary.Create(features: ServerFeatures.AiTasks)
            .Answer("POST", "/api/v1/server/ai/tasks", JsonSerializer.Serialize(new StartAiTaskResponse(2, []), TarvenJson.Options));
        var window = FakeLibrary.ShowLibrary(server);
        var store = window.Session.Library!;
        var series = store.Catalog.Single(item => item.Kind == MediaKind.Series);
        _ = window.Shell!.StartAiTaskAsync(series, 1, AiTaskKind.Translate);
        FakeLibrary.Pump(() => All<AiTaskStartSheet>(window.Shell.SheetHost).Any());
        var host = window.Shell.SheetHost;
        var sheet = All<AiTaskStartSheet>(host).Single();
        Assert.Contains(All<TextBlock>(host), t => t.Text == "Translate Subtitles");
        Assert.Contains(All<TextBlock>(host), t => t.Text == "Cobalt Station · Season 1");
        Assert.Contains(All<TextBlock>(host), t => t.Text == "Each episode waits its turn. The work pauses while anyone watches.");
        Assert.NotEqual(sheet.Source, sheet.Language);
        var start = All<Button>(host).Single(b => b.Content as string == "Start");
        Assert.True(start.IsEnabled);
        using (var frame = window.CaptureRenderedFrame()!) TestWindows.SaveSnapshot(frame, "ai-task-start");

        // English into English can't start until any language may be translated.
        var into = All<ComboBox>(host).Single(box => AutomationProperties.GetName(box) == "Into");
        into.SelectedIndex = 0;
        Assert.Equal("en", sheet.Language);
        Assert.False(start.IsEnabled);
        All<ToggleSwitch>(host).Single(toggle => AutomationProperties.GetName(toggle) == "Translate from Any Language").IsChecked = true;
        Assert.DoesNotContain(All<ComboBox>(host), box => AutomationProperties.GetName(box) == "From");
        Assert.True(start.IsEnabled);

        Click(start);
        FakeLibrary.Pump(() => All<TextBlock>(host).Any(t => t.Text == "2 titles queued. Follow them in Settings › AI Subtitles."));
        var sent = JsonSerializer.Deserialize<StartAiTaskRequest>(server.Bodies["POST /api/v1/server/ai/tasks"], TarvenJson.Options)!;
        Assert.Equal(new StartAiTaskRequest(FakeLibrary.SeriesId, AiTaskKind.Translate, "en", 1, null, false, TranslationQuality.Fast), sent);
        Assert.Contains(All<Button>(host), b => b.Content as string == "Done");
        using (var frame = window.CaptureRenderedFrame()!) TestWindows.SaveSnapshot(frame, "ai-task-queued");

        Click(All<Button>(host).Single(b => b.Content as string == "Open AI Subtitles"));
        FakeLibrary.Pump(() => window.OpenSettingsView is not null);
        Assert.False(host.IsShowing);
        Assert.Equal(SettingsCategory.AiSubtitles, window.OpenSettingsView!.Category);
    }

    [AvaloniaFact]
    public void SpeechAsksOnlyForTheSpokenLanguage()
    {
        var window = FakeLibrary.ShowLibrary(FakeLibrary.Create(features: ServerFeatures.AiTasks));
        var movie = window.Session.Library!.Catalog.Single(item => item.Id == FakeLibrary.MovieA);
        _ = window.Shell!.StartAiTaskAsync(movie, null, AiTaskKind.Speech);
        FakeLibrary.Pump(() => All<AiTaskStartSheet>(window.Shell.SheetHost).Any());
        var host = window.Shell.SheetHost;
        Assert.Contains(All<TextBlock>(host), t => t.Text == "Subtitles from Speech");
        Assert.Contains(All<TextBlock>(host), t => t.Text == "The work waits its turn and pauses while anyone watches.");
        var names = All<Control>(host).Select(AutomationProperties.GetName).Where(name => !string.IsNullOrEmpty(name)).ToList();
        Assert.Contains("Spoken Language", names);
        Assert.Contains("Also Titles That Have These Subtitles", names);
        Assert.DoesNotContain("From", names);
        Assert.DoesNotContain("Quality", names);
    }
}
