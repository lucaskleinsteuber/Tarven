#!/bin/zsh
# Builds Tarven's own whisper.cpp and llama.cpp for the Linux server packages (x64 and arm64) on
# the owner's Linux server, in a throwaway container (build-ai-tools-linux-in-docker.sh), and keeps
# them in Local/Package Cache/ai-tools-linux/<whisper>-<llama>/<arch>/{whisper,llama}. Prints that
# folder. The sources are the same pinned archives as the Mac builds. The host comes from
# TARVEN_LINUX_PACKAGE_HOST and TARVEN_LINUX_PACKAGE_SSH_CONFIG, as for the Linux app's packages.
set -euo pipefail

repository_root=${0:A:h:h:h}
source "$repository_root/scripts/tools/workspace-paths.sh"
sh "$repository_root/scripts/tools/prune-workspace.sh"

whisper_version=1.8.3
whisper_sha256=870ba21409cdf66697dc4db15ebdb13bc67037d76c7cc63756c81471d8f1731a
llama_version=1.1.0
llama_sha256=370603b8d973f4c02cd68ff2b815859c0f71878a57075cf2758015ceb7fc7990
configuration_hash=$(cat "$0" "$repository_root/scripts/build/build-ai-tools-linux-in-docker.sh" | shasum -a 256 | cut -d ' ' -f 1)
output="$other_root/Package Cache/ai-tools-linux/$whisper_version-$llama_version"

if [[ "${1:-}" != --rebuild && -f "$output/build-configuration.sha256" \
  && "$(cat "$output/build-configuration.sha256")" == "$configuration_hash" ]]; then
  print -r -- "$output"
  exit 0
fi

fetch() {
  local name=$1 url=$2 sha=$3 archive=$4
  mkdir -p "${archive:h}"
  if [[ ! -f "$archive" ]]; then
    print -u2 -r -- "Downloading $name from GitHub..."
    curl --fail --location --silent --show-error --output "$archive.partial" "$url"
    mv "$archive.partial" "$archive"
  fi
  print -r -- "$sha  $archive" | shasum -a 256 -c - >/dev/null 2>&1 \
    || { rm -f "$archive"; print -u2 -r -- "The $name source does not match its pinned SHA-256; it was removed."; exit 1; }
}
whisper_archive="$other_root/Package Cache/whisper/whisper.cpp-$whisper_version.tar.gz"
llama_archive="$other_root/Package Cache/llama/llama.cpp-$llama_version.tar.gz"
fetch whisper.cpp "https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v$whisper_version.tar.gz" "$whisper_sha256" "$whisper_archive"
fetch llama.cpp "https://github.com/ggml-org/llama.cpp/archive/refs/tags/v$llama_version.tar.gz" "$llama_sha256" "$llama_archive"

host=${TARVEN_LINUX_PACKAGE_HOST:?Set TARVEN_LINUX_PACKAGE_HOST to the Linux computer that builds them.}
ssh_options=(-o BatchMode=yes)
[[ -z "${TARVEN_LINUX_PACKAGE_SSH_CONFIG:-}" ]] || ssh_options+=(-F "$TARVEN_LINUX_PACKAGE_SSH_CONFIG")
remote_dir=".cache/tarven-ai-tools/$whisper_version-$llama_version"
ssh "${ssh_options[@]}" "$host" "rm -rf '$remote_dir' && mkdir -p '$remote_dir'"
scp -q "${ssh_options[@]}" "$whisper_archive" "$llama_archive" "$repository_root/scripts/build/build-ai-tools-linux-in-docker.sh" "$host:$remote_dir/"
ssh "${ssh_options[@]}" "$host" \
  "cd '$remote_dir' && bash build-ai-tools-linux-in-docker.sh '${whisper_archive:t}' '${llama_archive:t}' out" >&2
rm -rf "$output"
mkdir -p "$output"
ssh "${ssh_options[@]}" "$host" "cd '$remote_dir/out' && tar -czf - ." | tar -xzf - -C "$output"
ssh "${ssh_options[@]}" "$host" "rm -rf '$remote_dir' && rmdir .cache/tarven-ai-tools 2>/dev/null; true"
for arch in x64 arm64; do
  [[ -x "$output/$arch/whisper/whisper-cli" && -x "$output/$arch/llama/llama-server" ]] \
    || { print -u2 -r -- "The $arch build is incomplete."; exit 1; }
done
print -r -- "$configuration_hash" > "$output/build-configuration.sha256"
print -r -- "$output"
