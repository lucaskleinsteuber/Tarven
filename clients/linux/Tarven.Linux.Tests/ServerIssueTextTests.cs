using Tarven.Linux.Core.Management;
using Xunit;

namespace Tarven.Linux.Tests;

// Diagnostics and recent problems show words, not the server's codes (as on the Mac).
public sealed class ServerIssueTextTests
{
    [Theory]
    [InlineData("server_started", "Server started")]
    [InlineData("playback_failing", "Playback kept failing on a device; the server log names the device and why")]
    [InlineData("rate_limited", "A device sent too many requests and was slowed down")]
    [InlineData("warning", "Warning")]
    public void CodesBecomeWords(string code, string shown) => Assert.Equal(shown, ServerIssueText.Title(code));
}
