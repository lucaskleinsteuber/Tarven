using System.ComponentModel;
using Tarven.Linux.Core.Connection;
using Tarven.Linux.Core.Flow;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;

namespace Tarven.Linux.Views;

/// <summary>
/// The first screen: looking for a server at home starts at once. When one is found, connecting to it
/// comes first; otherwise connecting by address and setting up this PC are offered alike, and the
/// server's card appears as soon as one shows up.
/// </summary>
public sealed class WelcomeView : UserControl
{
    private readonly AppFlow flow;
    private readonly NearbyServers? nearby;
    private readonly Action<DiscoveredServer>? connect;
    private readonly Action<string>? connectAddress;
    private readonly Action? showAround;
    private readonly StackPanel body = new() { Spacing = 26, Margin = new Thickness(40), MaxWidth = 560, VerticalAlignment = VerticalAlignment.Center };

    /// <param name="nearby">Servers announced at home; null where nothing is looked for.</param>
    /// <param name="connect">Connects to a server found at home.</param>
    /// <param name="connectAddress">Connects to a typed address.</param>
    /// <param name="showAround">"Show Me Around First": the introduction's explanation.</param>
    public WelcomeView(AppFlow flow, NearbyServers? nearby = null, Action<DiscoveredServer>? connect = null, Action<string>? connectAddress = null,
        Action? showAround = null)
    {
        this.flow = flow;
        this.nearby = nearby;
        this.connect = connect;
        this.connectAddress = connectAddress;
        this.showAround = showAround;
        Content = ScreenParts.Backdrop(new ScrollViewer { Content = body });
        Build();
        if (nearby is not null)
        {
            nearby.PropertyChanged += OnNearbyChanged;
            DetachedFromVisualTree += (_, _) =>
            {
                nearby.PropertyChanged -= OnNearbyChanged;
                nearby.Dispose();
            };
        }
    }

    /// <summary>What the page offers now.</summary>
    internal FirstPageState State => nearby?.First is not null && connect is not null ? FirstPageState.ServerFound : FirstPageState.NoServer;

    private void OnNearbyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(NearbyServers.State)) Build();
    }

    private void Build()
    {
        body.Children.Clear();
        body.Children.Add(ScreenParts.Symbol(State == FirstPageState.ServerFound ? "IconServer" : "IconTarven", 58));
        if (State == FirstPageState.ServerFound && nearby?.First is { } found) Found(found);
        else NoServer();
    }

    private void Found(DiscoveredServer found)
    {
        body.Children.Add(Heading(NearbyServers.FoundTitle(found), "Connect this PC to watch your library here. You compare the server's fingerprint and allow this PC once."));
        var join = new Button { Content = "Connect", Classes = { "primary" }, HorizontalAlignment = HorizontalAlignment.Center, MinWidth = 200, IsDefault = true };
        AutomationProperties.SetName(join, "Connect to " + found.Name);
        join.Click += (_, _) => connect?.Invoke(found);
        var host = Choice("Set Up This PC as a Server", "For a library on this PC's own drives. Tarven starts and stops the server for you.", "IconComputer", recommended: false);
        host.Click += (_, _) => flow.ChooseMode(OperatingMode.Host);
        body.Children.Add(join);
        body.Children.Add(host);
        if (showAround is not null)
        {
            var around = new Button { Content = "Show Me Around First", Classes = { "link" }, HorizontalAlignment = HorizontalAlignment.Center };
            around.Click += (_, _) => showAround();
            body.Children.Add(around);
        }
    }

    private void NoServer()
    {
        body.Children.Add(Heading("Welcome to Tarven", "Connect to the Tarven server you have at home, or make this PC the server."));
        // Connecting by address shows right away, not under Advanced.
        var address = new TextBox { PlaceholderText = "Address, for example 192.168.1.20", MinWidth = 260 };
        AutomationProperties.SetName(address, "Server Address");
        var go = new Button { Content = "Connect", Classes = { "chip" } };
        AutomationProperties.SetName(go, "Connect to Address");
        void Go()
        {
            if (connectAddress is not null) connectAddress((address.Text ?? "").Trim());
            else flow.ChooseMode(OperatingMode.Client);
        }
        go.Click += (_, _) => Go();
        address.KeyDown += (_, e) =>
        {
            if (e.Key == Avalonia.Input.Key.Enter) Go();
        };
        var connectCard = new Border
        {
            Classes = { "card" },
            Padding = new Thickness(18, 16),
            Child = new StackPanel
            {
                Spacing = 10,
                Children =
                {
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Spacing = 12,
                        Children =
                        {
                            ScreenParts.Symbol("IconNetwork", 22),
                            new TextBlock { Text = "Connect to a Server", FontSize = 16, FontWeight = FontWeight.SemiBold, VerticalAlignment = VerticalAlignment.Center },
                        },
                    },
                    new TextBlock { Text = "A Tarven Server already runs on another computer at home. Servers that announce themselves appear here.", Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap },
                    new DockPanel { Children = { go.Also(c => { DockPanel.SetDock(c, Dock.Right); c.Margin = new Thickness(10, 0, 0, 0); }), address } },
                },
            },
        };
        AutomationProperties.SetName(connectCard, "Connect to a Server");
        var host = Choice("Set Up This PC", "This PC becomes your server. Tarven starts and stops it for you.", "IconComputer", recommended: false);
        host.Click += (_, _) => flow.ChooseMode(OperatingMode.Host);
        body.Children.Add(new StackPanel { Spacing = 14, Children = { connectCard, host } });
        if (nearby is not null)
            body.Children.Add(new TextBlock { Text = "Looking for servers on your network…", Classes = { "subdued" }, HorizontalAlignment = HorizontalAlignment.Center });
    }

    private static StackPanel Heading(string title, string detail) => new()
    {
        Spacing = 8,
        Children = { ScreenParts.Title(title), ScreenParts.Detail(detail) },
    };

    internal static Button Choice(string title, string detail, string symbol, bool recommended)
    {
        var button = new Button
        {
            Classes = { "choice" },
            Content = new DockPanel
            {
                LastChildFill = true,
                Children =
                {
                    new Border { Classes = { "choiceSymbol" }, Child = ScreenParts.Symbol(symbol, 23).Also(icon => icon.ClearValue(PathIcon.ForegroundProperty)) }.Also(b => DockPanel.SetDock(b, Dock.Left)),
                    ScreenParts.Symbol("IconChevronRight", 14, new SolidColorBrush(Color.FromArgb(0x59, 0xFF, 0xFF, 0xFF)))
                        .Also(c => { DockPanel.SetDock(c, Dock.Right); c.VerticalAlignment = VerticalAlignment.Center; }),
                    new StackPanel
                    {
                        Spacing = 4,
                        Margin = new Thickness(16, 0, 12, 0),
                        VerticalAlignment = VerticalAlignment.Center,
                        Children =
                        {
                            new TextBlock { Text = title, FontSize = 16, FontWeight = FontWeight.SemiBold },
                            new TextBlock { Text = detail, Classes = { "subdued" }, TextWrapping = TextWrapping.Wrap },
                        },
                    },
                },
            },
        };
        if (recommended) button.Classes.Add("recommended");
        AutomationProperties.SetName(button, title);
        return button;
    }
}
