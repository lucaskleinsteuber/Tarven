#!/bin/bash
# Builds whisper.cpp's whisper-cli and llama.cpp's llama-server (both MIT) for Linux x64 and arm64
# in a throwaway Ubuntu 22.04 container, for the Linux server packages: the same engines on every
# distribution instead of each one's own (or none). Runs on the owner's Linux server, in the folder
# build-ai-tools-linux.sh copied there:
#   build-ai-tools-linux-in-docker.sh <whisper.tar.gz> <llama.tar.gz> <output>
# The ggml CPU code is built in variants for older and newer processors and the right one is loaded
# when the program starts, so one build runs fast on any PC. Ubuntu 22.04's glibc 2.35 keeps the
# programs working on every distribution Tarven supports. arm64 is cross-compiled with clang (it
# knows the newest ARM processors' variants, which this gcc doesn't), never emulated.
# The container gets the lowest CPU weight and runs under nice, so a server running there keeps priority.
set -euo pipefail

whisper=${1:?Provide the whisper.cpp source archive.}
llama=${2:?Provide the llama.cpp source archive.}
output=${3:?Provide the output folder.}
here=$(cd "$(dirname "$0")" && pwd)
docker=(docker)
docker info >/dev/null 2>&1 || docker=(sudo -n docker)
"${docker[@]}" info >/dev/null 2>&1 || { echo "Docker isn't usable here (not running, or no permission)." >&2; exit 1; }
mkdir -p "$here/$output"
"${docker[@]}" pull --quiet ubuntu:22.04 >/dev/null
"${docker[@]}" run --rm --cpu-shares 64 --network bridge --name tarven-ai-tools \
  -v "$here:/work" -e WHISPER="$whisper" -e LLAMA="$llama" -e OUTPUT="$output" ubuntu:22.04 bash -euo pipefail -c '
    # Whatever happens, what the container wrote belongs to the folder'"'"'s owner, not to root.
    trap '"'"'chown -R "$(stat -c %u /work)":"$(stat -c %g /work)" /work 2>/dev/null || true'"'"' EXIT
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq >/dev/null
    apt-get install -y -qq --no-install-recommends cmake ninja-build g++ gcc clang lld g++-aarch64-linux-gnu gcc-aarch64-linux-gnu \
      git ca-certificates python3 >/dev/null
    build() {
      local name=$1 archive=$2 target=$3 arch=$4 options=$5
      local source=/tmp/$name-src build=/tmp/$name-$arch out=/work/$OUTPUT/$arch/$name
      rm -rf "$source" "$build"
      mkdir -p "$source" "$out"
      tar -xzf "/work/$archive" -C "$source" --strip-components 1
      # llama.cpp warns when it has no web page to embed; Tarven starts it with --no-webui, so
      # that is the intended build and the note is only a status line.
      if [ -f "$source/scripts/ui-assets.cmake" ]; then
        sed -i "s/message(WARNING \"UI: no assets available/message(STATUS \"UI: no assets available/" "$source/scripts/ui-assets.cmake"
        grep -q "message(STATUS \"UI: no assets available" "$source/scripts/ui-assets.cmake"
      fi
      # Built from a release archive, not a git checkout: no build info, which is only a status line too.
      if [ -f "$source/common/CMakeLists.txt" ]; then
        sed -i "s/message(WARNING \"Git repository not found/message(STATUS \"Git repository not found/" "$source/common/CMakeLists.txt"
      fi
      local cross=()
      if [ "$arch" = arm64 ]; then
        cross=(-DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64
          -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++
          -DCMAKE_C_COMPILER_TARGET=aarch64-linux-gnu -DCMAKE_CXX_COMPILER_TARGET=aarch64-linux-gnu
          -DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld -DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld)
      fi
      # Shared ggml libraries beside the program, found through $ORIGIN, so the CPU variant fitting
      # the processor is loaded at start.
      nice -n 19 cmake -S "$source" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release "${cross[@]}" \
        -DBUILD_SHARED_LIBS=ON -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON -DGGML_NATIVE=OFF \
        -DGGML_OPENMP=OFF -DGGML_BLAS=OFF -DGGML_CCACHE=OFF -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON "-DCMAKE_INSTALL_RPATH=\$ORIGIN" \
        $options >/dev/null
      nice -n 19 cmake --build "$build" --target "$target" -j "$(nproc)"
      cp "$build/bin/$target" "$out/"
      # The libraries with their version names and links (libggml.so.0 -> libggml.so.0.9.4).
      # whisper.cpp keeps libwhisper in src/, the ggml libraries are in bin/.
      find "$build" -name "*.so*" \( -type f -o -type l \) -not -path "*/CMakeFiles/*" -exec cp -a {} "$out/" \;
      # Every library the program needs must now be beside it.
      if [ "$arch" = x64 ]; then
        ! LD_LIBRARY_PATH= ldd "$out/$target" | grep -q "not found" || { ldd "$out/$target" >&2; exit 1; }
      fi
      cp "$source/LICENSE" "$out/LICENSE"
    }
    for arch in x64 arm64; do
      build whisper "$WHISPER" whisper-cli "$arch" \
        "-DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF -DWHISPER_SDL2=OFF -DWHISPER_CURL=OFF"
      build llama "$LLAMA" llama-server "$arch" \
        "-DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_CONNECT=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_APP=OFF"
    done
    # The x64 programs must start here; the arm64 ones can only be checked for their architecture.
    /work/$OUTPUT/x64/whisper/whisper-cli --help >/dev/null 2>&1 || { /work/$OUTPUT/x64/whisper/whisper-cli --help 2>&1 | tail -3 >&2; echo "whisper-cli does not start." >&2; exit 1; }
    /work/$OUTPUT/x64/llama/llama-server --version
  '
