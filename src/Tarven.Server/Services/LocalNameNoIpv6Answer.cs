using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;

namespace Tarven.Server.Services;

/// <summary>
/// Says at once that the easy name (<c>tarven.local</c>, <see cref="LocalWebName"/>) has no IPv6
/// address. The mDNS library answers only the IPv4 address and stays silent when asked for IPv6,
/// so a Mac that asks for both waits seconds for an answer that never comes: longer than an app's
/// quick check whether the server is awake, which then took a server that was up for asleep. An
/// NSEC record that names only the A record is the negative answer of RFC 6762 §6.1: the asker
/// knows there is nothing else and uses the IPv4 address right away. Nothing is stored; a failure
/// here leaves discovery as it was.
/// </summary>
public sealed class LocalNameNoIpv6Answer : IDisposable
{
    public const int Port = 5353;
    public const ushort TypeAaaa = 28;
    public const ushort TypeNsec = 47;
    /// <summary>As long as the library keeps the address record.</summary>
    public const uint TimeToLive = 120;
    private static readonly IPAddress Group = IPAddress.Parse("224.0.0.251");

    private readonly string hostName;
    private readonly Socket socket;
    private readonly CancellationTokenSource stop = new();
    private readonly Dictionary<int, long> lastAnswer = [];
    private bool disposed;

    private LocalNameNoIpv6Answer(string hostName, Socket socket)
    {
        this.hostName = hostName;
        this.socket = socket;
    }

    /// <summary>Starts answering for the host name ("tarven.local"); null when the socket can't be opened.</summary>
    public static LocalNameNoIpv6Answer? TryStart(string hostName)
    {
        Socket? socket = null;
        try
        {
            socket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
            socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.PacketInformation, true);
            socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastTimeToLive, 255);
            socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastLoopback, false);
            socket.Bind(new IPEndPoint(IPAddress.Any, Port));
            var joined = 0;
            foreach (var index in MulticastInterfaces())
            {
                try
                {
                    socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.AddMembership, new MulticastOption(Group, index));
                    joined++;
                }
                catch (SocketException) { }
            }
            if (joined == 0)
            {
                socket.Dispose();
                return null;
            }
            var answer = new LocalNameNoIpv6Answer(hostName, socket);
            _ = answer.ListenAsync();
            return answer;
        }
        catch (Exception exception) when (exception is SocketException or PlatformNotSupportedException or NetworkInformationException)
        {
            socket?.Dispose();
            return null;
        }
    }

    private static List<int> MulticastInterfaces() =>
        NetworkInterface.GetAllNetworkInterfaces()
            .Where(adapter => adapter.OperationalStatus == OperationalStatus.Up && adapter.SupportsMulticast
                && adapter.NetworkInterfaceType != NetworkInterfaceType.Loopback
                && adapter.Supports(NetworkInterfaceComponent.IPv4))
            .Select(adapter => adapter.GetIPProperties().GetIPv4Properties()?.Index ?? -1)
            .Where(index => index >= 0)
            .Distinct()
            .ToList();

    private async Task ListenAsync()
    {
        var buffer = new byte[9000];
        var answer = NoIpv6Message(hostName);
        while (!stop.IsCancellationRequested)
        {
            SocketReceiveMessageFromResult received;
            try
            {
                received = await socket.ReceiveMessageFromAsync(buffer, SocketFlags.None, new IPEndPoint(IPAddress.Any, 0), stop.Token);
            }
            catch (Exception exception) when (exception is OperationCanceledException or ObjectDisposedException or SocketException)
            {
                return;
            }
            if (!AsksForIpv6(buffer.AsSpan(0, received.ReceivedBytes), hostName)) continue;
            var index = received.PacketInformation.Interface;
            var now = Environment.TickCount64;
            // At most one answer a second per network, like the library's own answers (RFC 6762 §6).
            if (lastAnswer.TryGetValue(index, out var last) && now - last < 1000) continue;
            lastAnswer[index] = now;
            try
            {
                socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastInterface, IPAddress.HostToNetworkOrder(index));
                await socket.SendToAsync(answer, SocketFlags.None, new IPEndPoint(Group, Port), stop.Token);
            }
            catch (Exception exception) when (exception is OperationCanceledException or ObjectDisposedException)
            {
                return;
            }
            catch (SocketException) { }
        }
    }

    /// <summary>True for an mDNS query (not a response) that asks for the IPv6 address of the host name.</summary>
    internal static bool AsksForIpv6(ReadOnlySpan<byte> message, string hostName)
    {
        if (message.Length < 12) return false;
        if ((message[2] & 0x80) != 0) return false;
        var questions = (message[4] << 8) | message[5];
        var offset = 12;
        for (var question = 0; question < questions; question++)
        {
            if (!TryReadName(message, ref offset, out var name) || offset + 4 > message.Length) return false;
            var type = (ushort)((message[offset] << 8) | message[offset + 1]);
            offset += 4;
            if (type == TypeAaaa && string.Equals(name, hostName.TrimEnd('.'), StringComparison.OrdinalIgnoreCase)) return true;
        }
        return false;
    }

    /// <summary>
    /// A response with one NSEC record for the host name that lists only A: "this name has an IPv4
    /// address and nothing else". The cache-flush bit marks this server as the name's only owner.
    /// </summary>
    internal static byte[] NoIpv6Message(string hostName)
    {
        var name = EncodeName(hostName);
        var bitmap = new byte[] { 0x00, 0x01, 0x40 };
        var message = new List<byte>(12 + name.Length * 2 + 16)
        {
            0, 0, 0x84, 0x00, 0, 0, 0, 1, 0, 0, 0, 0,
        };
        message.AddRange(name);
        message.AddRange([(byte)(TypeNsec >> 8), (byte)TypeNsec, 0x80, 0x01]);
        message.AddRange([(byte)(TimeToLive >> 24), (byte)(TimeToLive >> 16), (byte)(TimeToLive >> 8), (byte)TimeToLive]);
        var length = name.Length + bitmap.Length;
        message.AddRange([(byte)(length >> 8), (byte)length]);
        message.AddRange(name);
        message.AddRange(bitmap);
        return [.. message];
    }

    private static byte[] EncodeName(string hostName)
    {
        var bytes = new List<byte>();
        foreach (var label in hostName.TrimEnd('.').Split('.'))
        {
            var encoded = Encoding.ASCII.GetBytes(label);
            if (encoded.Length is 0 or > 63) throw new ArgumentException("Not a host name.", nameof(hostName));
            bytes.Add((byte)encoded.Length);
            bytes.AddRange(encoded);
        }
        bytes.Add(0);
        return [.. bytes];
    }

    private static bool TryReadName(ReadOnlySpan<byte> message, ref int offset, out string name)
    {
        var labels = new List<string>();
        var position = offset;
        var jumped = false;
        for (var steps = 0; steps < 128; steps++)
        {
            if (position >= message.Length) break;
            var length = message[position];
            if (length == 0)
            {
                if (!jumped) offset = position + 1;
                name = string.Join('.', labels);
                return true;
            }
            if ((length & 0xC0) == 0xC0)
            {
                if (position + 1 >= message.Length) break;
                var target = ((length & 0x3F) << 8) | message[position + 1];
                if (!jumped) offset = position + 2;
                jumped = true;
                position = target;
                continue;
            }
            if ((length & 0xC0) != 0 || position + 1 + length > message.Length) break;
            labels.Add(Encoding.ASCII.GetString(message.Slice(position + 1, length)));
            position += 1 + length;
        }
        name = string.Empty;
        return false;
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        stop.Cancel();
        socket.Dispose();
        stop.Dispose();
    }
}
