using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

public sealed class BonjourRenewalTests
{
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

    private static byte[] Query(params (string Name, ushort Type)[] questions)
    {
        var bytes = new List<byte> { 0, 0, 0, 0, 0, (byte)questions.Length, 0, 0, 0, 0, 0, 0 };
        foreach (var (name, type) in questions)
        {
            foreach (var label in name.Split('.'))
            {
                bytes.Add((byte)label.Length);
                bytes.AddRange(System.Text.Encoding.ASCII.GetBytes(label));
            }
            bytes.AddRange([0, (byte)(type >> 8), (byte)type, 0, 1]);
        }
        return [.. bytes];
    }

    [Fact]
    public void OnlyAnIpv6QuestionForTheEasyNameGetsTheNegativeAnswer()
    {
        Assert.True(LocalNameNoIpv6Answer.AsksForIpv6(Query(("other.local", 1), ("Tarven.local", 28)), "tarven.local"));
        Assert.False(LocalNameNoIpv6Answer.AsksForIpv6(Query(("tarven.local", 1)), "tarven.local"));
        Assert.False(LocalNameNoIpv6Answer.AsksForIpv6(Query(("tarven-2.local", 28)), "tarven.local"));
        var response = Query(("tarven.local", 28));
        response[2] = 0x84;
        Assert.False(LocalNameNoIpv6Answer.AsksForIpv6(response, "tarven.local"));
        Assert.False(LocalNameNoIpv6Answer.AsksForIpv6(new byte[] { 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xC0, 12 }, "tarven.local"));
        Assert.False(LocalNameNoIpv6Answer.AsksForIpv6(new byte[5], "tarven.local"));

        // A second question that points back at the first name (DNS name compression).
        var compressed = Query(("tarven.local", 1)).ToList();
        compressed[5] = 2;
        compressed.AddRange([0xC0, 12, 0, 28, 0, 1]);
        Assert.True(LocalNameNoIpv6Answer.AsksForIpv6([.. compressed], "tarven.local"));
    }

    [Fact]
    public void NegativeAnswerIsAnNsecRecordNamingOnlyTheIpv4Address()
    {
        var message = LocalNameNoIpv6Answer.NoIpv6Message("tarven.local");
        byte[] name = [6, .. "tarven"u8, 5, .. "local"u8, 0];
        byte[] expected =
        [
            0, 0, 0x84, 0, 0, 0, 0, 1, 0, 0, 0, 0,
            .. name, 0, 47, 0x80, 1, 0, 0, 0, 120, 0, (byte)(name.Length + 3),
            .. name, 0, 1, 0x40,
        ];
        Assert.Equal(expected, message);
    }
}
