# Testing and releases

Run the BarKit test scheme on macOS with Xcode 27 and the macOS 27 SDK.

```sh
xcodebuild -project BarKit.xcodeproj -scheme BarKit \
  -destination 'platform=macOS' -derivedDataPath build/DerivedData test
```

The test suite for BarKit 0.2.1 (build 7) passed **39 tests** on Apple Silicon with macOS 27.3 and Xcode 27.3. Engine tests use a controlled backend and temporary configuration files. The updater tests use local fixtures and mocked release and installation clients.

| Area | Covered behavior |
| --- | --- |
| Visibility | The three rules, consecutive toggles, restored timer settings and Smart auto-hide. |
| Missing apps | Saved rules survive unavailable apps without preventing operations on installed apps. |
| Live synchronization | The known stale-process pattern, recovery when applying rules and read-only status scans. |
| Status and storage | External changes, missing folder access, JSON round trips, backups, incompatible versions and interrupted writes. |
| Quit and reopen | Pending writes finish on orderly quit. Confirmed visibility and recovery entries survive relaunch. |
| Keyboard and menu bar | Legacy settings migration, configurable toggle shortcuts and fixed Quit behavior. |
| Control Center data | Only unique, valid third-party records are edited. Unknown rows, system entries and extra fields are preserved. |
| Login | LaunchAgent migration, installed-app selection, failed registration and disabling the agent. |
| Updates | Release selection, checksums, up-to-date and unavailable feeds, download and installation handoff, and bilingual Markdown notes. |

## Local integration

The December 15, 2026, runs used an Apple Silicon Mac running macOS 27.3 (26C62), Xcode 27.3 (27C47) and the macOS 27.3 SDK.

- `./script/build_and_run.sh --verify` built and launched the app. The menu bar arrow toggled icons with the settings window closed. Right-click opened the BarKit menu. The invisible click area used the same status item and the **Off** setting removed it.
- **Timer** hid the test icons after the configured ten-second interval. **Smart** left icons visible while a menu was open. Switching to another app then hid them. Clicking an already active window left the icons visible until the next window click after using the menu bar.
- Removing a test app left its rule visible as unavailable. Resuming still applied the rule for another installed app. The temporary test rule was removed afterward.
- In the observed OneDrive and Only Switch mismatch, the saved switches were already off. Restarting the menu bar process applied them. The Diagnostics reload performed the same recovery. Two subsequent hotkey toggles left the healthy menu bar process running.
- The retired settings shortcut did not open BarKit from Finder. Opening BarKit again brought its window forward. The tested quit path preserved the saved switch and journal entries without launching System Settings.
- In the direct-access test, the previous Control Center folder grant was reused. The confirmed stored values changed after about 126 ms for hiding and 101 ms for revealing, with BarKit’s window closed and System Settings quit. These figures are observations of the stored state from one Mac.

For **0.2.1**, the background launch and reopen test kept one running process. The settings tabs and installed release notes were also exercised in the local build. The DMG was mounted, its bundled version and architecture were checked, and both release assets were downloaded from GitHub and compared with the local files.

## Manual checks

- Enable login launch from a copy installed under **Applications**, then check actual logout and login or a full restart.
- Repeat the wake, display and Space transitions on the supported configurations you want to cover, including full screen and displays with different menu bar widths.
- In a dedicated test configuration, force-quit BarKit after changing a switch. Check recovery after relaunch and after revoking the folder grant.
- For live update checks, use a publicly readable GitHub release feed. An authenticated download from a private repository verifies that the asset is available to collaborators. The app uses the unauthenticated feed.

## Package a release

```sh
./script/package_dmg.sh
cd build/distribution
shasum -a 256 -c SHA256SUMS.txt
```

The script needs Xcode, ImageMagick and `uv`. It produces an ad hoc signed Apple silicon DMG and `SHA256SUMS.txt`. Before upload, mount the DMG and check the bundled version and build, the `arm64` architecture, and the **Applications** link.

Keep the updater feed in this repository. Attach the DMG and `SHA256SUMS.txt` to the matching draft release before publishing it. The checksum entry must use the exact DMG filename. Use [immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases) to lock the published assets and tag.

Write release notes in Markdown. Use `## English` and `## Deutsch` in the GitHub release description so the app can choose the appropriate section. Headings, paragraphs, lists, emphasis, code and links are rendered in the updater. Add the same release to [CHANGELOG.md](CHANGELOG.md), which is bundled with the app for the installed-version notes.
