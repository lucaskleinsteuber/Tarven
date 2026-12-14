#!/bin/zsh
# Measures how long Tarven Test takes from launch to Home: the profile picker, the PIN accepted,
# Home's data, Home on screen and its first pictures ("measure instead of guess").
#
#   TARVEN_BENCH_PIN=1234 zsh scripts/test/benchmark-mac-startup.sh [runs] [app]
#
# Needs a Tarven Test build (TARVEN_TEST_EDITION=1 scripts/build/build-macos-release.sh) and a test
# server with an invented library; never the owner's server. The first run pairs the app with
# TARVEN_BENCH_PAIR_URL and TARVEN_BENCH_PAIR_CODE when it has no connection yet. Each run opens a
# window for a few seconds, launched from its own folder under ~/Library/Caches/Tarven/TestRuns.
set -euo pipefail

repository_root=${0:A:h:h:h}
source "$repository_root/scripts/tools/workspace-paths.sh"
# Old builds and test results are removed first; see prune-workspace.sh.
/bin/sh "$repository_root/scripts/tools/prune-workspace.sh" || true
runs=${1:-8}
build_number=$(sed -n 's/^CURRENT_PROJECT_VERSION = \([0-9][0-9]*\)$/\1/p' "$repository_root/clients/macos/Configuration/BuildNumber.xcconfig")
source_app=${2:-"$other_root/Build/Build $build_number Test/Tarven Test.app"}
[[ -d "$source_app" ]] || { print -u2 "No Tarven Test build at $source_app"; exit 1; }
[[ -n "${TARVEN_BENCH_PIN:-}" ]] || { print -u2 "Set TARVEN_BENCH_PIN to the test profile's PIN."; exit 1; }

run_id="startup-$(date -u +%Y%m%dT%H%M%SZ)-$(uuidgen | tr '[:upper:]' '[:lower:]' | cut -c1-8)"
stage="$HOME/Library/Caches/Tarven/TestRuns/$run_id"
results="$other_root/Test Results/$run_id"
mkdir -p "$stage" "$results"
trap 'rm -rf "$stage"' EXIT
ditto "$source_app" "$stage/Tarven Test.app"
binary="$stage/Tarven Test.app/Contents/MacOS/Tarven Test"
[[ -x "$binary" ]] || binary=$(print -l "$stage/Tarven Test.app/Contents/MacOS/"*(*) | head -1)

for run in $(seq 1 "$runs"); do
  log="$results/run-$run.log"
  TARVEN_STARTUP_TRACE=1 TARVEN_BENCH_QUIT=1 TARVEN_BENCH_PIN="$TARVEN_BENCH_PIN" \
    TARVEN_BENCH_PAIR_URL="${TARVEN_BENCH_PAIR_URL:-}" TARVEN_BENCH_PAIR_CODE="${TARVEN_BENCH_PAIR_CODE:-}" \
    "$binary" 2>"$log" >/dev/null &
  app=$!
  for _ in {1..300}; do kill -0 "$app" 2>/dev/null || break; sleep 0.1; done
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  grep -c TARVEN_STARTUP "$log" >/dev/null || print -u2 "Run $run recorded nothing."
  sleep 1
done

python3 -I - "$results" <<'PY'
import pathlib, statistics, sys
root = pathlib.Path(sys.argv[1])
marks = {}
for log in sorted(root.glob("run-*.log")):
    seen = {}
    for line in log.read_text(errors="replace").splitlines():
        parts = line.split(None, 2)
        if len(parts) == 3 and parts[0] == "TARVEN_STARTUP":
            seen.setdefault(parts[2], float(parts[1]))
    # Times after the PIN are also shown relative to it, the part a person waits for.
    pin = seen.get("pin.accepted")
    for name, value in seen.items():
        marks.setdefault(name, []).append(value)
        if pin is not None and value >= pin and name != "pin.accepted":
            marks.setdefault("pin → " + name, []).append(value - pin)
order = sorted(marks, key=lambda name: (name.startswith("pin → "), statistics.median(marks[name])))
lines = [f"{'mark':34} {'median ms':>10} {'min':>8} {'max':>8}  runs"]
for name in order:
    values = marks[name]
    lines.append(f"{name:34} {statistics.median(values):10.0f} {min(values):8.0f} {max(values):8.0f}  {len(values)}")
summary = "\n".join(lines)
(root / "summary.txt").write_text(summary + "\n")
print(summary)
PY
print "Results: $results"
