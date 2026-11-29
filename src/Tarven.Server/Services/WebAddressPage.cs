using System.Net;
using System.Text.RegularExpressions;

namespace Tarven.Server.Services;

/// <summary>
/// The page at http://tarven.local. Tarven itself is only reached over HTTPS with its own
/// certificate, which every browser warns about the first time; typing a port and getting that
/// warning is where people give up. The Linux package therefore hands port 80 to this page
/// (tarven-http.socket and a systemd proxy to <see cref="ServerRuntimeOptions.AddressPagePort"/>
/// on 127.0.0.1). It explains the warning and links to the real address; it shows no fingerprint,
/// since a page over plain HTTP can't vouch for one. It answers every request on that port with this page and nothing else: no sign-in, no
/// API, no files, so the proxy's loopback address grants nothing.
/// </summary>
public static partial class WebAddressPage
{
    public static Func<HttpContext, RequestDelegate, Task> Middleware(ServerRuntimeOptions runtime, LocalWebName localName) =>
        (context, next) => runtime.AddressPagePort is { } port && context.Connection.LocalPort == port
            && context.Connection.LocalIpAddress is { } local && IPAddress.IsLoopback(local)
            ? WriteAsync(context, runtime, localName)
            : next(context);

    private static async Task WriteAsync(HttpContext context, ServerRuntimeOptions runtime, LocalWebName localName)
    {
        var host = HostFor(context.Request.Headers.Host.ToString(), localName.Current);
        var target = $"https://{host}:{runtime.LanHttpsPort}/";
        context.Response.StatusCode = HttpMethods.IsGet(context.Request.Method) || HttpMethods.IsHead(context.Request.Method)
            ? StatusCodes.Status200OK : StatusCodes.Status405MethodNotAllowed;
        context.Response.ContentType = "text/html; charset=utf-8";
        context.Response.Headers.ContentSecurityPolicy = "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; form-action 'none'";
        if (HttpMethods.IsHead(context.Request.Method)) return;
        await context.Response.WriteAsync(Render(target), context.RequestAborted);
    }

    /// <summary>
    /// The host the browser used, so a page opened by IP address links to that IP. Only a plain
    /// host name or IPv4 address is taken from the request; anything else becomes the easy name.
    /// </summary>
    internal static string HostFor(string? requestHost, string? localName)
    {
        var fallback = localName ?? $"{LocalWebName.BaseName}.local";
        if (string.IsNullOrWhiteSpace(requestHost)) return fallback;
        var host = requestHost.Trim();
        var colon = host.LastIndexOf(':');
        if (colon > 0) host = host[..colon];
        return host.Length <= 253 && PlainHost().IsMatch(host) ? host.ToLowerInvariant() : fallback;
    }

    internal static string Render(string target)
    {
        var link = WebUtility.HtmlEncode(target);
        return $$"""
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Tarven</title>
            <style>
            :root { color-scheme: dark; }
            body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: #101318; color: #e9ecf1;
              font: 17px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Cantarell, Ubuntu, sans-serif; }
            main { max-width: 34rem; padding: 2rem 1.5rem; }
            h1 { font-size: 1.9rem; margin: 0 0 .75rem; }
            p { margin: 0 0 1rem; color: #c3c9d3; }
            a.button { display: inline-block; margin: .5rem 0 1.5rem; padding: .75rem 1.4rem; border-radius: 999px;
              background: #e9ecf1; color: #101318; font-weight: 600; text-decoration: none; }
            a.button:focus-visible { outline: 3px solid #7aa7ff; outline-offset: 3px; }
            </style>
            </head>
            <body>
            <main>
            <h1>Your Tarven server is here</h1>
            <p>Tarven opens over a secure connection with a certificate the server made itself. The first time,
            your browser warns that the connection is not private. That is expected: choose
            <strong>Advanced</strong> or <strong>Show Details</strong>, then continue to the page.</p>
            <a class="button" href="{{link}}">Continue to Tarven</a>
            </main>
            </body>
            </html>
            """;
    }

    [GeneratedRegex("^[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?$")]
    private static partial Regex PlainHost();
}
