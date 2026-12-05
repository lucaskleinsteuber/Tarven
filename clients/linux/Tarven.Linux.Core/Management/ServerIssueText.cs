namespace Tarven.Linux.Core.Management;

/// <summary>
/// Server events and warnings in plain words instead of the server's codes (Settings › Server),
/// the same as the Mac's ServerIssueText.
/// </summary>
public static class ServerIssueText
{
    public static string Title(string code) => code switch
    {
        "authentication_rejected" => "A device's sign-in was refused (expired or signed out)",
        "access_rejected" => "A profile tried something it isn't allowed to",
        "network_access_rejected" => "A device outside the allowed networks was turned away",
        "request_rate_limited" or "rate_limited" => "A device sent too many requests and was slowed down",
        "device_pairing_rate_limited" => "Too many wrong device codes; pairing was slowed down",
        "request_rejected" or "request_body_rejected" => "The server refused a request it couldn't read",
        "request_too_large" => "A request was too large and was refused",
        "request_failed" => "A request failed on the server",
        "playback_failing" => "Playback kept failing on a device; the server log names the device and why",
        "host_rejected" or "host_operation_rejected" => "The server refused an address it doesn't answer to",
        "backup_attempt_failed" => "An automatic backup failed",
        "conversion_failed" => "Converting a title while it played failed",
        "subtitle_conversion_failed" => "A subtitle couldn't be converted",
        "media_probe_failed" => "A media file couldn't be read",
        "metadata_authentication_failed" => "TMDB refused the token",
        "metadata_job_failed" or "metadata_provider_failed" => "Looking up movie and show information failed",
        "subtitle_account_rejected" => "OpenSubtitles refused the account",
        "passkey_failed" => "A Face ID or Touch ID approval failed",
        "server_storage_operation_failed" => "Changing a storage location failed",
        "invalid_server_data" => "The server found data it couldn't read",
        "diagnostics_history_unavailable" or "session_activity_storage_unavailable" => "The server couldn't save part of its own records",
        _ => Words(code),
    };

    /// <summary>"server_started" as "Server started".</summary>
    public static string Words(string code)
    {
        var words = code.Replace('_', ' ').Trim();
        return words.Length == 0 ? code : char.ToUpperInvariant(words[0]) + words[1..];
    }
}
