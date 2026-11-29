using Tarven.Contracts;
using Tarven.Linux.Core.Api;
using Tarven.Linux.Core.Management;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Tarven.Linux.Management.AdminScope;

namespace Tarven.Linux.Management;

/// <summary>The parts both places use: a waiting device with Deny and Allow, and a code field when the server needs it typed.</summary>
internal static class DeviceApprovalViews
{
    public static string PlatformName(string? platform) => platform switch
    {
        "macos" => "Mac",
        "linux" => "Linux PC",
        "ios" => "iPhone or iPad",
        "tvos" => "Apple TV",
        "web" => "Web browser",
        _ => "Device",
    };

    /// <summary>Deny and Allow for one waiting device; <paramref name="answered"/> runs after either.</summary>
    public static StackPanel Answer(AdminScope scope, DeviceApprovals approvals, DeviceAuthorizationPendingRequest request, TextBlock problem, Action answered)
    {
        var typed = new TextBox { PlaceholderText = "Code on the device", MaxLength = 9, Width = 170, IsVisible = DeviceApprovals.NeedsTypedCode(request) };
        AutomationProperties.SetName(typed, "Code for " + request.DeviceName);
        var deny = new Button { Content = "Deny", Classes = { "chip" } };
        AutomationProperties.SetName(deny, "Deny " + request.DeviceName);
        var allow = new Button { Content = "Allow", Classes = { "primary" } };
        AutomationProperties.SetName(allow, "Allow " + request.DeviceName);
        deny.Click += async (_, _) =>
        {
            if (await scope.RunAsync(() => approvals.DenyAsync(request), problem)) answered();
        };
        allow.Click += async (_, _) =>
        {
            string? failure = null;
            if (!await scope.RunAsync(async () => failure = await approvals.AllowAsync(request, typed.Text), problem)) return;
            if (failure is not null)
            {
                problem.Text = failure;
                problem.IsVisible = true;
                return;
            }
            answered();
        };
        return new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, HorizontalAlignment = HorizontalAlignment.Right, Children = { typed, deny, allow } };
    }
}

/// <summary>
/// The owner's banner over the library: "Living Room TV wants to connect · Allow it only if it shows
/// 1234 5678", with Deny and Allow. It asks the server every six seconds while the window is in front.
/// </summary>
public sealed class DeviceApprovalBanner : IDisposable
{
    private readonly AdminScope scope;
    private readonly Panel host;
    private readonly CancellationTokenSource stop = new();

    public DeviceApprovalBanner(AdminScope scope, Panel host, Func<bool> active)
    {
        this.scope = scope;
        this.host = host;
        Approvals = new DeviceApprovals(scope.Client, active);
        Approvals.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(DeviceApprovals.Current)) Dispatcher.UIThread.Post(Render);
        };
        Running = Approvals.RunAsync(stop.Token);
    }

    internal DeviceApprovals Approvals { get; }

    internal Task Running { get; }

    internal void Render()
    {
        host.Children.Clear();
        if (Approvals.Current is not { } request) return;
        var problem = Message();
        host.Children.Add(new Border
        {
            Classes = { "banner" },
            Child = new StackPanel
            {
                Spacing = 10,
                Children =
                {
                    new TextBlock { Text = DeviceApprovals.Title(request), FontWeight = FontWeight.SemiBold, TextWrapping = TextWrapping.Wrap },
                    new TextBlock { Text = $"{DeviceApprovalViews.PlatformName(request.Platform)} · {DeviceApprovals.Detail(request)}", TextWrapping = TextWrapping.Wrap },
                    problem,
                    DeviceApprovalViews.Answer(scope, Approvals, request, problem, Render),
                },
            },
        });
    }

    public void Dispose()
    {
        stop.Cancel();
        stop.Dispose();
        host.Children.Clear();
    }
}

/// <summary>Settings › Profiles and Devices › Waiting to Connect: every device that asked, to allow or deny.</summary>
public sealed class WaitingDevicesList : StackPanel
{
    private readonly AdminScope scope;
    private readonly DeviceApprovals approvals;
    private readonly TextBlock problem = Message();

    public WaitingDevicesList(AdminScope scope)
    {
        this.scope = scope;
        Spacing = 10;
        approvals = new DeviceApprovals(scope.Client, () => true);
        Loading = ReloadAsync();
    }

    internal Task Loading { get; }

    internal async Task ReloadAsync()
    {
        try
        {
            await approvals.RefreshAsync();
        }
        catch (Exception failure) when (failure is TarvenApiException or HttpRequestException)
        {
            problem.Text = Describe(failure);
            problem.IsVisible = true;
        }
        Fill();
    }

    private void Fill()
    {
        Children.Clear();
        Children.Add(new TextBlock { Text = "Waiting to Connect", FontWeight = FontWeight.SemiBold });
        if (approvals.Pending.Count == 0)
        {
            Children.Add(Note("No device is waiting. A new device that asks to connect appears here and over the library; allow it only if it shows the same code."));
        }
        foreach (var request in approvals.Pending)
        {
            Children.Add(new DockPanel
            {
                Children =
                {
                    DeviceApprovalViews.Answer(scope, approvals, request, problem, Fill).Also(a => DockPanel.SetDock(a, Dock.Right)),
                    new StackPanel
                    {
                        Spacing = 2,
                        VerticalAlignment = VerticalAlignment.Center,
                        Children =
                        {
                            new TextBlock { Text = request.DeviceName, FontWeight = FontWeight.SemiBold },
                            new TextBlock
                            {
                                Text = $"{DeviceApprovalViews.PlatformName(request.Platform)} · {(request.Code is { Length: > 0 } code ? "Shows " + TarvenApi.ShowCode(code) : "Type the code it shows")}",
                                Classes = { "subdued" },
                                FontSize = 12,
                            },
                        },
                    },
                },
            });
        }
        Children.Add(problem);
    }
}
