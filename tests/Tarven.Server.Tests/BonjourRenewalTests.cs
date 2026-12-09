using System.Net;
using System.Net.Sockets;
using System.Text;
using Haukcode.Mdns;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

public sealed class BonjourRenewalTests
{
    private static readonly IPAddress LanAddress = IPAddress.Parse("192.0.2.88");
    private static readonly IPAddress DockerAddress = IPAddress.Parse("198.51.100.1");

    [Theory]
    [InlineData(0, 3)]
    [InlineData(1, 6)]
    [InlineData(2, 12)]
    [InlineData(3, 30)]
    [InlineData(15, 30)]
    public void PublicationRetriesRemainBounded(int attempt, int seconds)
        => Assert.Equal(TimeSpan.FromSeconds(seconds), BonjourAdvertisementService.RetryDelay(attempt));

    [Theory]
    [InlineData(15, false)]
    [InlineData(40, false)]
    [InlineData(41, true)]
    [InlineData(3600, true)]
    public void ResumeAfterSuspensionRenewsAnnouncement(int seconds, bool expected)
    {
        var previous = DateTimeOffset.Parse("2026-01-01T00:00:00Z", System.Globalization.CultureInfo.InvariantCulture);
        Assert.Equal(expected, BonjourAdvertisementService.ShouldRenewAfterPause(previous, previous.AddSeconds(seconds)));
    }

    private static MdnsQueryResponder.RecordCatalog SampleCatalog(string instanceName = "Tarven 11111111") =>
        new([
            new ServiceProfile(
                instanceName,
                "_tarven._tcp",
                43111,
                new Dictionary<string, string>(StringComparer.Ordinal)
                {
                    ["id"] = "11111111-2222-3333-4444-555555555555",
                    ["tls"] = "1",
                    ["port"] = "43111",
                    ["name"] = "Tarven",
                }),
            new ServiceProfile(
                "tarven",
                "_https._tcp",
                43111,
                new Dictionary<string, string>(StringComparer.Ordinal)
                {
                    ["id"] = "11111111-2222-3333-4444-555555555555",
                    ["path"] = "/",
                }),
        ]);

    private static byte[] Query(ushort id, params (string[] Labels, ushort Type, ushort Class)[] questions)
    {
        var bytes = new List<byte>
        {
            (byte)(id >> 8), (byte)id,
            0, 0,
            (byte)(questions.Length >> 8), (byte)questions.Length,
            0, 0,
            0, 0,
            0, 0,
        };
        foreach (var (labels, type, qclass) in questions)
        {
            foreach (var label in labels)
            {
                var encoded = Encoding.UTF8.GetBytes(label);
                bytes.Add((byte)encoded.Length);
                bytes.AddRange(encoded);
            }
            bytes.AddRange([0, (byte)(type >> 8), (byte)type, (byte)(qclass >> 8), (byte)qclass]);
        }
        return [.. bytes];
    }

    private static byte[] HostQuery(params (string Name, ushort Type)[] questions) =>
        Query(0, [.. questions.Select(question => (question.Name.Split('.'), question.Type, (ushort)1))]);

    private sealed record ParsedRecord(string[] Name, ushort Type, ushort Class, uint Ttl, byte[] Rdata);

    private sealed record ParsedPacket(
        ushort Id,
        ushort Flags,
        int QuestionCount,
        IReadOnlyList<ParsedRecord> Answers,
        IReadOnlyList<ParsedRecord> Additionals);

    private static ParsedPacket ParseResponse(byte[] packet)
    {
        var id = (ushort)((packet[0] << 8) | packet[1]);
        var flags = (ushort)((packet[2] << 8) | packet[3]);
        var qdCount = (packet[4] << 8) | packet[5];
        var anCount = (packet[6] << 8) | packet[7];
        var nsCount = (packet[8] << 8) | packet[9];
        var arCount = (packet[10] << 8) | packet[11];
        Assert.Equal(0, nsCount);

        var offset = 12;
        for (var i = 0; i < qdCount; i++)
        {
            _ = ReadLabels(packet, ref offset);
            offset += 4;
        }

        List<ParsedRecord> ReadSection(int count)
        {
            var list = new List<ParsedRecord>(count);
            for (var i = 0; i < count; i++)
            {
                var name = ReadLabels(packet, ref offset);
                var type = (ushort)((packet[offset] << 8) | packet[offset + 1]);
                var rrClass = (ushort)((packet[offset + 2] << 8) | packet[offset + 3]);
                var ttl = (uint)((packet[offset + 4] << 24) | (packet[offset + 5] << 16)
                    | (packet[offset + 6] << 8) | packet[offset + 7]);
                var rdLen = (packet[offset + 8] << 8) | packet[offset + 9];
                offset += 10;
                var rdata = packet.AsSpan(offset, rdLen).ToArray();
                offset += rdLen;
                list.Add(new ParsedRecord(name, type, rrClass, ttl, rdata));
            }
            return list;
        }

        var answers = ReadSection(anCount);
        var additionals = ReadSection(arCount);
        Assert.Equal(packet.Length, offset);
        return new ParsedPacket(id, flags, qdCount, answers, additionals);
    }

    private static string[] ReadLabels(byte[] packet, ref int offset)
    {
        var labels = new List<string>();
        while (packet[offset] != 0)
        {
            var len = packet[offset];
            labels.Add(Encoding.UTF8.GetString(packet, offset + 1, len));
            offset += 1 + len;
        }
        offset++;
        return [.. labels];
    }

    [Fact]
    public void DirectIpv4HostQueryReturnsARecordAndProactiveNsecForBothEasyAndServiceHostNames()
    {
        var catalog = SampleCatalog();

        foreach (var host in new[] { "tarven.local", "Tarven-11111111.local", "TARVEN.LOCAL" })
        {
            var response = catalog.BuildResponse(HostQuery((host, MdnsQueryResponder.TypeA)), [LanAddress], isLegacyUnicast: false);
            Assert.NotNull(response);
            Assert.False(response.UnicastRequested);

            var packet = ParseResponse(response.Payload);
            Assert.Equal((ushort)0x8400, packet.Flags);
            Assert.Equal(0, packet.QuestionCount);
            var answer = Assert.Single(packet.Answers);
            Assert.Equal(MdnsQueryResponder.TypeA, answer.Type);
            Assert.Equal((ushort)0x8001, answer.Class);
            Assert.Equal(MdnsQueryResponder.ShortTtl, answer.Ttl);
            Assert.Equal(LanAddress.GetAddressBytes(), answer.Rdata);

            var nsec = Assert.Single(packet.Additionals);
            Assert.Equal(MdnsQueryResponder.TypeNsec, nsec.Type);
            Assert.Equal((ushort)0x8001, nsec.Class);
            Assert.Equal(MdnsQueryResponder.ShortTtl, nsec.Ttl);
            Assert.Equal(new byte[] { 0x00, 0x01, 0x40 }, nsec.Rdata[^3..]);
        }
    }

    [Fact]
    public void Ipv6HostQueryReturnsNsecNamingOnlyAAndProactiveARecord()
    {
        var catalog = SampleCatalog();
        var response = catalog.BuildResponse(
            HostQuery(("other.local", MdnsQueryResponder.TypeA), ("Tarven.local", MdnsQueryResponder.TypeAaaa)),
            [LanAddress],
            isLegacyUnicast: false);
        Assert.NotNull(response);

        var packet = ParseResponse(response.Payload);
        var nsec = Assert.Single(packet.Answers);
        Assert.Equal(["tarven", "local"], nsec.Name);
        Assert.Equal(MdnsQueryResponder.TypeNsec, nsec.Type);
        Assert.Equal((ushort)0x8001, nsec.Class);
        Assert.Equal(MdnsQueryResponder.ShortTtl, nsec.Ttl);
        byte[] expectedRdata = [6, .. "tarven"u8, 5, .. "local"u8, 0, 0, 1, 0x40];
        Assert.Equal(expectedRdata, nsec.Rdata);

        var ipv4 = Assert.Single(packet.Additionals);
        Assert.Equal(MdnsQueryResponder.TypeA, ipv4.Type);
        Assert.Equal(LanAddress.GetAddressBytes(), ipv4.Rdata);
    }

    [Fact]
    public void CombinedAAndAaaaQueryWithNameCompressionReturnsBothWithoutDuplicateAdditionals()
    {
        var catalog = SampleCatalog();
        // Mirrors macOS mDNSResponder sending A and AAAA for the same host in one QU packet.
        var compressed = Query(0, (["Tarven-11111111", "local"], MdnsQueryResponder.TypeA, 0x8001)).ToList();
        compressed[5] = 2;
        compressed.AddRange([0xC0, 12, 0, (byte)MdnsQueryResponder.TypeAaaa, 0x80, 0x01]);

        var response = catalog.BuildResponse([.. compressed], [LanAddress], isLegacyUnicast: false);
        Assert.NotNull(response);
        Assert.True(response.UnicastRequested);

        var packet = ParseResponse(response.Payload);
        Assert.Equal(2, packet.Answers.Count);
        Assert.Contains(packet.Answers, record => record.Type == MdnsQueryResponder.TypeA);
        Assert.Contains(packet.Answers, record => record.Type == MdnsQueryResponder.TypeNsec);
        Assert.Empty(packet.Additionals);
    }

    [Fact]
    public void SrvAndTxtAndAnyServiceQueriesAnswerDirectlyIncludingInstanceWithDotAndSpaces()
    {
        var catalog = SampleCatalog("Living Room.2 11111111");
        string[] instanceLabels = ["Living Room.2 11111111", "_tarven", "_tcp", "local"];

        var srvResponse = catalog.BuildResponse(
            Query(0, (instanceLabels, MdnsQueryResponder.TypeSrv, 0x8001)),
            [LanAddress],
            isLegacyUnicast: false);
        Assert.NotNull(srvResponse);
        Assert.True(srvResponse.UnicastRequested);

        var srvPacket = ParseResponse(srvResponse.Payload);
        var srv = Assert.Single(srvPacket.Answers);
        Assert.Equal(instanceLabels, srv.Name);
        Assert.Equal(MdnsQueryResponder.TypeSrv, srv.Type);
        Assert.Equal(MdnsQueryResponder.ShortTtl, srv.Ttl);
        Assert.Equal((ushort)43111, (ushort)((srv.Rdata[4] << 8) | srv.Rdata[5]));
        var targetOffset = 6;
        Assert.Equal(["Living-Room-2-11111111", "local"], ReadLabels(srv.Rdata, ref targetOffset));
        Assert.Contains(srvPacket.Additionals, record => record.Type == MdnsQueryResponder.TypeA
            && record.Rdata.SequenceEqual(LanAddress.GetAddressBytes()));
        Assert.Contains(srvPacket.Additionals, record => record.Type == MdnsQueryResponder.TypeNsec);

        var txtResponse = catalog.BuildResponse(
            Query(0, (instanceLabels, MdnsQueryResponder.TypeTxt, 0x0001)),
            [LanAddress],
            isLegacyUnicast: false);
        Assert.NotNull(txtResponse);
        var txtPacket = ParseResponse(txtResponse.Payload);
        var txt = Assert.Single(txtPacket.Answers);
        Assert.Equal(MdnsQueryResponder.TypeTxt, txt.Type);
        Assert.Equal(MdnsQueryResponder.LongTtl, txt.Ttl);
        Assert.Contains("tls=1", Encoding.UTF8.GetString(txt.Rdata), StringComparison.Ordinal);

        var anyResponse = catalog.BuildResponse(
            Query(0, (["tarven", "_https", "_tcp", "local"], MdnsQueryResponder.TypeAny, 0x0001)),
            [LanAddress],
            isLegacyUnicast: false);
        Assert.NotNull(anyResponse);
        var anyPacket = ParseResponse(anyResponse.Payload);
        Assert.Contains(anyPacket.Answers, record => record.Type == MdnsQueryResponder.TypeSrv);
        Assert.Contains(anyPacket.Answers, record => record.Type == MdnsQueryResponder.TypeTxt);
        Assert.Contains(anyPacket.Additionals, record => record.Type == MdnsQueryResponder.TypeA);
    }

    [Fact]
    public void LegacyOneShotUnicastEchoesIdAndQuestionWithoutCacheFlushAndCapsTtl()
    {
        var catalog = SampleCatalog();
        var query = Query(0x1234, (["tarven", "_https", "_tcp", "local"], MdnsQueryResponder.TypeTxt, 0x8001));

        var response = catalog.BuildResponse(query, [LanAddress], isLegacyUnicast: true);
        Assert.NotNull(response);

        var packet = ParseResponse(response.Payload);
        Assert.Equal((ushort)0x1234, packet.Id);
        Assert.Equal(1, packet.QuestionCount);
        var txt = Assert.Single(packet.Answers);
        Assert.Equal((ushort)0x0001, txt.Class);
        Assert.Equal(MdnsQueryResponder.LegacyTtl, txt.Ttl);
    }

    [Fact]
    public void UnrelatedPtrResponseAndMalformedPacketsAreIgnored()
    {
        var catalog = SampleCatalog();
        // PTR queries stay with MdnsAdvertiser to avoid duplicate answers.
        Assert.Null(catalog.BuildResponse(HostQuery(("_https._tcp.local", 12)), [LanAddress], isLegacyUnicast: false));
        Assert.Null(catalog.BuildResponse(HostQuery(("tarven-2.local", MdnsQueryResponder.TypeA)), [LanAddress], isLegacyUnicast: false));
        var responseFlagged = HostQuery(("tarven.local", MdnsQueryResponder.TypeA));
        responseFlagged[2] = 0x84;
        Assert.Null(catalog.BuildResponse(responseFlagged, [LanAddress], isLegacyUnicast: false));
        // Cyclic compression pointer and truncated packet must be safely rejected.
        Assert.Null(catalog.BuildResponse([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xC0, 12], [LanAddress], isLegacyUnicast: false));
        Assert.Null(catalog.BuildResponse(new byte[5], [LanAddress], isLegacyUnicast: false));
        // No IPv4 addresses on the interface -> no fabricated host records.
        Assert.Null(catalog.BuildResponse(HostQuery(("tarven.local", MdnsQueryResponder.TypeA)), [], isLegacyUnicast: false));
    }

    [Fact]
    public void InterfaceSnapshotReturnsOnlyArrivalInterfaceAddressesAndFallsBackWhenUnknown()
    {
        var snapshot = new MdnsQueryResponder.InterfaceSnapshot(
            new Dictionary<int, IReadOnlyList<IPAddress>>
            {
                [2] = [LanAddress],
                [4] = [DockerAddress],
            },
            [LanAddress]);

        Assert.Equal([LanAddress], snapshot.AddressesFor(2));
        Assert.Equal([DockerAddress], snapshot.AddressesFor(4));
        Assert.Equal([LanAddress], snapshot.AddressesFor(0));
        Assert.Equal([LanAddress], snapshot.AddressesFor(99));
    }

    [Fact]
    public void RealUdpSocketResponderAnswersDirectHostAndServiceQueries()
    {
        using var serverSocket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        serverSocket.Bind(new IPEndPoint(IPAddress.Loopback, 0));
        var serverEndpoint = (IPEndPoint)serverSocket.LocalEndPoint!;

        var snapshot = new MdnsQueryResponder.InterfaceSnapshot(
            new Dictionary<int, IReadOnlyList<IPAddress>>(),
            [LanAddress]);
        using var responder = MdnsQueryResponder.StartForTesting(
            [
                new ServiceProfile("Tarven 11111111", "_tarven._tcp", 43111, new Dictionary<string, string> { ["tls"] = "1" }),
                new ServiceProfile("tarven", "_https._tcp", 43111, new Dictionary<string, string> { ["path"] = "/" }),
            ],
            snapshot,
            serverSocket);

        using var client = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp)
        {
            ReceiveTimeout = 3000,
        };
        client.Bind(new IPEndPoint(IPAddress.Loopback, 0));
        var receiveBuffer = new byte[4096];

        // 1. Direct A query for tarven.local (ephemeral source port -> legacy unicast reply)
        var aQuery = Query(0x4242, (["tarven", "local"], MdnsQueryResponder.TypeA, 0x0001));
        client.SendTo(aQuery, serverEndpoint);
        var bytesRead = client.Receive(receiveBuffer);
        var aReply = ParseResponse(receiveBuffer.AsSpan(0, bytesRead).ToArray());
        Assert.Equal((ushort)0x4242, aReply.Id);
        var aRecord = Assert.Single(aReply.Answers);
        Assert.Equal(MdnsQueryResponder.TypeA, aRecord.Type);
        Assert.Equal(LanAddress.GetAddressBytes(), aRecord.Rdata);

        // 2. Direct SRV query for Tarven 11111111._tarven._tcp.local
        var srvQuery = Query(0x5151, (["Tarven 11111111", "_tarven", "_tcp", "local"], MdnsQueryResponder.TypeSrv, 0x0001));
        client.SendTo(srvQuery, serverEndpoint);
        bytesRead = client.Receive(receiveBuffer);
        var srvReply = ParseResponse(receiveBuffer.AsSpan(0, bytesRead).ToArray());
        Assert.Equal((ushort)0x5151, srvReply.Id);
        Assert.Contains(srvReply.Answers, record => record.Type == MdnsQueryResponder.TypeSrv);
        Assert.Contains(srvReply.Additionals, record => record.Type == MdnsQueryResponder.TypeA
            && record.Rdata.SequenceEqual(LanAddress.GetAddressBytes()));

        // Rate limit keys are independent per name and record type on the same interface.
        Assert.True(responder.ShouldMulticast((2, AddressFamily.InterNetwork, "tarven\0local:1"), 1000, MdnsQueryResponder.MulticastMinIntervalMs));
        Assert.False(responder.ShouldMulticast((2, AddressFamily.InterNetwork, "tarven\0local:1"), 1500, MdnsQueryResponder.MulticastMinIntervalMs));
        Assert.True(responder.ShouldMulticast((2, AddressFamily.InterNetwork, "tarven\0local:28"), 1500, MdnsQueryResponder.MulticastMinIntervalMs));
        Assert.True(responder.ShouldMulticast((2, AddressFamily.InterNetwork, "tarven\0local:1"), 2000, MdnsQueryResponder.MulticastMinIntervalMs));
    }
}
