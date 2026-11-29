using System.Collections.Specialized;
using System.ComponentModel;
using Tarven.Linux.Core.Connection;
using Tarven.Linux.Core.Flow;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Data;
using Avalonia.Layout;
using Avalonia.Media;

namespace Tarven.Linux.Views;

/// <summary>
/// Connect to a server, as on the Mac: servers nearby or a typed address, then compare the key
/// fingerprint with the one the server shows. A server with "device-requests-v1" then lets this PC
/// ask: it shows a code and the owner allows it elsewhere; older servers, or "Enter a Code Instead",
/// take the eight-digit pairing code.
/// </summary>
public sealed class ConnectionView : UserControl
{
    private readonly ConnectionModel model;
    private readonly StackPanel nearby = new() { Spacing = 10 };
    private readonly TextBlock searching = new() { Text = "Looking for servers on your network…", Classes = { "subdued" }, HorizontalAlignment = HorizontalAlignment.Center };
    private readonly Control chooser;
    private readonly Control verifier;
    private readonly StackPanel waiting = new() { Spacing = 18 };
    private readonly TextBlock error = new() { Foreground = new SolidColorBrush(Color.Parse("#FF6B6B")), TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center };

    public ConnectionView(ConnectionModel model, AppFlow flow)
    {
        this.model = model;
        DataContext = model;
        chooser = Chooser(flow);
        verifier = Verifier();
        Content = ScreenParts.Backdrop(new ScrollViewer
        {
            Content = new StackPanel
            {
                Spacing = 22,
                Margin = new Thickness(40, 70, 40, 40),
                MaxWidth = 560,
                VerticalAlignment = VerticalAlignment.Center,
                Children = { chooser, verifier, waiting, error },
            },
        });
        model.PropertyChanged += OnModelChanged;
        model.Nearby.CollectionChanged += OnNearbyChanged;
        DetachedFromVisualTree += (_, _) =>
        {
            model.PropertyChanged -= OnModelChanged;
            model.Nearby.CollectionChanged -= OnNearbyChanged;
            if (watched is not null) watched.PropertyChanged -= OnRequestChanged;
            model.Dispose();
        };
        RebuildNearby();
        Update();
    }

    internal ConnectionModel Model => model;

    private StackPanel Chooser(AppFlow flow)
    {
        var address = new TextBox { PlaceholderText = "Address, for example 192.168.1.20", MinWidth = 300 };
        address[!TextBox.TextProperty] = new Binding(nameof(ConnectionModel.Address)) { Mode = BindingMode.TwoWay };
        AutomationProperties.SetName(address, "Server Address");
        var connect = new Button { Content = "Connect", Classes = { "primary" } };
        AutomationProperties.SetName(connect, "Connect to Address");
        connect.Click += async (_, _) => await model.ConnectAsync();
        address.KeyDown += async (_, e) =>
        {
            if (e.Key == Avalonia.Input.Key.Enter) await model.ConnectAsync();
        };
        // The address shows right away: a server that doesn't announce itself is as easy to reach.
        var typed = new StackPanel
        {
            Spacing = 10,
            Children =
            {
                new TextBlock { Text = "OR ENTER ITS ADDRESS", Classes = { "eyebrow", "subdued" } },
                new DockPanel { Children = { connect.Also(c => { DockPanel.SetDock(c, Dock.Right); c.Margin = new Thickness(10, 0, 0, 0); }), address } },
            },
        };
        var back = new Button { Content = "Back", Classes = { "link" }, HorizontalAlignment = HorizontalAlignment.Center };
        back.Click += (_, _) => flow.ReturnToWelcome();
        return new StackPanel
        {
            Spacing = 22,
            Children =
            {
                ScreenParts.Symbol("IconNetwork", 50),
                new StackPanel { Spacing = 8, Children = { ScreenParts.Title("Connect to Your Server"), ScreenParts.Detail("Choose your Tarven server. Servers on this network appear here.") } },
                new TextBlock { Text = "SERVERS NEARBY", Classes = { "eyebrow", "subdued" } },
                searching,
                nearby,
                typed,
                back,
            },
        };
    }

    /// <summary>Where the fingerprint to compare shows, wherever the server runs.</summary>
    internal const string FingerprintHint =
        "It must match the fingerprint the server shows: on its setup page in a browser, in the output of its installation or “tarven status” on a Linux server, or in Tarven on the Mac or Linux PC that is the server, under Settings › Advanced › Server Connection.";

    /// <summary>Where a pairing code comes from, for the code typed here.</summary>
    internal const string CodeHint =
        "Create the code on a device that is already connected: in Tarven under Settings › Profiles and Devices › Add a Device › Create Code, in Tarven in a browser, or with “sudo tarven pair” on a Linux server. A code works once and for five minutes.";

    private StackPanel Verifier()
    {
        var name = new TextBlock { FontSize = 22, FontWeight = FontWeight.Bold, HorizontalAlignment = HorizontalAlignment.Center, TextWrapping = TextWrapping.Wrap };
        name[!TextBlock.TextProperty] = new Binding("Inspected.Info.Name");
        var address = new TextBlock { Classes = { "subdued" }, HorizontalAlignment = HorizontalAlignment.Center };
        address[!TextBlock.TextProperty] = new Binding("Inspected.Address.Authority");
        var fingerprint = new TextBlock { FontSize = 20, FontFamily = new FontFamily("monospace"), FontWeight = FontWeight.SemiBold, HorizontalAlignment = HorizontalAlignment.Center };
        fingerprint[!TextBlock.TextProperty] = new Binding(nameof(ConnectionModel.DisplayFingerprint));
        AutomationProperties.SetName(fingerprint, "Server Fingerprint");
        var matches = new CheckBox { Content = "The fingerprints match", HorizontalAlignment = HorizontalAlignment.Center };
        matches[!ToggleButton.IsCheckedProperty] = new Binding(nameof(ConnectionModel.FingerprintsMatch)) { Mode = BindingMode.TwoWay };
        var code = new TextBox { PlaceholderText = "Pairing code", MaxLength = 9, FontSize = 22, HorizontalContentAlignment = HorizontalAlignment.Center, Width = 220, HorizontalAlignment = HorizontalAlignment.Center };
        code[!TextBox.TextProperty] = new Binding(nameof(ConnectionModel.Code)) { Mode = BindingMode.TwoWay };
        AutomationProperties.SetName(code, "Pairing Code");
        var pair = new Button { Content = "Pair This PC", Classes = { "primary" }, HorizontalAlignment = HorizontalAlignment.Center };
        pair[!IsEnabledProperty] = new Binding(nameof(ConnectionModel.CanPair));
        pair[!IsVisibleProperty] = new Binding(nameof(ConnectionModel.ShowsCodeEntry));
        pair.Click += async (_, _) => await model.PairAsync();
        code.KeyDown += async (_, e) =>
        {
            if (e.Key == Avalonia.Input.Key.Enter) await model.PairAsync();
        };
        // With "device-requests-v1" the next step asks the server; the owner allows this PC elsewhere.
        var ask = new Button { Content = "Continue", Classes = { "primary" }, HorizontalAlignment = HorizontalAlignment.Center, MinWidth = 180 };
        AutomationProperties.SetName(ask, "Continue");
        ask[!IsEnabledProperty] = new Binding(nameof(ConnectionModel.FingerprintsMatch));
        ask.Click += (_, _) => model.AskToJoin();
        var codeEntry = new StackPanel
        {
            Spacing = 12,
            Children =
            {
                new Separator { Margin = new Thickness(0, 6) },
                new TextBlock { Text = "2. Enter the pairing code", FontWeight = FontWeight.SemiBold },
                new TextBlock { Text = CodeHint, Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap },
                code,
            },
        };
        codeEntry[!IsVisibleProperty] = new Binding(nameof(ConnectionModel.ShowsCodeEntry));
        var back = new Button { Content = "Back", Classes = { "link" }, HorizontalAlignment = HorizontalAlignment.Center };
        back.Click += (_, _) => model.Back();
        var asking = new StackPanel { Spacing = 0, Children = { ask } };
        void ShowAsk() => asking.IsVisible = model.SupportsDeviceRequests && !model.ShowsCodeEntry;
        model.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(ConnectionModel.ShowsCodeEntry) or nameof(ConnectionModel.SupportsDeviceRequests)) ShowAsk();
        };
        ShowAsk();
        return new StackPanel
        {
            Spacing = 16,
            Children =
            {
                ScreenParts.Symbol("IconServer", 46),
                new StackPanel { Spacing = 4, Children = { name, address } },
                new Border
                {
                    Classes = { "card" },
                    Padding = new Thickness(24),
                    Child = new StackPanel
                    {
                        Spacing = 12,
                        Children =
                        {
                            new TextBlock { Text = "1. Compare the fingerprint", FontWeight = FontWeight.SemiBold },
                            new TextBlock { Text = FingerprintHint, Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap },
                            fingerprint,
                            matches,
                            codeEntry,
                        },
                    },
                },
                asking,
                pair,
                back,
            },
        };
    }

    /// <summary>The waiting screen: the code large, where to allow this PC, and the way back to typing a code.</summary>
    private void FillWaiting()
    {
        waiting.Children.Clear();
        if (model.Request is not { } request) return;
        var code = new SelectableTextBlock
        {
            Text = request.Code.Length > 0 ? request.Code : "…",
            FontSize = 44,
            FontWeight = FontWeight.Bold,
            FontFamily = new FontFamily("monospace"),
            HorizontalAlignment = HorizontalAlignment.Center,
        };
        AutomationProperties.SetName(code, "Device Code");
        waiting.Children.Add(ScreenParts.Symbol("IconComputer", 46));
        waiting.Children.Add(new StackPanel
        {
            Spacing = 8,
            Children = { ScreenParts.Title("Allow This PC"), ScreenParts.Detail($"{request.ServerName} needs to let this PC in once.") },
        });
        waiting.Children.Add(new Border
        {
            Classes = { "card" },
            Padding = new Thickness(24),
            Child = new StackPanel
            {
                Spacing = 14,
                Children =
                {
                    code,
                    new TextBlock
                    {
                        Text = "Allow this PC on tarven.local or in another Tarven app. Allow it only where this code shows.",
                        TextWrapping = TextWrapping.Wrap,
                        TextAlignment = TextAlignment.Center,
                    },
                    new TextBlock
                    {
                        Text = request.State switch
                        {
                            DeviceRequestState.Starting => "Asking the server…",
                            DeviceRequestState.Denied => request.Message ?? "The server didn't allow this PC.",
                            DeviceRequestState.Retrying => request.Message ?? "The server can't be asked right now. Tarven tries again.",
                            _ => "Waiting for the owner… A new code follows after five minutes.",
                        },
                        Classes = { "subdued" },
                        TextWrapping = TextWrapping.Wrap,
                        TextAlignment = TextAlignment.Center,
                    },
                },
            },
        });
        if (request.State == DeviceRequestState.Denied)
        {
            var again = new Button { Content = "Ask Again", Classes = { "primary" }, HorizontalAlignment = HorizontalAlignment.Center };
            again.Click += (_, _) => model.AskAgain();
            waiting.Children.Add(again);
        }
        var instead = new Button { Content = "Enter a Code Instead", Classes = { "chip" }, HorizontalAlignment = HorizontalAlignment.Center };
        AutomationProperties.SetName(instead, "Enter a Code Instead");
        instead.Click += (_, _) => model.EnterCodeInstead();
        var back = new Button { Content = "Back", Classes = { "link" }, HorizontalAlignment = HorizontalAlignment.Center };
        back.Click += (_, _) => model.Back();
        waiting.Children.Add(instead);
        waiting.Children.Add(back);
    }

    private DeviceRequestModel? watched;

    private void WatchRequest()
    {
        if (ReferenceEquals(watched, model.Request)) return;
        if (watched is not null) watched.PropertyChanged -= OnRequestChanged;
        watched = model.Request;
        if (watched is not null) watched.PropertyChanged += OnRequestChanged;
        FillWaiting();
    }

    private void OnRequestChanged(object? sender, PropertyChangedEventArgs e) => FillWaiting();

    private void OnModelChanged(object? sender, PropertyChangedEventArgs e) => Update();

    private void OnNearbyChanged(object? sender, NotifyCollectionChangedEventArgs e) => RebuildNearby();

    private void Update()
    {
        WatchRequest();
        chooser.IsVisible = !model.IsVerifying;
        verifier.IsVisible = model.IsVerifying && !model.IsWaiting;
        waiting.IsVisible = model.IsWaiting;
        error.Text = model.Error;
        error.IsVisible = model.Error is not null;
        IsEnabled = true;
        Cursor = model.IsBusy ? new Avalonia.Input.Cursor(Avalonia.Input.StandardCursorType.Wait) : null;
    }

    private void RebuildNearby()
    {
        nearby.Children.Clear();
        foreach (var server in model.Nearby)
        {
            var button = WelcomeView.Choice(server.Name, server.Address.Authority, "IconServer", recommended: false);
            button.Click += async (_, _) => await model.ChooseAsync(server);
            nearby.Children.Add(button);
        }
        searching.IsVisible = model.Nearby.Count == 0;
    }
}
