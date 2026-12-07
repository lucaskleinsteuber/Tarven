#!/bin/zsh
set -euo pipefail

repository_root=${0:A:h:h:h}
source "$repository_root/scripts/tools/workspace-paths.sh"
# Old builds and test results are removed first; see prune-workspace.sh.
/bin/sh "$repository_root/scripts/tools/prune-workspace.sh" || true
# Unformatted Swift fails here, before anything is built (scripts/tools/check-swift-format.sh).
bash "$repository_root/scripts/tools/check-swift-format.sh"
runtime_parent="$HOME/Library/Caches/Tarven/TestRuns"
run_id="$(date -u +%Y%m%dT%H%M%SZ)-$(uuidgen | tr '[:upper:]' '[:lower:]')"
runtime_root="$runtime_parent/$run_id"
derived_data="$runtime_root/DerivedData"
temporary_unit_result="$runtime_root/Tarven-Unit.xcresult"
temporary_ui_result="$runtime_root/Tarven-UI.xcresult"
temporary_log="$runtime_root/xcodebuild.log"
result_root="$other_root/Test Results"
log_root="$other_root/Logs"
final_unit_result="$result_root/Tarven-macOS-Unit-$run_id.xcresult"
final_ui_result="$result_root/Tarven-macOS-UI-$run_id.xcresult"
final_log="$log_root/Tarven-macOS-$run_id.log"
unit_test_filter="${TARVEN_UNIT_TEST_FILTER:-TarvenTests}"
unit_test_exclusions=(-skip-testing:TarvenTests/PlaybackFullChainTests)

if [[ "${TARVEN_LOGIC_ONLY:-0}" == "1" ]]; then
  # Keep native engines, decoder/rendering probes and optional live-server credentials out
  # of this explicit logic-only run. Controller/transport tests with injected fakes remain.
  if [[ "$unit_test_filter" != TarvenTests && "$unit_test_filter" != TarvenTests/* ]]; then
    print -u2 "Logic-only runs must select TarvenTests, not a UI test target."
    exit 1
  fi
  for suite in PlaybackEngineReliabilityTests PlaybackStartTests PlayerComfortTests \
    ScrubPreviewTests TarvenIntegrationTests ImportPlanningTests MetadataEditorTests \
    ServerSettingsRenderTests PlayerFullScreenKeyboardTests; do
    unit_test_exclusions+=("-skip-testing:TarvenTests/$suite")
  done
fi

mkdir -p "$runtime_root" "$result_root" "$log_root"

stop_test_hosts() {
  # Never stop the installed app or another task's host. Only this run owns these PIDs.
  local test_pid test_command
  for test_pid in $(pgrep -x Tarven 2>/dev/null || true) $(pgrep -x TarvenUITests-Runner 2>/dev/null || true); do
    test_command=$(ps -p "$test_pid" -o comm= 2>/dev/null || true)
    if [[ "$test_command" == "$runtime_root/"* ]]; then
      kill -TERM "$test_pid" 2>/dev/null || true
    fi
  done
}

finish() {
  exit_code=$?
  set +e
  stop_test_hosts
  if [[ -d "$temporary_unit_result" ]]; then
    ditto "$temporary_unit_result" "$final_unit_result"
  fi
  if [[ -d "$temporary_ui_result" ]]; then
    ditto "$temporary_ui_result" "$final_ui_result"
  fi
  if [[ -f "$temporary_log" ]]; then
    cp "$temporary_log" "$final_log"
  fi
  rm -rf "$runtime_root"
  exit $exit_code
}
trap finish EXIT

stop_test_hosts
"$repository_root/scripts/build/prepare-vlckit.sh"

DEVELOPER_DIR="$developer_dir" xcodebuild \
  -project "$repository_root/clients/macos/Tarven.xcodeproj" \
  -scheme Tarven \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$derived_data" \
  -enableCodeCoverage NO \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  CODE_SIGNING_ALLOWED=NO \
  build-for-testing 2>&1 | tee "$temporary_log"

# Sign the test products without a provisioning profile (matching Hard rule 1 /
# build-macos-release.sh), so unit and UI tests keep working after any 7-day
# Mac development profile expires.
team_identifier=${TARVEN_TEAM_ID:-B5N7JVK37J}
signing_identity=${TARVEN_SIGNING_IDENTITY:-}
if [[ -z "$signing_identity" ]]; then
  signing_identity=$(python3 - "$team_identifier" <<'PY'
import datetime, re, subprocess, sys
team = sys.argv[1]
identities = subprocess.run(
    ["/usr/bin/security", "find-identity", "-v", "-p", "codesigning"],
    capture_output=True, text=True, check=False,
).stdout
hashes = []
for line in identities.splitlines():
    m = re.match(r'^\s*\d+\)\s+([0-9A-F]{40})\s+"Apple Development:', line)
    if m and m.group(1) not in hashes:
        hashes.append(m.group(1))
if not hashes:
    sys.exit(0)
certs = subprocess.run(
    ["/usr/bin/security", "find-certificate", "-a", "-Z", "-p", "-c", "Apple Development"],
    capture_output=True, text=True, check=False,
).stdout
current_hash, pem_lines, by_hash = None, [], {}
for line in certs.splitlines():
    m = re.match(r"^SHA-1 hash:\s+([0-9A-F]{40})$", line.strip(), re.I)
    if m:
        current_hash, pem_lines = m.group(1).upper(), []
    elif line.startswith("-----BEGIN CERTIFICATE-----"):
        pem_lines = [line]
    elif pem_lines:
        pem_lines.append(line)
        if line.startswith("-----END CERTIFICATE-----"):
            if current_hash:
                by_hash[current_hash] = "\n".join(pem_lines) + "\n"
            pem_lines = []
best = None
for h in hashes:
    pem = by_hash.get(h)
    if not pem:
        continue
    subj = subprocess.run(
        ["/usr/bin/openssl", "x509", "-noout", "-subject", "-nameopt", "RFC2253"],
        input=pem, capture_output=True, text=True, check=False,
    ).stdout
    if not re.search(rf"(?:^|[=,\s])OU={re.escape(team)}(?:,|$)", subj.strip()):
        continue
    end = subprocess.run(
        ["/usr/bin/openssl", "x509", "-noout", "-enddate"],
        input=pem, capture_output=True, text=True, check=False,
    ).stdout.strip().removeprefix("notAfter=")
    try:
        expires = datetime.datetime.strptime(end, "%b %d %H:%M:%S %Y %Z")
    except ValueError:
        continue
    if best is None or expires > best[0]:
        best = (expires, h)
if best:
    print(best[1])
PY
  )
fi
if [[ -z "$signing_identity" ]]; then
  signing_identity="-"
fi

sign_bundle_contents() {
  local bundle="$1"
  if [[ -d "$bundle/Contents/Frameworks" ]]; then
    for item in "$bundle/Contents/Frameworks/"*(N); do
      /usr/bin/codesign --force --deep --sign "$signing_identity" --timestamp=none "$item"
    done
  fi
}

products_dir="$derived_data/Build/Products/Debug"
test_app="$products_dir/Tarven.app"
test_helper="$test_app/Contents/Helpers/Tarven Server Host.app"
test_bundle="$test_app/Contents/PlugIns/TarvenTests.xctest"
ui_runner="$products_dir/TarvenUITests-Runner.app"
app_entitlements="$runtime_root/test-app.entitlements"
helper_entitlements="$runtime_root/test-helper.entitlements"
runner_entitlements="$runtime_root/test-runner.entitlements"

cp "$repository_root/clients/macos/Configuration/Tarven.entitlements" "$app_entitlements"
/usr/libexec/PlistBuddy -c 'Delete :keychain-access-groups' "$app_entitlements" 2>/dev/null || true
# Xcode only injects private testmanagerd XPC sandbox exceptions when it signs
# the test host itself; omit app-sandbox on this profile-free test host so
# testmanagerd can attach cleanly without a 7-day provisioning profile.
/usr/libexec/PlistBuddy -c 'Delete :com.apple.security.app-sandbox' "$app_entitlements" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.get-task-allow bool true' "$app_entitlements"

cp "$repository_root/clients/macos/Configuration/TarvenServerHost.entitlements" "$helper_entitlements"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.get-task-allow bool true' "$helper_entitlements"

cat > "$runner_entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.get-task-allow</key><true/>
  <key>com.apple.security.cs.disable-library-validation</key><true/>
</dict>
</plist>
PLIST

sign_bundle_contents "$test_app"
if [[ -d "$test_helper" ]]; then
  sign_bundle_contents "$test_helper"
  /usr/bin/codesign --force --sign "$signing_identity" --timestamp=none \
    --entitlements "$helper_entitlements" "$test_helper"
fi
if [[ -d "$test_bundle" ]]; then
  sign_bundle_contents "$test_bundle"
  /usr/bin/codesign --force --sign "$signing_identity" --timestamp=none "$test_bundle"
fi
/usr/bin/codesign --force --sign "$signing_identity" --timestamp=none \
  --entitlements "$app_entitlements" "$test_app"

if [[ -d "$ui_runner" ]]; then
  sign_bundle_contents "$ui_runner"
  for plugin in "$ui_runner/Contents/PlugIns/"*.xctest(N); do
    sign_bundle_contents "$plugin"
    /usr/bin/codesign --force --sign "$signing_identity" --timestamp=none "$plugin"
  done
  /usr/bin/codesign --force --sign "$signing_identity" --timestamp=none \
    --entitlements "$runner_entitlements" "$ui_runner"
fi

# XCTest searches the standalone build-products framework before the signed
# copy embedded in the host. XCFramework processing leaves that standalone
# copy unsigned, so use this run's already signed embedded copy for both paths.
# Never re-sign or modify the shared vendor framework or the installed app.
embedded_vlc="$test_app/Contents/Frameworks/VLCKit.framework"
test_vlc="$products_dir/VLCKit.framework"
if [[ ! -d "$embedded_vlc" || ! -d "$test_vlc" || -L "$test_vlc" ]]; then
  print -u2 "The test host's isolated VLC framework copies are missing or unsafe."
  exit 1
fi
/usr/bin/codesign --verify --strict "$embedded_vlc"
/usr/bin/ditto "$embedded_vlc" "$test_vlc"
/usr/bin/codesign --verify --strict "$test_vlc"

TEST_RUNNER_TARVEN_PLAYBACK_SOAK_SECONDS="${TARVEN_PLAYBACK_SOAK_SECONDS:-15}" \
DEVELOPER_DIR="$developer_dir" xcodebuild \
  -project "$repository_root/clients/macos/Tarven.xcodeproj" \
  -scheme Tarven \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$derived_data" \
  -resultBundlePath "$temporary_unit_result" \
  -enableCodeCoverage NO \
  -parallel-testing-enabled NO \
  -only-testing:"$unit_test_filter" \
  "${unit_test_exclusions[@]}" \
  test-without-building 2>&1 | tee -a "$temporary_log"

stop_test_hosts

if [[ "${TARVEN_SKIP_UI_TESTS:-0}" != "1" && "${TARVEN_LOGIC_ONLY:-0}" != "1" ]]; then
  # TARVEN_UI_TEST_FILTER takes one or more comma-separated test identifiers.
  ui_test_filters=()
  for filter in "${(@s:,:)${TARVEN_UI_TEST_FILTER:-TarvenUITests}}"; do
    ui_test_filters+=("-only-testing:$filter")
  done
  DEVELOPER_DIR="$developer_dir" xcodebuild \
    -project "$repository_root/clients/macos/Tarven.xcodeproj" \
    -scheme Tarven \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$derived_data" \
    -resultBundlePath "$temporary_ui_result" \
    -enableCodeCoverage NO \
    -parallel-testing-enabled NO \
    "${ui_test_filters[@]}" \
    test-without-building 2>&1 | tee -a "$temporary_log"
fi
