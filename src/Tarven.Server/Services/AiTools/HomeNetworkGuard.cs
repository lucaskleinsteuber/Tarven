using System.Net;
using System.Net.Sockets;

namespace Tarven.Server.Services.AiTools;

/// <summary>
/// An owner's own AI service (an LLM for translation or a speech service) may only be in the home
/// network (owner's decision, 28.11.2026): this computer, a private network, a link-local address
/// or a Tailscale address. Every connection checks the address it actually reaches, so a name that
/// later points somewhere else (DNS rebinding) is refused as well.
/// </summary>
public static class HomeNetworkGuard
{
    public static bool IsHomeAddress(IPAddress address)
    {
        ArgumentNullException.ThrowIfNull(address);
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        if (IPAddress.IsLoopback(address)) return true;
        if (address.AddressFamily == AddressFamily.InterNetwork)
        {
            var bytes = address.GetAddressBytes();
            return bytes[0] == 10
                || (bytes[0] == 172 && bytes[1] is >= 16 and <= 31)
                || (bytes[0] == 192 && bytes[1] == 168)
                || (bytes[0] == 169 && bytes[1] == 254)
                // 100.64.0.0/10: Tailscale and other carrier-grade NAT addresses in a home network.
                || (bytes[0] == 100 && bytes[1] is >= 64 and <= 127);
        }
        if (address.AddressFamily == AddressFamily.InterNetworkV6)
        {
            var first = address.GetAddressBytes()[0];
            return address.IsIPv6LinkLocal || address.IsIPv6UniqueLocal || (first & 0xFE) == 0xFC;
        }
        return false;
    }

    /// <summary>Whether an address the owner typed is a valid http(s) address; the network is checked when connecting.</summary>
    public static bool TryParse(string? text, out Uri address)
    {
        address = null!;
        if (string.IsNullOrWhiteSpace(text)) return false;
        if (!Uri.TryCreate(text.Trim(), UriKind.Absolute, out var parsed)) return false;
        if (parsed.Scheme is not ("http" or "https") || !string.IsNullOrEmpty(parsed.UserInfo) || parsed.Host.Length == 0) return false;
        address = parsed;
        return true;
    }

    /// <summary>
    /// Whether <paramref name="address"/>'s host resolves only to home addresses right now; a name
    /// with any public address is refused, so the owner learns it at once instead of at the first job.
    /// </summary>
    public static async Task<bool> PointsHomeAsync(Uri address, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(address);
        var addresses = await ResolveAsync(address.IdnHost, cancellationToken);
        return addresses.Length > 0 && addresses.All(IsHomeAddress);
    }

    /// <summary>An HTTP handler whose every connection goes only to a home address.</summary>
    public static SocketsHttpHandler CreateHandler() => new()
    {
        ConnectTimeout = TimeSpan.FromSeconds(10),
        PooledConnectionLifetime = TimeSpan.FromMinutes(2),
        AllowAutoRedirect = false,
        UseProxy = false,
        ConnectCallback = ConnectAsync,
    };

    private static async ValueTask<Stream> ConnectAsync(SocketsHttpConnectionContext context, CancellationToken cancellationToken)
    {
        var addresses = await ResolveAsync(context.DnsEndPoint.Host, cancellationToken);
        if (addresses.Length == 0 || !addresses.All(IsHomeAddress))
            throw new HttpRequestException("Only services in your home network can be used.");
        var socket = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
        try
        {
            await socket.ConnectAsync(addresses, context.DnsEndPoint.Port, cancellationToken);
            return new NetworkStream(socket, ownsSocket: true);
        }
        catch
        {
            socket.Dispose();
            throw;
        }
    }

    private static async Task<IPAddress[]> ResolveAsync(string host, CancellationToken cancellationToken)
    {
        if (IPAddress.TryParse(host.Trim('[', ']'), out var literal)) return [literal];
        try { return await Dns.GetHostAddressesAsync(host, cancellationToken); }
        catch (SocketException) { return []; }
    }
}
