using System.Net;
using System.Security.Cryptography.X509Certificates;
using Haukcode.Mdns;
using Microsoft.AspNetCore.Http;
using Tarven.Server.Services;
using Xunit;

namespace Tarven.Server.Tests;

/// <summary>Install, then open http://tarven.local: the easy name, its page and its certificate.</summary>
public sealed class SetupWithoutCommandsTests : IDisposable
{
    private readonly string directory = Path.Combine(Path.GetTempPath(), "tarven-setup-tests-" + Guid.NewGuid().ToString("N"));

    public SetupWithoutCommandsTests() => Directory.CreateDirectory(directory);

    public void Dispose()
    {
        try { Directory.Delete(directory, recursive: true); }
        catch (IOException) { }
    }

    private ServerRuntimeOptions Runtime(bool lan = true, int? pagePort = 43112, int? parent = null) => new(
        directory, Path.Combine(directory, "tarven.db"), "http://127.0.0.1:43110", "Tarven", lan, 43111,
        Path.Combine(directory, "server-certificate.pem"), Path.Combine(directory, "server-private-key.pem"),
        parent, false, pagePort);

    [Fact]
    public void TheInstallerMaySetUpOnlyANewServer()
    {
        var line = ServerCommandLine.Parse(["setup-browser", "--if-new", "--data-dir", "/var/lib/tarven"]);
        Assert.Null(line.Error);
        Assert.True(line.HasFlag("--if-new"));
        Assert.Equal("/var/lib/tarven", line.Option("--data-dir"));
    }

    [Fact]
    public void TheFirstServerIsTarvenTheNextOnesAreNumbered()
    {
        Assert.Equal("tarven", LocalWebName.Choose([], null));
        Assert.Equal("tarven-2", LocalWebName.Choose(["tarven"], null));
        Assert.Equal("tarven-3", LocalWebName.Choose(["Tarven.local.", "tarven-2.local"], null));
        Assert.Null(LocalWebName.Choose(Enumerable.Range(1, 9).Select(n => n == 1 ? "tarven" : $"tarven-{n}"), null));
    }

    [Fact]
    public void AServerKeepsItsNameUnlessAnotherServerTookIt()
    {
        Assert.Equal("tarven-2", LocalWebName.Choose([], "tarven-2.local"));
        Assert.Equal("tarven", LocalWebName.Choose(["tarven-2"], "tarven-2.local"));
        // A file someone changed by hand is not taken as a name.
        Assert.Equal("tarven", LocalWebName.Choose([], "router.local"));
    }

    [Theory]
    [InlineData("tarven", true)]
    [InlineData("TARVEN.local.", true)]
    [InlineData("tarven-9.local", true)]
    [InlineData("tarven-1", false)]
    [InlineData("tarven-10", false)]
    [InlineData("tarvenx", false)]
    [InlineData("fritz.box", false)]
    public void OnlyTarvenNamesAreValid(string name, bool valid) => Assert.Equal(valid, LocalWebName.IsValid(name));

    [Fact]
    public void TheChosenNameIsWrittenDownForTheInstaller()
    {
        var name = new LocalWebName(Runtime());
        name.Use("tarven-2");
        Assert.Equal("tarven-2.local", name.Current);
        Assert.Equal("tarven-2.local\n", File.ReadAllText(Path.Combine(directory, LocalWebName.FileName)));
        Assert.Equal("tarven-2", new LocalWebName(Runtime()).Previous());
        Assert.Throws<ArgumentException>(() => name.Use("evil.example"));
    }

    [Fact]
    public void OnlyServersMeantToServeAnnounceTheEasyName()
    {
        Assert.True(LocalWebName.Applies(Runtime()));
        Assert.False(LocalWebName.Applies(Runtime(lan: false)));
        // A Mac or Linux PC hosting Tarven in its app keeps its own name.
        Assert.False(LocalWebName.Applies(Runtime(parent: Environment.ProcessId)));
    }

    [Fact]
    public void ItsOwnEarlierAnnouncementDoesNotCountAsAnotherServer()
    {
        var own = Guid.NewGuid().ToString("D");
        var services = new[]
        {
            new ServiceProfile("tarven", LocalWebName.ServiceType, 43111, new Dictionary<string, string> { ["id"] = own }),
            new ServiceProfile("tarven-2", LocalWebName.ServiceType, 43111, new Dictionary<string, string> { ["id"] = Guid.NewGuid().ToString("D") }),
            new ServiceProfile("Living Room NAS", LocalWebName.ServiceType, 443, new Dictionary<string, string>()),
        };
        Assert.Equal(["tarven-2"], BonjourAdvertisementService.OtherServersNames(services, own));
    }

    [Fact]
    public void TheAnnouncementAnswersTarvenLocal()
    {
        var profile = BonjourAdvertisementService.CreateWebProfile(Runtime(), Guid.NewGuid(), "tarven");
        Assert.Equal("tarven.local.", profile.Hostname);
        Assert.Equal(43111, profile.Port);
    }

    [Theory]
    [InlineData("tarven.local", "tarven.local")]
    [InlineData("TARVEN-2.local:80", "tarven-2.local")]
    [InlineData("192.168.178.88", "192.168.178.88")]
    [InlineData("", "tarven.local")]
    [InlineData("evil\"><script>", "tarven.local")]
    [InlineData("[fe80::1]", "tarven.local")]
    public void ThePageLinksToTheAddressTheBrowserUsed(string requestHost, string expected) =>
        Assert.Equal(expected, WebAddressPage.HostFor(requestHost, null));

    [Fact]
    public void ThePageExplainsTheWarningAndLinksToHttps()
    {
        var page = WebAddressPage.Render("https://tarven.local:43111/");
        Assert.Contains("href=\"https://tarven.local:43111/\"", page, StringComparison.Ordinal);
        Assert.Contains("not private", page, StringComparison.Ordinal);
        Assert.DoesNotContain("<script", page, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<form", page, StringComparison.OrdinalIgnoreCase);
    }

    [Theory]
    [InlineData("/")]
    [InlineData("/api/v1/server/info")]
    [InlineData("/api/v1/web/setup")]
    [InlineData("/app.js")]
    public async Task PortEightyShowsOnlyThePage(string path)
    {
        var context = Context(43112, IPAddress.Loopback, path, "GET");
        var passedOn = false;
        await WebAddressPage.Middleware(Runtime(), new LocalWebName(Runtime()))(context, _ => { passedOn = true; return Task.CompletedTask; });
        Assert.False(passedOn);
        Assert.Equal(StatusCodes.Status200OK, context.Response.StatusCode);
        Assert.StartsWith("text/html", context.Response.ContentType, StringComparison.Ordinal);
        Assert.Contains("Continue to Tarven", Body(context), StringComparison.Ordinal);
    }

    [Fact]
    public async Task OtherMethodsOnPortEightyAreRefused()
    {
        var context = Context(43112, IPAddress.Loopback, "/api/v1/web/setup", "POST");
        var passedOn = false;
        await WebAddressPage.Middleware(Runtime(), new LocalWebName(Runtime()))(context, _ => { passedOn = true; return Task.CompletedTask; });
        Assert.False(passedOn);
        Assert.Equal(StatusCodes.Status405MethodNotAllowed, context.Response.StatusCode);
    }

    [Theory]
    [InlineData(43111, "127.0.0.1")]
    [InlineData(43110, "127.0.0.1")]
    [InlineData(43112, "192.168.178.20")]
    public async Task EveryOtherConnectionReachesTarven(int port, string local)
    {
        var context = Context(port, IPAddress.Parse(local), "/api/v1/server/info", "GET");
        var passedOn = false;
        await WebAddressPage.Middleware(Runtime(), new LocalWebName(Runtime()))(context, _ => { passedOn = true; return Task.CompletedTask; });
        Assert.True(passedOn);
    }

    [Fact]
    public async Task WithoutThePackagePortThereIsNoPage()
    {
        var context = Context(43112, IPAddress.Loopback, "/", "GET");
        var passedOn = false;
        await WebAddressPage.Middleware(Runtime(pagePort: null), new LocalWebName(Runtime()))(context, _ => { passedOn = true; return Task.CompletedTask; });
        Assert.True(passedOn);
    }

    [Fact]
    public void NewCertificatesNameTarvenLocal()
    {
        using var identity = ServerTlsIdentity.LoadOrCreate(Runtime());
        var names = identity.Certificate!.Extensions.OfType<X509SubjectAlternativeNameExtension>().Single().EnumerateDnsNames().ToList();
        Assert.Contains("tarven.local", names);
        Assert.Contains("tarven-2.local", names);
        Assert.Contains("localhost", names);
    }

    [Fact]
    public void ARenewedCertificateGainsTheNameAndKeepsItsFingerprint()
    {
        string before;
        using (var identity = ServerTlsIdentity.LoadOrCreate(Runtime())) before = identity.PublicKeyFingerprint!;
        Assert.True(ServerTlsIdentity.ReissueForThisComputer(Runtime()));
        using var renewed = ServerTlsIdentity.LoadOrCreate(Runtime());
        Assert.Equal(before, renewed.PublicKeyFingerprint);
        Assert.Contains("tarven.local", renewed.Certificate!.Extensions.OfType<X509SubjectAlternativeNameExtension>().Single().EnumerateDnsNames());
    }

    private static DefaultHttpContext Context(int localPort, IPAddress local, string path, string method)
    {
        var context = new DefaultHttpContext();
        context.Connection.LocalPort = localPort;
        context.Connection.LocalIpAddress = local;
        context.Connection.RemoteIpAddress = IPAddress.Loopback;
        context.Request.Method = method;
        context.Request.Path = path;
        context.Request.Headers.Host = "tarven.local";
        context.Response.Body = new MemoryStream();
        return context;
    }

    private static string Body(DefaultHttpContext context)
    {
        context.Response.Body.Position = 0;
        return new StreamReader(context.Response.Body).ReadToEnd();
    }
}
