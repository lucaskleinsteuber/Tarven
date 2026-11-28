namespace Tarven.Linux.Core.Api;

/// <summary>Profile PINs are four to eight digits on every Tarven client.</summary>
public static class ProfilePin
{
    /// <summary>
    /// What "Forgot PIN?" says when the server runs on another computer, as on the Mac, iPhone,
    /// Apple TV and in a browser.
    /// </summary>
    public static string ForgotPinMessage(bool owner) => owner
        ? "On the Mac or Linux PC that runs your server, open Tarven there and choose Forgot PIN? on the owner profile; it asks for the Server Password. On a server without a screen, run sudo tarven reset-pin on it."
        : "Ask the server owner to set a new PIN for this profile in Settings › Profiles and Devices.";

    public static bool IsValid(string? pin) => pin is { Length: >= 4 and <= 8 } && pin.All(char.IsAsciiDigit);
}
