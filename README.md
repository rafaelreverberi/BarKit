<div align="center">
  <img src="BarKit/Assets.xcassets/BrandMark.imageset/BarKit.png" width="108" height="108" alt="BarKit app icon" />
  <h1>BarKit</h1>
  <p><strong>Choose which apps appear in your Mac’s menu bar.</strong><br />
  Keep your everyday icons in view and reveal the rest with a click or a shortcut.</p>
  <p>
    <a href="#install"><img src="docs/badges/macos.svg" height="34" alt="macOS 27 or later" /></a>
    <a href="https://www.swift.org/"><img src="docs/badges/swift.svg" height="34" alt="Built with Swift 6" /></a>
    <a href="#install"><img src="docs/badges/apple-silicon.svg" height="34" alt="Apple silicon" /></a>
  </p>
  <p>
    <a href="https://github.com/rafaelreverberi/BarKit/releases/latest"><img src="docs/badges/download-for-mac.svg" width="216" height="49" alt="Download BarKit for Mac" /></a>
    <br />
    <sub><a href="#install">Installation help</a></sub>
  </p>
  <a href="docs/screenshots/settings-menu-bar.webp">
    <img src="docs/screenshots/settings-menu-bar.webp" width="860" alt="BarKit’s Menu Bar settings with a visibility preview, app search, and per-app rules." />
  </a>
</div>

## Install

1. Download the DMG, open it, and drag **BarKit** into **Applications**.
2. Open BarKit and follow the short welcome tour.
3. When prompted, select the Control Center **Preferences** folder. BarKit uses this access to change which third-party apps appear in your menu bar.

BarKit requires **macOS 27 or later** and a Mac with **Apple silicon**. The app is ad hoc signed and has no Apple notarization, so macOS may ask for approval the first time you open it. [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445)

<table>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/onboarding-folder-access.webp"><img src="docs/screenshots/onboarding-folder-access.webp" alt="The setup screen explaining the Control Center Preferences folder grant." /></a><br />
      <sub>Grant folder access</sub>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/onboarding-toggle-icons.webp"><img src="docs/screenshots/onboarding-toggle-icons.webp" alt="The practice screen with a sample menu bar for trying the reveal shortcut." /></a><br />
      <sub>Try showing and hiding icons</sub>
    </td>
  </tr>
</table>

[See the welcome screen](docs/screenshots/onboarding-welcome.webp).

## Set up your menu bar

In **Menu Bar**, give each supported app one of three rules.

| Rule | What happens |
| --- | --- |
| **Always visible** | BarKit keeps the app’s macOS visibility switch on. |
| **Hideable** | The app appears when you reveal your hideable icons. |
| **Always hidden** | BarKit keeps the app’s macOS visibility switch off. |

Press **Control–Space** or click the optional BarKit item to toggle your hideable icons. **Smart** auto-hide waits until you switch windows. **Timer** hides the group after a delay you choose. macOS handles icon order, available space and system items such as Wi-Fi and Control Center.

Use **General** to set background launch, auto-hide and updates. Use **Keyboard** to change the toggle shortcut. The app is available in English and German.

<table>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/settings-general.webp"><img src="docs/screenshots/settings-general.webp" alt="General settings showing language, background launch and appearance." /></a><br />
      <sub>General settings</sub>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/settings-keyboard.webp"><img src="docs/screenshots/settings-keyboard.webp" alt="Keyboard settings showing the configurable menu bar toggle." /></a><br />
      <sub>Keyboard shortcuts</sub>
    </td>
  </tr>
</table>

Explore [arranging icons](docs/screenshots/onboarding-arrange-icons.webp), the [visibility rule preview](docs/screenshots/onboarding-finish.webp) or [Diagnostics](docs/screenshots/settings-diagnostics.webp).

## Local access and recovery

Your rules and recovery data stay on your Mac. BarKit uses the folder you select and saves each switch’s original value before changing it. Core features work offline without an account or screen recording.

To undo those changes before uninstalling, use **Diagnostics → Restore Switches…**. If an icon falls out of sync with its rule, use **Diagnostics → Reload Menu Bar**.

Get new builds from [GitHub Releases](https://github.com/rafaelreverberi/BarKit/releases/latest). **General → Updates** controls automatic update checks and installs. BarKit verifies the downloaded DMG against the release’s SHA-256 checksum before preparing the update.

[Changelog](CHANGELOG.md) · [Report an issue](https://github.com/rafaelreverberi/BarKit/issues)

<details>
<summary>Build from source</summary>

BarKit uses Swift 6, AppKit and SwiftUI. Building requires Xcode 27 and the macOS 27 SDK.

```sh
git clone https://github.com/rafaelreverberi/BarKit.git
cd BarKit
./script/build_and_run.sh --verify
```

[Technical notes](RESEARCH.md) · [Testing and release packaging](TESTING.md)

</details>

## License

The [BarKit Personal Use License](LICENSE.md) allows private, non-commercial use and local modifications. Uploading or sharing modified versions is prohibited. Redistributing unmodified copies or charging for BarKit requires written permission.
