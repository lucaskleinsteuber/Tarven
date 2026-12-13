# Third-party notices

Tarven's own source is licensed under the [MIT License](LICENSE). The apps and the server include
or use the open-source components below, each under its own license. Every app shows these license
texts in *Settings › About*, and the packages carry them in full.

## Video playback

- **VLCKit 3.7.3** (Mac), **MobileVLCKit** (iPhone and iPad) and **TVVLCKit 3.7.3** (Apple TV)
  from the VideoLAN project decode and show video. They are licensed under the GNU Lesser General
  Public License version 2.1 or later. The complete license text from the pinned official binary
  package is included in each app (`VLCKit-COPYING.txt`, `MobileVLCKit-COPYING.txt`,
  `TVVLCKit-COPYING.txt`). Source and license information: <https://code.videolan.org/videolan/VLCKit>
- **Tarven for Linux** uses **LibVLCSharp** (LGPL 2.1 or later) with the distribution's own
  **libVLC**; the Flatpak brings libVLC and its decoder libraries, each under its own license,
  listed in the Flatpak's notices.

## FFmpeg

The Mac app's server includes ffmpeg and ffprobe 9.0.2 from the FFmpeg project for live
conversion in web browsers, in `Contents/Resources/Server/ffmpeg`. They are built from the
unmodified official source (<https://ffmpeg.org/releases/ffmpeg-9.0.2.tar.xz>, SHA-256
`8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e`) by
`scripts/build/build-ffmpeg-macos.sh`, without GPL or non-free parts, and are licensed under the GNU
Lesser General Public License version 2.1 or later; the license text is beside them as
`COPYING.LGPLv2.1`. The Linux server and the Docker image use the distribution's own ffmpeg, which
Tarven does not distribute. Source and license information: <https://ffmpeg.org/legal.html>

## Speech recognition

The Mac app's server includes `whisper-cli` from **whisper.cpp 1.8.3** (with `ggml` and
`stb_vorbis` from its examples) for speech-to-subtitle generation and subtitle syncing, in
`Contents/Resources/Server/whisper`. It is built from the pinned official source
(<https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v1.8.3.tar.gz>, SHA-256
`870ba21409cdf66697dc4db15ebdb13bc67037d76c7cc63756c81471d8f1731a`) by
`scripts/build/build-whisper-macos.sh`, is licensed under the MIT License, and carries its complete
license text beside the binary at `Contents/Resources/Server/whisper/LICENSE`. The Linux server
packages, the Linux app and the Docker image carry the same whisper.cpp 1.8.3, built for Linux x64
and arm64 by `scripts/build/build-ai-tools-linux.sh`, in `whisper/` with its `LICENSE` (and in the
notices as `whisper.cpp-LICENSE.txt`). Source and license information:
<https://github.com/ggml-org/whisper.cpp>

## Translated subtitles

The servers include `llama-server` from **llama.cpp 1.1.0** (with `ggml`) for translating
subtitles, built from the pinned official source
(<https://github.com/ggml-org/llama.cpp/archive/refs/tags/v1.1.0.tar.gz>, SHA-256
`370603b8d973f4c02cd68ff2b815859c0f71878a57075cf2758015ceb7fc7990`) by
`scripts/build/build-llama-macos.sh` (Mac, in `Contents/Resources/Server/llama`) and
`scripts/build/build-ai-tools-linux.sh` (Linux x64 and arm64, in `llama/`), without its web page. It is
licensed under the MIT License and carries its license text beside the binary (and in the Linux
notices as `llama.cpp-LICENSE.txt`). Source and license information:
<https://github.com/ggml-org/llama.cpp>

## Models the server downloads on request

Tarven does not include or distribute any speech or translation model. When the owner chooses one
in Settings › Server, the server downloads that one file from Hugging Face, pinned to a fixed
revision and checked against its published size and SHA-256. Each choice names its maker and
license in the settings.

- **Whisper** Base, Small, Medium and Large v3 Turbo by OpenAI, MIT License, in the GGML form
  published by the whisper.cpp project: <https://huggingface.co/ggerganov/whisper.cpp>
- **Qwen 3.5** 0.8B, 2B and 4B by the Qwen team at Alibaba Cloud, Apache License 2.0
  (<https://huggingface.co/Qwen>). The Qwen team publishes no GGUF files, so the 4-bit GGUF
  conversions come from ggml-org (0.8B and 4B, <https://huggingface.co/ggml-org>) and unsloth (2B,
  <https://huggingface.co/unsloth/Qwen3.5-2B-GGUF>), under the same license.

A model file the owner adds from their own address, or a service of their own, is under whatever
license its maker chose; Tarven neither provides nor checks it.

## Server and Linux app

The server includes .NET and ASP.NET Core, Entity Framework Core, Microsoft.Data.Sqlite,
SkiaSharp, SQLitePCLRaw with SQLite, and Haukcode.Mdns. The Linux app additionally includes
Avalonia (MIT), Tmds.DBus (MIT), BouncyCastle (MIT) and the Inter font (SIL Open Font License 1.1). The Mac, iPhone and iPad, and Apple TV apps include the
Schibsted Grotesk and JetBrains Mono fonts (SIL Open Font License 1.1, `docs/licenses/`). Release builds
include the resolved package metadata and the available upstream license and notice files: in the
Mac app under `Contents/Resources/ThirdPartyNotices`, in the Linux packages under
`/usr/share/doc/tarven-desktop/notices`, including the .NET runtime packs' complete notices and
Skia's third-party notices.

The checked-in Haukcode.Mdns license comes from upstream commit
`db212fc8e272e29212fe2147810757ca5b437ca4` (the 1.0.18 package revision, verified unchanged for
the bundled 1.0.22 package). SQLitePCLRaw's license and notice come from the 2.1.12 tag, commit
`ca835d21508bff43121c65081035840ac5006c4c` (verified unchanged for the bundled 2.1.13 packages).
Its upstream notice covers optional providers too; inclusion does not imply Tarven uses SQLCipher
or those providers.

## Services

Movie and series details and pictures can come from [TMDB](https://www.themoviedb.org) when the
server's owner turns it on with their own key; subtitles can come from
[OpenSubtitles](https://www.opensubtitles.com). This product uses the TMDB API but is not
endorsed or certified by TMDB, and Tarven is not endorsed by OpenSubtitles.
