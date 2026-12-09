using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using Haukcode.Mdns;

namespace Tarven.Server.Services;

/// <summary>
/// Answers mDNS host (<c>A</c>, <c>AAAA</c>, <c>ANY</c>) and service (<c>SRV</c>, <c>TXT</c>,
/// <c>ANY</c>) queries for every profile announced by <see cref="BonjourAdvertisementService"/>.
/// <c>Haukcode.Mdns</c>'s <see cref="MdnsAdvertiser"/> answers only <c>PTR</c> queries for the
/// service type, so once the 120-second TTL of its startup announcement expires, direct lookups
/// for <c>tarven.local</c>, <c>Tarven-&lt;id&gt;.local</c> and Bonjour <c>SRV</c> resolutions
/// receive no reply at all. This responder fills that gap per RFC 6762 and RFC 6763: it answers
/// with only the arrival interface's own IPv4 addresses, proves there is no IPv6 address with an
/// <c>NSEC</c> record naming only <c>A</c> (RFC 6762 §6.1), replies unicast to <c>QU</c> and
/// legacy one-shot queries, and listens on both IPv4 and (best-effort) IPv6 multicast. Nothing is
/// stored; a socket failure leaves discovery as it was.
/// </summary>
public sealed class MdnsQueryResponder : IDisposable
{
    public const int Port = 5353;
    public const ushort TypeA = 1;
    public const ushort TypeTxt = 16;
    public const ushort TypeAaaa = 28;
    public const ushort TypeSrv = 33;
    public const ushort TypeNsec = 47;
    public const ushort TypeAny = 255;

    private const ushort ClassIn = 1;
    private const ushort ClassAny = 255;
    private const ushort UnicastFlag = 0x8000;
    private const ushort CacheFlushFlag = 0x8000;

    /// <summary>Matches RFC 6762 §10 and <see cref="MdnsAdvertiser"/> for host and SRV records.</summary>
    public const uint ShortTtl = 120;

    /// <summary>Matches RFC 6762 §10 and <see cref="MdnsAdvertiser"/> for TXT records.</summary>
    public const uint LongTtl = 4500;

    /// <summary>RFC 6762 §6.7 TTL cap for legacy one-shot unicast responses (source port != 5353).</summary>
    public const uint LegacyTtl = 10;

    /// <summary>RFC 6762 §6: at most one multicast answer per second per interface and record set.</summary>
    internal const long MulticastMinIntervalMs = 1000;

    /// <summary>RFC 6762 §5.4: also multicast a QU answer if not multicast within TTL/4 (30 s).</summary>
    internal const long RecentMulticastWindowMs = (ShortTtl / 4) * 1000;

    private const int MaxRateLimitEntries = 256;

    private static readonly IPAddress GroupV4 = IPAddress.Parse("224.0.0.251");
    private static readonly IPAddress GroupV6 = IPAddress.Parse("ff02::fb");

    internal sealed record InterfaceSnapshot(
        IReadOnlyDictionary<int, IReadOnlyList<IPAddress>> ByInterface,
        IReadOnlyList<IPAddress> Fallback)
    {
        public IReadOnlyList<IPAddress> AddressesFor(int interfaceIndex) =>
            interfaceIndex > 0 && ByInterface.TryGetValue(interfaceIndex, out var own) && own.Count > 0
                ? own
                : Fallback;
    }

    internal sealed record DnsQuestion(string[] Labels, ushort Type, ushort RawClass)
    {
        public ushort Class => (ushort)(RawClass & 0x7FFF);
        public bool UnicastRequested => (RawClass & UnicastFlag) != 0;
    }

    internal sealed record ParsedQuery(ushort Id, IReadOnlyList<DnsQuestion> Questions);

    internal sealed record QueryResponse(byte[] Payload, bool UnicastRequested, string RateLimitKey);

    private sealed record AdvertisedHost(string[] Labels, byte[] WireName, string Key);

    private sealed record AdvertisedService(
        string[] InstanceLabels,
        byte[] InstanceWireName,
        string InstanceKey,
        ushort Port,
        AdvertisedHost Host,
        byte[] TxtRdata);

    private sealed record ResourceRecord(
        string DedupKey,
        byte[] WireName,
        ushort Type,
        uint Ttl,
        byte[] Rdata);

    internal sealed class RecordCatalog
    {
        private readonly Dictionary<string, AdvertisedHost> hosts = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, AdvertisedService> services = new(StringComparer.OrdinalIgnoreCase);

        public RecordCatalog(IEnumerable<ServiceProfile> profiles)
        {
            foreach (var profile in profiles)
            {
                var hostLabels = SplitHostLabels(profile.Hostname);
                if (hostLabels.Length == 0 || !TryEncodeLabels(hostLabels, out var hostWire)) continue;
                var hostKey = CanonicalKey(hostLabels);
                if (!hosts.TryGetValue(hostKey, out var host))
                {
                    host = new AdvertisedHost(hostLabels, hostWire, hostKey);
                    hosts[hostKey] = host;
                }

                var instanceLabels = BuildInstanceLabels(profile.InstanceName, profile.ServiceType);
                if (instanceLabels.Length == 0 || !TryEncodeLabels(instanceLabels, out var instanceWire)) continue;
                var instanceKey = CanonicalKey(instanceLabels);
                services[instanceKey] = new AdvertisedService(
                    instanceLabels,
                    instanceWire,
                    instanceKey,
                    profile.Port,
                    host,
                    EncodeTxt(profile.Properties));
            }
        }

        public bool IsEmpty => hosts.Count == 0 && services.Count == 0;

        internal QueryResponse? BuildResponse(
            ReadOnlySpan<byte> queryPacket,
            IReadOnlyList<IPAddress> interfaceAddresses,
            bool isLegacyUnicast)
        {
            if (!TryParseQuery(queryPacket, out var query)) return null;

            var matchedQuestions = new List<DnsQuestion>();
            var answers = new List<ResourceRecord>();
            var answerKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var additionals = new List<ResourceRecord>();
            var additionalKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var rateKeyParts = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            var unicastRequested = false;

            void AddAnswer(ResourceRecord record)
            {
                if (answerKeys.Add(record.DedupKey)) answers.Add(record);
            }

            void AddAdditional(ResourceRecord record)
            {
                if (!answerKeys.Contains(record.DedupKey) && additionalKeys.Add(record.DedupKey))
                    additionals.Add(record);
            }

            void AddHostAddresses(AdvertisedHost host, bool asAnswer)
            {
                foreach (var ip in interfaceAddresses)
                {
                    if (ip.AddressFamily != AddressFamily.InterNetwork) continue;
                    var bytes = ip.GetAddressBytes();
                    var record = new ResourceRecord(
                        $"A|{host.Key}|{ip}",
                        host.WireName,
                        TypeA,
                        ShortTtl,
                        bytes);
                    if (asAnswer) AddAnswer(record);
                    else AddAdditional(record);
                }
            }

            void AddHostNsec(AdvertisedHost host, bool asAnswer)
            {
                var record = new ResourceRecord(
                    $"NSEC|{host.Key}",
                    host.WireName,
                    TypeNsec,
                    ShortTtl,
                    BuildNsecOnlyARdata(host.WireName));
                if (asAnswer) AddAnswer(record);
                else AddAdditional(record);
            }

            foreach (var question in query.Questions)
            {
                var key = CanonicalKey(question.Labels);
                var matched = false;

                if (hosts.TryGetValue(key, out var host) && interfaceAddresses.Count > 0)
                {
                    switch (question.Type)
                    {
                        case TypeA:
                            AddHostAddresses(host, asAnswer: true);
                            if (!isLegacyUnicast) AddHostNsec(host, asAnswer: false);
                            matched = true;
                            break;
                        case TypeAaaa:
                            AddHostNsec(host, asAnswer: true);
                            if (!isLegacyUnicast) AddHostAddresses(host, asAnswer: false);
                            matched = true;
                            break;
                        case TypeAny:
                            AddHostAddresses(host, asAnswer: true);
                            AddHostNsec(host, asAnswer: true);
                            matched = true;
                            break;
                    }
                }
                else if (services.TryGetValue(key, out var service))
                {
                    switch (question.Type)
                    {
                        case TypeSrv:
                            AddAnswer(new ResourceRecord(
                                $"SRV|{service.InstanceKey}",
                                service.InstanceWireName,
                                TypeSrv,
                                ShortTtl,
                                BuildSrvRdata(service.Port, service.Host.WireName)));
                            if (interfaceAddresses.Count > 0)
                            {
                                AddHostAddresses(service.Host, asAnswer: false);
                                if (!isLegacyUnicast) AddHostNsec(service.Host, asAnswer: false);
                            }
                            matched = true;
                            break;
                        case TypeTxt:
                            AddAnswer(new ResourceRecord(
                                $"TXT|{service.InstanceKey}",
                                service.InstanceWireName,
                                TypeTxt,
                                LongTtl,
                                service.TxtRdata));
                            matched = true;
                            break;
                        case TypeAny:
                            AddAnswer(new ResourceRecord(
                                $"SRV|{service.InstanceKey}",
                                service.InstanceWireName,
                                TypeSrv,
                                ShortTtl,
                                BuildSrvRdata(service.Port, service.Host.WireName)));
                            AddAnswer(new ResourceRecord(
                                $"TXT|{service.InstanceKey}",
                                service.InstanceWireName,
                                TypeTxt,
                                LongTtl,
                                service.TxtRdata));
                            if (interfaceAddresses.Count > 0)
                            {
                                AddHostAddresses(service.Host, asAnswer: false);
                                if (!isLegacyUnicast) AddHostNsec(service.Host, asAnswer: false);
                            }
                            matched = true;
                            break;
                    }
                }

                if (!matched) continue;
                matchedQuestions.Add(question);
                rateKeyParts.Add($"{key}:{question.Type.ToString(CultureInfo.InvariantCulture)}");
                if (question.UnicastRequested) unicastRequested = true;
            }

            if (answers.Count == 0) return null;

            // A record promoted to Answer by a later question in the same packet (e.g. A + AAAA)
            // must not be repeated in Additionals.
            additionals.RemoveAll(record => answerKeys.Contains(record.DedupKey));

            var payload = EncodeResponse(
                isLegacyUnicast ? query.Id : (ushort)0,
                isLegacyUnicast ? matchedQuestions : [],
                answers,
                additionals,
                isLegacyUnicast);

            return new QueryResponse(payload, unicastRequested, string.Join(';', rateKeyParts));
        }
    }

    private readonly RecordCatalog catalog;
    private readonly InterfaceSnapshot interfaces;
    private readonly int listenPort;
    private readonly Socket? ipv4Socket;
    private readonly Socket? ipv6Socket;
    private readonly CancellationTokenSource stop = new();
    private readonly Dictionary<(int InterfaceIndex, AddressFamily Family, string Key), long> lastMulticast = [];
    private readonly Lock rateGate = new();
    private bool disposed;

    private MdnsQueryResponder(
        RecordCatalog catalog,
        InterfaceSnapshot interfaces,
        int listenPort,
        Socket? ipv4Socket,
        Socket? ipv6Socket)
    {
        this.catalog = catalog;
        this.interfaces = interfaces;
        this.listenPort = listenPort;
        this.ipv4Socket = ipv4Socket;
        this.ipv6Socket = ipv6Socket;
    }

    /// <summary>Starts answering mDNS queries for the given profiles; null when no socket can open.</summary>
    public static MdnsQueryResponder? TryStart(IEnumerable<ServiceProfile> profiles)
    {
        var catalog = new RecordCatalog(profiles);
        if (catalog.IsEmpty) return null;

        var snapshot = CollectInterfaces();
        if (snapshot.ByInterface.Count == 0) return null;

        var v4 = TryOpenIpv4Socket(snapshot.ByInterface.Keys, Port);
        var v6 = TryOpenIpv6Socket(snapshot.ByInterface.Keys, Port);
        if (v4 is null && v6 is null) return null;

        var responder = new MdnsQueryResponder(catalog, snapshot, Port, v4, v6);
        responder.StartListeners();
        return responder;
    }

    /// <summary>Starts a responder on a caller-supplied bound socket for deterministic local tests.</summary>
    internal static MdnsQueryResponder StartForTesting(
        IEnumerable<ServiceProfile> profiles,
        InterfaceSnapshot interfaces,
        Socket socket)
    {
        var catalog = new RecordCatalog(profiles);
        var boundPort = ((IPEndPoint)socket.LocalEndPoint!).Port;
        var v4 = socket.AddressFamily == AddressFamily.InterNetwork ? socket : null;
        var v6 = socket.AddressFamily == AddressFamily.InterNetworkV6 ? socket : null;
        var responder = new MdnsQueryResponder(catalog, interfaces, boundPort, v4, v6);
        responder.StartListeners();
        return responder;
    }

    private void StartListeners()
    {
        if (ipv4Socket is not null) _ = ListenAsync(ipv4Socket, isIpv6: false);
        if (ipv6Socket is not null) _ = ListenAsync(ipv6Socket, isIpv6: true);
    }

    private static Socket? TryOpenIpv4Socket(IEnumerable<int> interfaceIndices, int port)
    {
        Socket? socket = null;
        try
        {
            socket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
            socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.PacketInformation, true);
            socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastTimeToLive, 255);
            socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastLoopback, false);
            socket.Bind(new IPEndPoint(IPAddress.Any, port));
            var joined = 0;
            foreach (var index in interfaceIndices)
            {
                try
                {
                    socket.SetSocketOption(
                        SocketOptionLevel.IP,
                        SocketOptionName.AddMembership,
                        new MulticastOption(GroupV4, index));
                    joined++;
                }
                catch (SocketException) { }
            }
            if (joined == 0)
            {
                socket.Dispose();
                return null;
            }
            return socket;
        }
        catch (Exception exception) when (exception is SocketException or PlatformNotSupportedException or NetworkInformationException)
        {
            socket?.Dispose();
            return null;
        }
    }

    private static Socket? TryOpenIpv6Socket(IEnumerable<int> interfaceIndices, int port)
    {
        if (!Socket.OSSupportsIPv6) return null;
        Socket? socket = null;
        try
        {
            socket = new Socket(AddressFamily.InterNetworkV6, SocketType.Dgram, ProtocolType.Udp);
            socket.DualMode = false;
            socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            socket.SetSocketOption(SocketOptionLevel.IPv6, SocketOptionName.PacketInformation, true);
            socket.SetSocketOption(SocketOptionLevel.IPv6, SocketOptionName.MulticastTimeToLive, 255);
            socket.SetSocketOption(SocketOptionLevel.IPv6, SocketOptionName.MulticastLoopback, false);
            socket.Bind(new IPEndPoint(IPAddress.IPv6Any, port));
            var joined = 0;
            foreach (var index in interfaceIndices)
            {
                try
                {
                    socket.SetSocketOption(
                        SocketOptionLevel.IPv6,
                        SocketOptionName.AddMembership,
                        new IPv6MulticastOption(GroupV6, index));
                    joined++;
                }
                catch (SocketException) { }
            }
            if (joined == 0)
            {
                socket.Dispose();
                return null;
            }
            return socket;
        }
        catch (Exception exception) when (exception is SocketException or PlatformNotSupportedException or NetworkInformationException)
        {
            socket?.Dispose();
            return null;
        }
    }

    internal static InterfaceSnapshot CollectInterfaces()
    {
        var byInterface = new Dictionary<int, IReadOnlyList<IPAddress>>();
        var physical = new List<IPAddress>();
        var virtualAddresses = new List<IPAddress>();

        foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (adapter.OperationalStatus != OperationalStatus.Up
                || !adapter.SupportsMulticast
                || adapter.NetworkInterfaceType == NetworkInterfaceType.Loopback
                || IsPointToPoint(adapter))
            {
                continue;
            }

            IPInterfaceProperties ipProperties;
            IPv4InterfaceProperties? ipv4Properties;
            try
            {
                ipProperties = adapter.GetIPProperties();
                ipv4Properties = ipProperties.GetIPv4Properties();
            }
            catch (Exception exception) when (exception is NetworkInformationException or PlatformNotSupportedException)
            {
                continue;
            }

            if (ipv4Properties is null || ipv4Properties.Index < 0) continue;

            var addresses = ipProperties.UnicastAddresses
                .Select(unicast => unicast.Address)
                .Where(address => address.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(address))
                .Distinct()
                .ToArray();

            if (addresses.Length == 0) continue;

            byInterface[ipv4Properties.Index] = addresses;
            if (IsLikelyVirtual(adapter)) virtualAddresses.AddRange(addresses);
            else physical.AddRange(addresses);
        }

        var fallback = physical.Concat(virtualAddresses).Distinct().ToArray();
        return new InterfaceSnapshot(byInterface, fallback);
    }

    private static bool IsPointToPoint(NetworkInterface adapter)
    {
        if (adapter.NetworkInterfaceType is NetworkInterfaceType.Tunnel or NetworkInterfaceType.Ppp)
            return true;
        if (OperatingSystem.IsLinux())
        {
            try
            {
                var path = $"/sys/class/net/{adapter.Name}/type";
                if (File.Exists(path)
                    && int.TryParse(File.ReadAllText(path).Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var arpType))
                {
                    return arpType != 1;
                }
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        return false;
    }

    private static bool IsLikelyVirtual(NetworkInterface adapter)
    {
        if (OperatingSystem.IsLinux())
        {
            try
            {
                var target = Directory.ResolveLinkTarget($"/sys/class/net/{adapter.Name}", returnFinalTarget: true);
                if (target is not null)
                    return target.FullName.Contains("/devices/virtual/", StringComparison.OrdinalIgnoreCase);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        var mac = adapter.GetPhysicalAddress().GetAddressBytes();
        if (mac.Length == 6 && ((mac[0] == 0x02 && mac[1] == 0x42)
            || (mac[0] == 0x00 && mac[1] == 0x15 && mac[2] == 0x5D)
            || (mac[0] == 0x00 && mac[1] == 0x50 && mac[2] == 0x56)
            || (mac[0] == 0x00 && mac[1] == 0x0C && mac[2] == 0x29)
            || (mac[0] == 0x08 && mac[1] == 0x00 && mac[2] == 0x27)))
        {
            return true;
        }

        var text = $"{adapter.Name} {adapter.Description}";
        return text.Contains("docker", StringComparison.OrdinalIgnoreCase)
            || text.Contains("veth", StringComparison.OrdinalIgnoreCase)
            || text.Contains("virtual", StringComparison.OrdinalIgnoreCase)
            || text.Contains("vmware", StringComparison.OrdinalIgnoreCase)
            || text.Contains("hyper-v", StringComparison.OrdinalIgnoreCase);
    }

    private async Task ListenAsync(Socket socket, bool isIpv6)
    {
        var buffer = new byte[9000];
        EndPoint anyRemote = isIpv6 ? new IPEndPoint(IPAddress.IPv6Any, 0) : new IPEndPoint(IPAddress.Any, 0);
        var family = isIpv6 ? AddressFamily.InterNetworkV6 : AddressFamily.InterNetwork;

        while (!stop.IsCancellationRequested)
        {
            SocketReceiveMessageFromResult received;
            try
            {
                received = await socket.ReceiveMessageFromAsync(buffer, SocketFlags.None, anyRemote, stop.Token).ConfigureAwait(false);
            }
            catch (Exception exception) when (exception is OperationCanceledException or ObjectDisposedException)
            {
                return;
            }
            catch (SocketException)
            {
                if (stop.IsCancellationRequested) return;
                // Keep listening after transient socket/ICMP errors instead of going silently deaf.
                try { await Task.Delay(250, stop.Token).ConfigureAwait(false); }
                catch (OperationCanceledException) { return; }
                continue;
            }

            if (received.RemoteEndPoint is not IPEndPoint remote) continue;
            var interfaceIndex = received.PacketInformation.Interface;
            var addresses = interfaces.AddressesFor(interfaceIndex);
            var isLegacy = remote.Port != listenPort;

            var response = catalog.BuildResponse(buffer.AsSpan(0, received.ReceivedBytes), addresses, isLegacy);
            if (response is null) continue;

            try
            {
                if (isLegacy)
                {
                    await SendUnicastAsync(socket, response.Payload, remote, interfaceIndex).ConfigureAwait(false);
                    continue;
                }

                var now = Environment.TickCount64;
                var rateKey = (interfaceIndex, family, response.RateLimitKey);

                if (response.UnicastRequested)
                {
                    // RFC 6762 §5.4: reply unicast immediately (reliable over Wi-Fi) and also
                    // multicast if this record set has not been multicast within TTL/4.
                    await SendUnicastAsync(socket, response.Payload, remote, interfaceIndex).ConfigureAwait(false);
                    if (ShouldMulticast(rateKey, now, RecentMulticastWindowMs))
                    {
                        await SendMulticastAsync(socket, response.Payload, isIpv6, interfaceIndex).ConfigureAwait(false);
                    }
                }
                else if (ShouldMulticast(rateKey, now, MulticastMinIntervalMs))
                {
                    await SendMulticastAsync(socket, response.Payload, isIpv6, interfaceIndex).ConfigureAwait(false);
                }
            }
            catch (Exception exception) when (exception is OperationCanceledException or ObjectDisposedException)
            {
                return;
            }
            catch (SocketException) { }
        }
    }

    private async Task SendUnicastAsync(Socket socket, byte[] payload, IPEndPoint remote, int interfaceIndex)
    {
        var destination = remote;
        if (remote.Address.AddressFamily == AddressFamily.InterNetworkV6
            && remote.Address.IsIPv6LinkLocal
            && remote.Address.ScopeId == 0
            && interfaceIndex > 0)
        {
            var scoped = new IPAddress(remote.Address.GetAddressBytes(), interfaceIndex);
            destination = new IPEndPoint(scoped, remote.Port);
        }
        await socket.SendToAsync(payload, SocketFlags.None, destination, stop.Token).ConfigureAwait(false);
    }

    private async Task SendMulticastAsync(Socket socket, byte[] payload, bool isIpv6, int interfaceIndex)
    {
        if (interfaceIndex > 0)
        {
            try
            {
                if (isIpv6)
                    socket.SetSocketOption(SocketOptionLevel.IPv6, SocketOptionName.MulticastInterface, interfaceIndex);
                else
                    socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastInterface, IPAddress.HostToNetworkOrder(interfaceIndex));
            }
            catch (SocketException) { }
        }
        var target = new IPEndPoint(isIpv6 ? GroupV6 : GroupV4, listenPort);
        await socket.SendToAsync(payload, SocketFlags.None, target, stop.Token).ConfigureAwait(false);
    }

    internal bool ShouldMulticast((int InterfaceIndex, AddressFamily Family, string Key) rateKey, long nowMs, long minIntervalMs)
    {
        lock (rateGate)
        {
            if (lastMulticast.TryGetValue(rateKey, out var previous) && nowMs - previous < minIntervalMs)
                return false;
            if (lastMulticast.Count >= MaxRateLimitEntries)
            {
                var expired = lastMulticast
                    .Where(entry => nowMs - entry.Value >= RecentMulticastWindowMs)
                    .Select(entry => entry.Key)
                    .ToArray();
                foreach (var oldKey in expired) lastMulticast.Remove(oldKey);
                if (lastMulticast.Count >= MaxRateLimitEntries) lastMulticast.Clear();
            }
            lastMulticast[rateKey] = nowMs;
            return true;
        }
    }

    internal static bool TryParseQuery(ReadOnlySpan<byte> message, out ParsedQuery query)
    {
        query = new ParsedQuery(0, []);
        if (message.Length < 12) return false;
        // Must be a standard query: QR == 0 (bit 7) and OPCODE == 0 (bits 3..6).
        if ((message[2] & 0xF8) != 0) return false;
        var id = (ushort)((message[0] << 8) | message[1]);
        var questionCount = (message[4] << 8) | message[5];
        if (questionCount == 0) return false;

        var questions = new List<DnsQuestion>(Math.Min(questionCount, 16));
        var offset = 12;
        for (var i = 0; i < questionCount; i++)
        {
            if (!TryReadLabels(message, ref offset, out var labels) || offset + 4 > message.Length)
                return false;
            var type = (ushort)((message[offset] << 8) | message[offset + 1]);
            var rawClass = (ushort)((message[offset + 2] << 8) | message[offset + 3]);
            offset += 4;
            var qclass = (ushort)(rawClass & 0x7FFF);
            if (qclass is ClassIn or ClassAny)
                questions.Add(new DnsQuestion(labels, type, rawClass));
        }

        query = new ParsedQuery(id, questions);
        return questions.Count > 0;
    }

    private static byte[] EncodeResponse(
        ushort id,
        IReadOnlyList<DnsQuestion> questions,
        IReadOnlyList<ResourceRecord> answers,
        IReadOnlyList<ResourceRecord> additionals,
        bool isLegacyUnicast)
    {
        var message = new List<byte>(256)
        {
            (byte)(id >> 8), (byte)id,
            0x84, 0x00,
            (byte)(questions.Count >> 8), (byte)questions.Count,
            (byte)(answers.Count >> 8), (byte)answers.Count,
            0, 0,
            (byte)(additionals.Count >> 8), (byte)additionals.Count,
        };

        foreach (var question in questions)
        {
            if (!TryEncodeLabels(question.Labels, out var qname)) continue;
            message.AddRange(qname);
            message.AddRange([(byte)(question.Type >> 8), (byte)question.Type]);
            var qclass = question.Class;
            message.AddRange([(byte)(qclass >> 8), (byte)qclass]);
        }

        var rrClass = isLegacyUnicast ? ClassIn : (ushort)(ClassIn | CacheFlushFlag);
        void AppendRecords(IReadOnlyList<ResourceRecord> records)
        {
            foreach (var record in records)
            {
                var ttl = isLegacyUnicast ? Math.Min(record.Ttl, LegacyTtl) : record.Ttl;
                message.AddRange(record.WireName);
                message.AddRange([(byte)(record.Type >> 8), (byte)record.Type]);
                message.AddRange([(byte)(rrClass >> 8), (byte)rrClass]);
                message.AddRange([(byte)(ttl >> 24), (byte)(ttl >> 16), (byte)(ttl >> 8), (byte)ttl]);
                message.AddRange([(byte)(record.Rdata.Length >> 8), (byte)record.Rdata.Length]);
                message.AddRange(record.Rdata);
            }
        }

        AppendRecords(answers);
        AppendRecords(additionals);
        return [.. message];
    }

    /// <summary>RFC 6762 §6.1 NSEC RDATA: next domain name + bitmap naming only type A (1).</summary>
    private static byte[] BuildNsecOnlyARdata(byte[] hostWireName)
    {
        var rdata = new byte[hostWireName.Length + 3];
        Buffer.BlockCopy(hostWireName, 0, rdata, 0, hostWireName.Length);
        rdata[hostWireName.Length] = 0x00;
        rdata[hostWireName.Length + 1] = 0x01;
        rdata[hostWireName.Length + 2] = 0x40;
        return rdata;
    }

    private static byte[] BuildSrvRdata(ushort port, byte[] targetWireName)
    {
        var rdata = new byte[6 + targetWireName.Length];
        // priority = 0, weight = 0
        rdata[4] = (byte)(port >> 8);
        rdata[5] = (byte)port;
        Buffer.BlockCopy(targetWireName, 0, rdata, 6, targetWireName.Length);
        return rdata;
    }

    private static byte[] EncodeTxt(IReadOnlyDictionary<string, string> properties)
    {
        if (properties.Count == 0) return [0];
        var bytes = new List<byte>();
        foreach (var (key, value) in properties)
        {
            var entry = Encoding.UTF8.GetBytes($"{key}={value}");
            if (entry.Length is 0 or > 255) continue;
            bytes.Add((byte)entry.Length);
            bytes.AddRange(entry);
        }
        return bytes.Count == 0 ? [0] : [.. bytes];
    }

    private static string[] SplitHostLabels(string hostName) =>
        hostName.Trim().TrimEnd('.').Split('.', StringSplitOptions.RemoveEmptyEntries);

    private static string[] BuildInstanceLabels(string instanceName, string serviceType)
    {
        var trimmedInstance = instanceName.Trim();
        if (trimmedInstance.Length == 0) return [];
        var typeLabels = serviceType.Trim().Trim('.').Split('.', StringSplitOptions.RemoveEmptyEntries);
        if (typeLabels.Length == 0) return [];
        return [trimmedInstance, .. typeLabels, "local"];
    }

    private static string CanonicalKey(string[] labels) =>
        string.Join('\0', labels).ToLowerInvariant();

    private static bool TryEncodeLabels(string[] labels, out byte[] wire)
    {
        var bytes = new List<byte>();
        foreach (var label in labels)
        {
            var encoded = Encoding.UTF8.GetBytes(label);
            if (encoded.Length is 0 or > 63)
            {
                wire = [];
                return false;
            }
            bytes.Add((byte)encoded.Length);
            bytes.AddRange(encoded);
        }
        bytes.Add(0);
        wire = [.. bytes];
        return true;
    }

    private static bool TryReadLabels(ReadOnlySpan<byte> message, ref int offset, out string[] labels)
    {
        var list = new List<string>();
        var position = offset;
        var jumped = false;
        for (var steps = 0; steps < 128; steps++)
        {
            if (position >= message.Length) break;
            var length = message[position];
            if (length == 0)
            {
                if (!jumped) offset = position + 1;
                labels = [.. list];
                return list.Count > 0;
            }
            if ((length & 0xC0) == 0xC0)
            {
                if (position + 1 >= message.Length) break;
                var target = ((length & 0x3F) << 8) | message[position + 1];
                if (target >= message.Length) break;
                if (!jumped) offset = position + 2;
                jumped = true;
                position = target;
                continue;
            }
            if ((length & 0xC0) != 0 || position + 1 + length > message.Length) break;
            list.Add(Encoding.UTF8.GetString(message.Slice(position + 1, length)));
            position += 1 + length;
        }
        labels = [];
        return false;
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        stop.Cancel();
        ipv4Socket?.Dispose();
        ipv6Socket?.Dispose();
        stop.Dispose();
    }
}
