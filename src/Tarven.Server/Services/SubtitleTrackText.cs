using Tarven.Server.Services.Speech;

namespace Tarven.Server.Services;

/// <summary>
/// The WebVTT of one of a title's subtitle tracks, numbered as the stream lists them: embedded
/// ones, 1000 and up beside the video, 2000 and up downloaded. Read into memory only.
/// </summary>
public sealed class SubtitleTrackText(LiveConversionService live, DownloadedSubtitleStore downloads)
{
    public async Task<byte[]> ReadAsync(FfmpegTools tools, OpenMediaFile file, string path, Guid mediaId, int index, CancellationToken token)
    {
        ArgumentNullException.ThrowIfNull(file);
        if (index >= SubtitleDownloadService.DownloadedTrackBase)
        {
            var list = downloads.List(mediaId);
            var position = index - SubtitleDownloadService.DownloadedTrackBase;
            if (position >= list.Count || downloads.SubtitlePath(mediaId, list[position].Id) is not { } stored)
                throw new SpeechJobException("These subtitles were not found.");
            return await SidecarSubtitles.ReadAsWebVttAsync(stored, token);
        }
        if (index >= 1000)
        {
            var sidecars = SidecarSubtitles.Discover(path);
            var position = index - 1000;
            if (position >= sidecars.Count || !sidecars[position].Supported) throw new SpeechJobException("These subtitles were not found.");
            return await SidecarSubtitles.ReadAsWebVttAsync(sidecars[position].FilePath, token);
        }
        file.Stream.Seek(0, SeekOrigin.Begin);
        return await live.ExtractSubtitlesAsync(tools, file, path, index, token);
    }
}
