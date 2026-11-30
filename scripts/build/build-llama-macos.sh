#!/bin/zsh
# Builds llama.cpp's llama-server (MIT) for the Mac app's server, universal for Apple Silicon and
# Intel, with the ggml libraries linked in and Apple's Metal for Apple Silicon. The server uses it
# for translated subtitles with a small Qwen model the owner downloads. Prints the folder that holds
# llama-server. The source is pinned by version and SHA-256 and cached in Local/. No web UI and no
# download code are built in; it only ever listens on 127.0.0.1 while a translation runs.
set -euo pipefail

repository_root=${0:A:h:h:h}
source "$repository_root/scripts/tools/workspace-paths.sh"
sh "$repository_root/scripts/tools/prune-workspace.sh"

version=1.1.0
sha256=370603b8d973f4c02cd68ff2b815859c0f71878a57075cf2758015ceb7fc7990
minimum_macos=26.0
cache="$other_root/Package Cache/llama"
archive="$cache/llama.cpp-$version.tar.gz"
output="$cache/$version/universal"
configuration_hash=$(shasum -a 256 "$0" | cut -d ' ' -f 1)

if [[ -x "$output/llama-server" && "${1:-}" != --rebuild \
  && -f "$output/build-configuration.sha256" && "$(cat "$output/build-configuration.sha256")" == "$configuration_hash" ]]; then
  print -r -- "$output"
  exit 0
fi

mkdir -p "$cache"
if [[ ! -f "$archive" ]]; then
  print -u2 -r -- "Downloading llama.cpp $version from GitHub..."
  curl --fail --location --silent --show-error --output "$archive.partial" \
    "https://github.com/ggml-org/llama.cpp/archive/refs/tags/v$version.tar.gz"
  mv "$archive.partial" "$archive"
fi
if ! print -r -- "$sha256  $archive" | shasum -a 256 -c - >/dev/null 2>&1; then
  rm -f "$archive"
  print -u2 -r -- "The llama.cpp $version source does not match its pinned SHA-256; it was removed."
  exit 1
fi

work=$(mktemp -d "$cache/work.XXXXXX")
trap 'rm -rf "$work"' EXIT
tar -xzf "$archive" -C "$work" --strip-components 1
# llama.cpp warns when it has no web page to embed; Tarven starts it with --no-webui, so that is
# the intended build and the note is only a status line.
python3 - "$work/scripts/ui-assets.cmake" <<'PATCH'
import sys
path = sys.argv[1]
text = open(path).read()
old = 'message(WARNING "UI: no assets available'
if old not in text:
    sys.exit("ui-assets.cmake changed; review the patch.")
open(path, "w").write(text.replace(old, 'message(STATUS "UI: no assets available'))
PATCH
# Built from the release archive, not a git checkout: no build info, which is only a status line too.
sed -i '' 's/message(WARNING "Git repository not found/message(STATUS "Git repository not found/' \
  "$work/common/CMakeLists.txt"

slices=()
for arch in arm64 x86_64; do
  print -u2 -r -- "Building llama-server $version for $arch..."
  build="$work/build-$arch"
  metal=OFF
  [[ "$arch" == arm64 ]] && metal=ON
  cmake -S "$work" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$minimum_macos" \
    -DBUILD_SHARED_LIBS=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_CONNECT=OFF -DLLAMA_OPENSSL=OFF \
    -DLLAMA_BUILD_APP=OFF -DGGML_CCACHE=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_BLAS=OFF \
    -DGGML_METAL="$metal" -DGGML_METAL_EMBED_LIBRARY="$metal" >&2
  cmake --build "$build" --target llama-server -j "$(sysctl -n hw.ncpu)" >&2
  slices+=("$build/bin/llama-server")
done

rm -rf "$output"
mkdir -p "$output"
/usr/bin/lipo -create "${slices[@]}" -output "$output/llama-server"
cp "$work/LICENSE" "$output/LICENSE"
print -r -- "$configuration_hash" > "$output/build-configuration.sha256"
print -r -- "$output"
