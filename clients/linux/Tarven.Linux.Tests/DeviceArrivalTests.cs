using System.Net;
using System.Text.Json;
using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Connection;
using Tarven.Linux.Core.Flow;
using Tarven.Linux.Core.Management;
using Tarven.Linux.Core.Playback;
using Tarven.Linux.Core.Settings;
using Tarven.Linux.Management;
using Tarven.Linux.Settings;
using Tarven.Linux.Views;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Headless;
using Avalonia.Headless.XUnit;
using Avalonia.VisualTree;
using Xunit;

namespace Tarven.Linux.Tests;

/// <summary>
/// A new PC arriving at a server that already runs: the first page offers it, the PC asks to be let in
/// and shows its code, the owner allows it from a banner, and the household's languages follow. Synthetic
/// servers, names and codes only.
/// </summary>
public sealed class DeviceArrivalTests
{
    private static readonly Uri Address = new("https://192.168.1.20:43111");
    private static readonly Guid FirstRequest = Guid.Parse("d1000000-0000-4000-8000-000000000001");
    private static readonly Guid SecondRequest = Guid.Parse("d1000000-0000-4000-8000-000000000002");
    private static readonly Guid WaitingTv = Guid.Parse("d2000000-0000-4000-8000-000000000001");
    private static readonly Guid WaitingLaptop = Guid.Parse("d2000000-0000-4000-8000-000000000002");

    private static string Json<T>(T value) => JsonSerializer.Serialize(value, TarvenJson.Options);

    private sealed class ScriptedDiscovery : IServerDiscovery
    {
        public event Action<IReadOnlyList<DiscoveredServer>>? Changed;

        public bool Started { get; private set; }

        public void Announce(params DiscoveredServer[] servers) => Changed?.Invoke(servers);

        public void Start() => Started = true;

        public void Halt() => Started = false;

        public void Dispose() => Halt();
    }

    private static readonly DiscoveredServer LivingRoom = new(FakeServer.ServerId, "Living Room Server", Address);

    [Fact]
    public void TheFirstPageLooksAtOnceAndOffersAServerThatShowsUp()
    {
        var discovery = new ScriptedDiscovery();
        using var nearby = new NearbyServers(discovery, action => action());
        Assert.True(discovery.Started);
        Assert.Equal(FirstPageState.NoServer, nearby.State);
        Assert.Null(nearby.First);
        discovery.Announce(LivingRoom);
        Assert.Equal(FirstPageState.ServerFound, nearby.State);
        Assert.Equal(LivingRoom, nearby.First);
        Assert.Equal("Tarven found Living Room Server in your network", NearbyServers.FoundTitle(LivingRoom));
        discovery.Announce();
        Assert.Equal(FirstPageState.NoServer, nearby.State);
    }

    [AvaloniaFact]
    public void TheWelcomeChoiceShowsTheAddressAndThenTheFoundServer()
    {
        var discovery = new ScriptedDiscovery();
        var flow = new AppFlow(new MemorySettingsStore());
        DiscoveredServer? chosen = null;
        string? typed = null;
        var view = new WelcomeView(flow, new NearbyServers(discovery, action => action()), server => chosen = server, address => typed = address);
        var window = new Window { Content = view, Width = 1280, Height = 800 };
        window.Show();
        Assert.Equal(FirstPageState.NoServer, view.State);
        // No server yet: the address is right there, beside setting up this PC.
        var address = Visible<TextBox>(view).Single(t => AutomationProperties.GetName(t) == "Server Address");
        Assert.Contains(Visible<Button>(view), b => AutomationProperties.GetName(b) == "Set Up This PC");
        Assert.True(Shows(view, "Connect to a Server"));
        address.Text = "192.168.1.30";
        Click(Visible<Button>(view).Single(b => AutomationProperties.GetName(b) == "Connect to Address"));
        Assert.Equal("192.168.1.30", typed);

        discovery.Announce(LivingRoom);
        Assert.Equal(FirstPageState.ServerFound, view.State);
        Assert.True(Shows(view, "Tarven found Living Room Server in your network"));
        Assert.Contains(Visible<Button>(view), b => AutomationProperties.GetName(b) == "Set Up This PC as a Server");
        Click(Visible<Button>(view).Single(b => AutomationProperties.GetName(b) == "Connect to Living Room Server"));
        Assert.Equal(LivingRoom, chosen);
        using (var frame = window.CaptureRenderedFrame()!) TestWindows.SaveSnapshot(frame, "welcome-server-found");
        window.Close();
        Assert.False(discovery.Started);
    }

    [AvaloniaFact]
    public void TheIntroductionOffersTheFoundServerFirst()
    {
        var discovery = new ScriptedDiscovery();
        var flow = new AppFlow(new MemorySettingsStore());
        DiscoveredServer? chosen = null;
        var view = new IntroductionView(flow, nearby: new NearbyServers(discovery, action => action()), connect: server => chosen = server);
        var window = new Window { Content = view, Width = 1280, Height = 800 };
        window.Show();
        Assert.Contains(Visible<Button>(view), b => b.Content as string == "Show Me Around");
        discovery.Announce(LivingRoom);
        Assert.True(Shows(view, "Tarven found Living Room Server in your network"));
        Click(Visible<Button>(view).Single(b => b.Content as string == "Show Me Around First"));
        Assert.Equal(IntroductionView.Page.HowItWorks, view.Current);
        view.Show(IntroductionView.Page.Welcome);
        Click(Visible<Button>(view).Single(b => AutomationProperties.GetName(b) == "Connect to Living Room Server"));
        Assert.Equal(LivingRoom, chosen);
        Assert.True(flow.Guide.IsGuiding);
        window.Close();
    }

    private static FakeServer RequestingServer() => new FakeServer()
        .Answer("GET", "/api/v1/server/info", $$"""
            {"serverId":"{{FakeServer.ServerId}}","name":"Living Room Server","version":"3.2.0","isSetup":true,"lanAccessEnabled":true,"lanHttpsPort":43111,
             "publicKeyFingerprint":"{{FakeServer.Fingerprint}}","displayFingerprint":"A1B2-C3D4-E5F6-0718-293A-4B5C",
             "capabilities":["library-state-v1","device-requests-v1"]}
            """)
        .Answer("POST", "/api/v1/auth/device-pairings", Json(new DeviceAuthorizationStartResponse(FirstRequest, "12345678", "first-secret-synthetic", DateTimeOffset.UtcNow.AddMinutes(5))))
        .Answer("POST", "/api/v1/auth/device-pairings", Json(new DeviceAuthorizationStartResponse(SecondRequest, "87654321", "second-secret-synthetic", DateTimeOffset.UtcNow.AddMinutes(5))))
        .Answer("POST", $"/api/v1/auth/device-pairings/{FirstRequest}/status", Json(new DeviceAuthorizationStatusResponse(DeviceAuthorizationState.Pending, DateTimeOffset.UtcNow.AddMinutes(5))))
        .Answer("POST", $"/api/v1/auth/device-pairings/{FirstRequest}/status", Json(new DeviceAuthorizationStatusResponse(DeviceAuthorizationState.Expired, DateTimeOffset.UtcNow)))
        .Answer("POST", $"/api/v1/auth/device-pairings/{SecondRequest}/status", Json(new DeviceAuthorizationStatusResponse(DeviceAuthorizationState.Pending, DateTimeOffset.UtcNow.AddMinutes(5))))
        .Answer("POST", $"/api/v1/auth/device-pairings/{SecondRequest}/status", Json(new DeviceAuthorizationStatusResponse(DeviceAuthorizationState.Approved, DateTimeOffset.UtcNow.AddMinutes(5),
            Authentication: new AuthenticationResponse(new UserSummary(FakeLibrary.OwnerId, "owner", UserRole.Owner, DateTimeOffset.UtcNow),
                Guid.Parse("44444444-0000-4000-8000-000000000004"), "device-token-synthetic-0000000000000000000009", DateTimeOffset.UtcNow.AddDays(90)))))
        .Answer("POST", $"/api/v1/auth/device-pairings/{SecondRequest}/ack", "", HttpStatusCode.NoContent)
        .Answer("POST", $"/api/v1/auth/device-pairings/{FirstRequest}/cancel", "", HttpStatusCode.NoContent);

    [Fact]
    public async Task TheWaitingPcShowsItsCodeAsksAgainAfterFiveMinutesAndSavesTheCredential()
    {
        var server = RequestingServer();
        using var api = new TarvenApi(server);
        var inspected = await api.InspectAsync(Address, TestContext.Current.CancellationToken);
        StoredServer? saved = null;
        var waits = new List<TimeSpan>();
        var request = new DeviceRequestModel(api, inspected, "Test PC", paired =>
        {
            saved = paired;
            return Task.CompletedTask;
        }, (wait, _) =>
        {
            waits.Add(wait);
            return Task.CompletedTask;
        });
        var codes = new List<string>();
        request.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(DeviceRequestModel.Code)) codes.Add(request.Code);
        };
        await request.RunAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DeviceRequestState.Approved, request.State);
        // The first code ran out after five minutes; a new request showed a new code.
        Assert.Equal(["1234 5678", "8765 4321"], codes);
        Assert.Equal(2, request.Requests);
        Assert.All(waits, wait => Assert.Equal(TimeSpan.FromSeconds(5), wait));
        Assert.Equal("device-token-synthetic-0000000000000000000009", saved?.DeviceToken);
        Assert.Equal(FakeServer.ServerId, saved?.ServerId);
        Assert.Equal(FakeServer.Fingerprint, saved?.Fingerprint);
        Assert.Contains($"POST /api/v1/auth/device-pairings/{SecondRequest}/ack", server.Requests);
        Assert.Contains("\"deviceName\":\"Test PC\"", server.Bodies["POST /api/v1/auth/device-pairings"], StringComparison.Ordinal);
        Assert.Contains("second-secret-synthetic", server.Bodies[$"POST /api/v1/auth/device-pairings/{SecondRequest}/ack"], StringComparison.Ordinal);
    }

    [Fact]
    public async Task ADeniedRequestSaysSoAndCanBeAskedAgain()
    {
        var server = RequestingServer()
            .Replace("POST", $"/api/v1/auth/device-pairings/{FirstRequest}/status", Json(new DeviceAuthorizationStatusResponse(DeviceAuthorizationState.Denied, DateTimeOffset.UtcNow)));
        using var api = new TarvenApi(server);
        var inspected = await api.InspectAsync(Address, TestContext.Current.CancellationToken);
        var request = new DeviceRequestModel(api, inspected, "Test PC", _ => Task.CompletedTask, (_, _) => Task.CompletedTask);
        await request.RunAsync(TestContext.Current.CancellationToken);
        Assert.Equal(DeviceRequestState.Denied, request.State);
        Assert.Contains("didn't allow this PC", request.Message, StringComparison.Ordinal);
        request.Restart();
        Assert.Equal(DeviceRequestState.Starting, request.State);
        await request.CancelAsync();
        Assert.Equal(DeviceRequestState.Cancelled, request.State);
    }

    [AvaloniaFact]
    public void AfterTheFingerprintTheConnectionShowsTheCodeLargeAndOffersACodeInstead()
    {
        var server = RequestingServer();
        var window = TestWindows.Show(AppServices.ForTests(transport: server));
        window.Flow.ChooseMode(OperatingMode.Client);
        FakeLibrary.Pump(() => false, rounds: 5);
        var connection = Assert.IsType<ConnectionView>(window.CurrentScreen);
        connection.Model.Address = "192.168.1.20";
        Click(Visible<Button>(window.CurrentScreen!).Single(b => AutomationProperties.GetName(b) == "Connect to Address"));
        FakeLibrary.Pump(() => connection.Model.IsVerifying);
        Assert.True(connection.Model.SupportsDeviceRequests);
        Assert.False(connection.Model.ShowsCodeEntry);
        Assert.True(Shows(window.CurrentScreen!, "setup page in a browser"));
        var go = Visible<Button>(window.CurrentScreen!).Single(b => AutomationProperties.GetName(b) == "Continue");
        Assert.False(go.IsEnabled);
        Visible<CheckBox>(window.CurrentScreen!).Single().IsChecked = true;
        FakeLibrary.Pump(() => go.IsEnabled);
        Click(go);
        FakeLibrary.Pump(() => connection.Model.Request?.Code.Length > 0);
        Assert.True(connection.Model.IsWaiting);
        var code = Visible<SelectableTextBlock>(window.CurrentScreen!).Single(t => AutomationProperties.GetName(t) == "Device Code");
        FakeLibrary.Pump(() => code.Text == "1234 5678");
        Assert.Equal("1234 5678", Visible<SelectableTextBlock>(window.CurrentScreen!).Single(t => AutomationProperties.GetName(t) == "Device Code").Text);
        Assert.True(Shows(window.CurrentScreen!, "Allow this PC on tarven.local or in another Tarven app"));
        using (var frame = window.CaptureRenderedFrame()!) TestWindows.SaveSnapshot(frame, "connection-waiting");

        Click(Visible<Button>(window.CurrentScreen!).Single(b => AutomationProperties.GetName(b) == "Enter a Code Instead"));
        Assert.False(connection.Model.IsWaiting);
        Assert.True(connection.Model.ShowsCodeEntry);
        Assert.Contains(Visible<TextBox>(window.CurrentScreen!), t => AutomationProperties.GetName(t) == "Pairing Code");
        Assert.Contains(Visible<Button>(window.CurrentScreen!), b => b.Content as string == "Pair This PC");
        FakeLibrary.Pump(() => server.Requests.Contains($"POST /api/v1/auth/device-pairings/{FirstRequest}/cancel"));
        Assert.Contains($"POST /api/v1/auth/device-pairings/{FirstRequest}/cancel", server.Requests);
        window.Close();
    }

    private sealed class ScriptedApprovals : IDeviceApprovalClient
    {
        public List<DeviceAuthorizationPendingRequest> Waiting { get; } = [];

        public List<(Guid Id, bool Approve)> Answers { get; } = [];

        public int Reads { get; private set; }

        public Task<IReadOnlyList<DeviceAuthorizationPendingRequest>> PendingDevicesAsync(CancellationToken cancellation = default)
        {
            Reads++;
            return Task.FromResult<IReadOnlyList<DeviceAuthorizationPendingRequest>>([.. Waiting]);
        }

        public Task<DeviceAuthorizationPreview> LookUpDeviceAsync(string code) => code == "24681357"
            ? Task.FromResult(new DeviceAuthorizationPreview(WaitingLaptop, "Synthetic Laptop", FakeServer.ServerId, "Living Room Server", DeviceAuthorizationState.Pending, DateTimeOffset.UtcNow.AddMinutes(3)))
            : Task.FromException<DeviceAuthorizationPreview>(new TarvenApiException(404, "invalid_device_pairing_code", "The device code is invalid or has expired."));

        public Task AllowOrDenyAsync(Guid id, bool approve)
        {
            Answers.Add((id, approve));
            Waiting.RemoveAll(request => request.Id == id);
            return Task.CompletedTask;
        }
    }

    [Fact]
    public async Task TheBannerAsksAboutTheFirstDeviceAndChecksTheCode()
    {
        var now = DateTimeOffset.UtcNow;
        var client = new ScriptedApprovals();
        client.Waiting.Add(new DeviceAuthorizationPendingRequest(WaitingLaptop, "Synthetic Laptop", null, "linux", now.AddSeconds(-20), now.AddMinutes(4)));
        client.Waiting.Add(new DeviceAuthorizationPendingRequest(WaitingTv, "Synthetic TV", "13572468", "tvos", now.AddSeconds(-60), now.AddMinutes(3)));
        var active = false;
        var approvals = new DeviceApprovals(client, () => active);
        await approvals.RefreshAsync(TestContext.Current.CancellationToken);
        // The device that asked first comes first.
        var tv = Assert.IsType<DeviceAuthorizationPendingRequest>(approvals.Current);
        Assert.Equal("Synthetic TV wants to connect", DeviceApprovals.Title(tv));
        Assert.Equal("Allow it only if it shows 1357 2468", DeviceApprovals.Detail(tv));
        Assert.False(DeviceApprovals.NeedsTypedCode(tv));
        Assert.Null(await approvals.AllowAsync(tv));
        Assert.Equal([(WaitingTv, true)], client.Answers);

        // The server restarted since the laptop asked: its code is typed and looked up.
        var laptop = Assert.IsType<DeviceAuthorizationPendingRequest>(approvals.Current);
        Assert.True(DeviceApprovals.NeedsTypedCode(laptop));
        Assert.Equal("Type the code it shows to allow it.", DeviceApprovals.Detail(laptop));
        Assert.Equal("Type the eight digits the device shows.", await approvals.AllowAsync(laptop, "1234"));
        Assert.Contains("doesn't match", await approvals.AllowAsync(laptop, "1111 2222"), StringComparison.Ordinal);
        Assert.Null(await approvals.AllowAsync(laptop, "2468 1357"));
        Assert.Equal((WaitingLaptop, true), client.Answers[^1]);
        Assert.Null(approvals.Current);

        // Only while the window is in front and an owner profile is open, every six seconds.
        using var stop = new CancellationTokenSource();
        var reads = client.Reads;
        var delays = 0;
        var loop = new DeviceApprovals(client, () => active, (wait, _) =>
        {
            Assert.Equal(DeviceApprovals.Interval, wait);
            if (++delays == 2) active = true;
            if (delays == 4) stop.Cancel();
            return Task.CompletedTask;
        });
        await loop.RunAsync(stop.Token);
        Assert.Equal(reads + 2, client.Reads);
    }

    [AvaloniaFact]
    public void TheOwnerAllowsAWaitingDeviceFromTheBannerAndTheDevicesList()
    {
        var now = DateTimeOffset.UtcNow;
        var waiting = Json<IReadOnlyList<DeviceAuthorizationPendingRequest>>([new DeviceAuthorizationPendingRequest(WaitingTv, "Synthetic TV", "13572468", "tvos", now.AddSeconds(-30), now.AddMinutes(4))]);
        var server = ManagementScreenTests.Server()
            .Replace("GET", "/api/v1/server/info", $$"""
                {"serverId":"{{FakeServer.ServerId}}","name":"Living Room Server","version":"3.2.0","isSetup":true,"lanAccessEnabled":true,
                 "lanHttpsPort":43111,"publicKeyFingerprint":"{{FakeServer.Fingerprint}}","capabilities":["library-state-v1","device-requests-v1","web-app-v1"]}
                """)
            .Answer("GET", "/api/v1/server/device-pairings", waiting)
            .Answer("POST", $"/api/v1/server/device-pairings/{WaitingTv}/approve", "{}");
        var window = FakeLibrary.ShowLibrary(server);
        var banner = Assert.IsType<DeviceApprovalBanner>(window.Shell!.DeviceApprovalBanner);
        _ = banner.Approvals.RefreshAsync();
        FakeLibrary.Pump(() => banner.Approvals.Current is not null);
        FakeLibrary.Pump(() => false, rounds: 5);
        Assert.True(Shows(window.Shell, "Synthetic TV wants to connect"));
        Assert.True(Shows(window.Shell, "Allow it only if it shows 1357 2468"));
        using (var frame = window.CaptureRenderedFrame()!) TestWindows.SaveSnapshot(frame, "device-request-banner");
        Click(Visible<Button>(window.Shell).Single(b => AutomationProperties.GetName(b) == "Allow Synthetic TV"));
        FakeLibrary.Pump(() => server.Requests.Contains($"POST /api/v1/server/device-pairings/{WaitingTv}/approve"));
        Assert.Contains($"POST /api/v1/server/device-pairings/{WaitingTv}/approve", server.Requests);
        Assert.False(Shows(window.Shell, "Synthetic TV wants to connect"));

        var settings = window.OpenSettings(SettingsCategory.ProfilesAndDevices);
        FakeLibrary.Pump(() => Shows(settings, "Waiting to Connect"), rounds: 100);
        Assert.True(Shows(settings, "Waiting to Connect"));
        Assert.True(Shows(settings, "Apple TV · Shows 1357 2468"));
        Assert.Contains(Visible<Button>(settings), b => AutomationProperties.GetName(b) == "Deny Synthetic TV");
        window.Close();
    }

    [Fact]
    public void TheHouseholdsLanguagesApplyOnceWhileThisPcHasNoneOfItsOwn()
    {
        Assert.Equal(("de", "en"), HouseholdLanguageDefaults.Map(new HouseholdLanguages("de", "en")));
        Assert.Equal(("original", "off"), HouseholdLanguageDefaults.Map(new HouseholdLanguages(null, null)));
        Assert.Equal(("original", "off"), HouseholdLanguageDefaults.Map(new HouseholdLanguages("xx", "off")));
        Assert.Equal(("fr", "off"), HouseholdLanguageDefaults.Map(new HouseholdLanguages("FR", "off")));
        Assert.Equal(new HouseholdLanguages(null, "en"), HouseholdLanguageDefaults.FromPreferences("original", "en"));

        var store = new MemorySettingsStore();
        Assert.True(HouseholdLanguageDefaults.ShouldApply(store));
        Assert.True(HouseholdLanguageDefaults.Apply(store, new HouseholdLanguages("de", "en")));
        var applied = PlaybackPreferences.Load(store);
        Assert.Equal("de", applied.DefaultAudioLanguage);
        Assert.Equal("en", applied.DefaultSubtitleLanguage);
        // Never twice, so a later change on the server doesn't replace a choice made here.
        Assert.False(HouseholdLanguageDefaults.Apply(store, new HouseholdLanguages("fr", "fr")));
        Assert.Equal("de", PlaybackPreferences.Load(store).DefaultAudioLanguage);

        // A PC whose person chose a language already keeps it.
        var chosen = new MemorySettingsStore();
        (new PlaybackPreferences() with { DefaultSubtitleLanguage = "es" }).Save(chosen);
        Assert.False(HouseholdLanguageDefaults.Apply(chosen, new HouseholdLanguages("de", "en")));
        Assert.Equal("es", PlaybackPreferences.Load(chosen).DefaultSubtitleLanguage);
    }

    [AvaloniaFact]
    public void AfterConnectingThePcReadsTheHouseholdsLanguages()
    {
        var server = FakeLibrary.Create()
            .Replace("GET", "/api/v1/server/info", $$"""
                {"serverId":"{{FakeServer.ServerId}}","name":"Living Room Server","version":"3.2.0","isSetup":true,"lanAccessEnabled":true,
                 "lanHttpsPort":43111,"publicKeyFingerprint":"{{FakeServer.Fingerprint}}","capabilities":["library-state-v1","household-languages-v1"]}
                """)
            .Answer("GET", "/api/v1/household/languages", Json(new HouseholdLanguages("de", "off")));
        var window = FakeLibrary.ShowLibrary(server);
        FakeLibrary.Pump(() => server.Requests.Contains("GET /api/v1/household/languages"));
        FakeLibrary.Pump(() => PlaybackPreferences.Load(window.Session.Preferences.Store).DefaultAudioLanguage == "de");
        Assert.Equal("de", PlaybackPreferences.Load(window.Session.Preferences.Store).DefaultAudioLanguage);
        Assert.Equal("off", PlaybackPreferences.Load(window.Session.Preferences.Store).DefaultSubtitleLanguage);
        window.Close();
    }

    [Fact]
    public void TheHintsNameTheRightPlacesAndDirections()
    {
        Assert.Contains("Settings › Advanced › Server Connection", ConnectionView.FingerprintHint, StringComparison.Ordinal);
        Assert.Contains("setup page", ConnectionView.FingerprintHint, StringComparison.Ordinal);
        Assert.Contains("installation", ConnectionView.FingerprintHint, StringComparison.Ordinal);
        // New devices ask and the owner allows them; or a code made here is typed on the new device.
        Assert.Contains("Allow it here", SetupFinishView.AllowHint, StringComparison.Ordinal);
        Assert.Contains("Add a Device and type it there", SetupFinishView.AllowHint, StringComparison.Ordinal);
        Assert.Equal("1234 5678", TarvenApi.ShowCode("12345678"));
    }

    internal static IEnumerable<T> Visible<T>(Control root) where T : Control =>
        root.GetVisualDescendants().OfType<T>().Where(control => control.IsEffectivelyVisible);

    internal static bool Shows(Control root, string text) =>
        Visible<TextBlock>(root).Any(t => t.Text?.Contains(text, StringComparison.Ordinal) == true);

    internal static void Click(Button button)
    {
        button.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));
        FakeLibrary.Pump(() => false, rounds: 10);
    }
}
