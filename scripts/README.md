# Scripts

The scripts live in four folders (since 30.11.2026). Run them from the repository root, for example
`scripts/test/test-linux-app.sh`.

- `build/`: Building apps, servers and their tools.
- `test/`: Tests and checks; fixtures in test/fixtures.
- `release/`: Making and publishing releases.
- `tools/`: Helpers the other scripts use, showcase screenshots and checks.

## Where a script was before

| Before | Now |
| --- | --- |
| `scripts/audit-render-index.py` | `scripts/tools/audit-render-index.py` |
| `scripts/audit-render-screens.sh` | `scripts/tools/audit-render-screens.sh` |
| `scripts/beta-notice.md` | `scripts/release/beta-notice.md` |
| `scripts/build-ai-tools-linux-in-docker.sh` | `scripts/build/build-ai-tools-linux-in-docker.sh` |
| `scripts/build-ai-tools-linux.sh` | `scripts/build/build-ai-tools-linux.sh` |
| `scripts/build-ffmpeg-macos.sh` | `scripts/build/build-ffmpeg-macos.sh` |
| `scripts/build-ios.sh` | `scripts/build/build-ios.sh` |
| `scripts/build-linux-app.sh` | `scripts/build/build-linux-app.sh` |
| `scripts/build-linux-server.sh` | `scripts/build/build-linux-server.sh` |
| `scripts/build-llama-macos.sh` | `scripts/build/build-llama-macos.sh` |
| `scripts/build-mac-app-yourself.sh` | `scripts/build/build-mac-app-yourself.sh` |
| `scripts/build-macos-release.sh` | `scripts/build/build-macos-release.sh` |
| `scripts/build-tvos.sh` | `scripts/build/build-tvos.sh` |
| `scripts/build-whisper-macos.sh` | `scripts/build/build-whisper-macos.sh` |
| `scripts/capture-ios-showcase.sh` | `scripts/tools/capture-ios-showcase.sh` |
| `scripts/capture-showcase.sh` | `scripts/tools/capture-showcase.sh` |
| `scripts/capture-web-showcase.mjs` | `scripts/tools/capture-web-showcase.mjs` |
| `scripts/capture-web-showcase.sh` | `scripts/tools/capture-web-showcase.sh` |
| `scripts/check-swift-format.sh` | `scripts/tools/check-swift-format.sh` |
| `scripts/collect-third-party-notices.sh` | `scripts/build/collect-third-party-notices.sh` |
| `scripts/full-chain-server-control.rb` | `scripts/test/full-chain-server-control.rb` |
| `scripts/install-linux-app.sh` | `scripts/release/install-linux-app.sh` |
| `scripts/mac-registered-notice.md` | `scripts/release/mac-first-launch-notice.md` (replaced, 30.11.2026) |
| `scripts/make-showcase.swift` | `scripts/tools/make-showcase.swift` |
| `scripts/make-tv-brand-images.swift` | `scripts/build/make-tv-brand-images.swift` |
| `scripts/make-web-icons.swift` | `scripts/build/make-web-icons.swift` |
| `scripts/package-linux-app-in-docker.sh` | `scripts/build/package-linux-app-in-docker.sh` |
| `scripts/package-linux-app.sh` | `scripts/build/package-linux-app.sh` |
| `scripts/package-macos-release.sh` | `scripts/build/package-macos-release.sh` |
| `scripts/playback-authorized-read-watchdog.rb` | `scripts/test/playback-authorized-read-watchdog.rb` |
| `scripts/playback-evidence-common.sh` | `scripts/test/playback-evidence-common.sh` |
| `scripts/prepare-ios-vlckit.sh` | `scripts/build/prepare-ios-vlckit.sh` |
| `scripts/prepare-tvvlckit.sh` | `scripts/build/prepare-tvvlckit.sh` |
| `scripts/prepare-vlckit.sh` | `scripts/build/prepare-vlckit.sh` |
| `scripts/probe-free-macos-entitlements.sh` | `scripts/test/probe-free-macos-entitlements.sh` |
| `scripts/probe-profileless-macos-continuity.sh` | `scripts/test/probe-profileless-macos-continuity.sh` |
| `scripts/probe-profileless-macos-signing.sh` | `scripts/test/probe-profileless-macos-signing.sh` |
| `scripts/promote-release.sh` | `scripts/release/promote-release.sh` |
| `scripts/prune-workspace.sh` | `scripts/tools/prune-workspace.sh` |
| `scripts/publish-linux-app-release.sh` | `scripts/release/publish-linux-app-release.sh` |
| `scripts/publish-release.sh` | `scripts/release/publish-release.sh` |
| `scripts/release-links.py` | `scripts/release/release-links.py` |
| `scripts/synthetic-signing.sh` | `scripts/test/synthetic-signing.sh` |
| `scripts/test-autosleep-decisions.sh` | `scripts/test/test-autosleep-decisions.sh` |
| `scripts/test-get-tarven.sh` | `scripts/test/test-get-tarven.sh` |
| `scripts/test-hardware-encoding.sh` | `scripts/test/test-hardware-encoding.sh` |
| `scripts/test-host-watchdog.sh` | `scripts/test/test-host-watchdog.sh` |
| `scripts/test-ios-layout.sh` | `scripts/test/test-ios-layout.sh` |
| `scripts/test-ios-logic.sh` | `scripts/test/test-ios-logic.sh` |
| `scripts/test-linux-app-flatpak.sh` | `scripts/test/test-linux-app-flatpak.sh` |
| `scripts/test-linux-app-install.sh` | `scripts/test/test-linux-app-install.sh` |
| `scripts/test-linux-app-startup.sh` | `scripts/test/test-linux-app-startup.sh` |
| `scripts/test-linux-app.sh` | `scripts/test/test-linux-app.sh` |
| `scripts/test-linux-server-install.sh` | `scripts/test/test-linux-server-install.sh` |
| `scripts/test-linux-server-takeover.sh` | `scripts/test/test-linux-server-takeover.sh` |
| `scripts/test-macos-audio-settings.sh` | `scripts/test/test-macos-audio-settings.sh` |
| `scripts/test-macos-termination.sh` | `scripts/test/test-macos-termination.sh` |
| `scripts/test-macos-updater.sh` | `scripts/test/test-macos-updater.sh` |
| `scripts/test-macos.sh` | `scripts/test/test-macos.sh` |
| `scripts/test-native-host.sh` | `scripts/test/test-native-host.sh` |
| `scripts/test-playback-authorized-source.sh` | `scripts/test/test-playback-authorized-source.sh` |
| `scripts/test-playback-full-chain.sh` | `scripts/test/test-playback-full-chain.sh` |
| `scripts/test-playback-historical.sh` | `scripts/test/test-playback-historical.sh` |
| `scripts/test-profileless-signing-policy.sh` | `scripts/test/test-profileless-signing-policy.sh` |
| `scripts/test-prune-workspace.sh` | `scripts/test/test-prune-workspace.sh` |
| `scripts/test-recovery-disk-full.sh` | `scripts/test/test-recovery-disk-full.sh` |
| `scripts/test-release-app-autostart.sh` | `scripts/test/test-release-app-autostart.sh` |
| `scripts/test-server-benchmarks.sh` | `scripts/test/test-server-benchmarks.sh` |
| `scripts/test-server-settings-render.sh` | `scripts/test/test-server-settings-render.sh` |
| `scripts/test-server-transport.sh` | `scripts/test/test-server-transport.sh` |
| `scripts/test-server-update-signature.sh` | `scripts/test/test-server-update-signature.sh` |
| `scripts/test-server-wine.sh` | `scripts/test/test-server-wine.sh` |
| `scripts/test-tvos-device.sh` | `scripts/test/test-tvos-device.sh` |
| `scripts/test-tvos-logic.sh` | `scripts/test/test-tvos-logic.sh` |
| `scripts/test-tvos-ui.sh` | `scripts/test/test-tvos-ui.sh` |
| `scripts/test-update-handoff-sandbox.sh` | `scripts/test/test-update-handoff-sandbox.sh` |
| `scripts/test-update-installer.sh` | `scripts/test/test-update-installer.sh` |
| `scripts/test-update-worker.sh` | `scripts/test/test-update-worker.sh` |
| `scripts/verify-build-number.sh` | `scripts/release/verify-build-number.sh` |
| `scripts/verify-product-names.sh` | `scripts/tools/verify-product-names.sh` |
| `scripts/verify-profileless-macos-entitlements.sh` | `scripts/test/verify-profileless-macos-entitlements.sh` |
| `scripts/verify-profileless-macos-identity.sh` | `scripts/test/verify-profileless-macos-identity.sh` |
| `scripts/verify-vlc-audio-filters.py` | `scripts/test/verify-vlc-audio-filters.py` |
| `scripts/web-showcase-fixture.mjs` | `scripts/tools/web-showcase-fixture.mjs` |
| `scripts/web-showcase-media.mjs` | `scripts/tools/web-showcase-media.mjs` |
| `scripts/workspace-paths.sh` | `scripts/tools/workspace-paths.sh` |
| `scripts/tests/` | `scripts/test/fixtures/` |
