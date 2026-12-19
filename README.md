<div align="center">
  <img src="BarKit/Assets.xcassets/BrandMark.imageset/BarKit.png" width="108" alt="BarKit app icon" />
  <h1>BarKit</h1>
  <p><strong>Choose which apps show in your Mac’s menu bar.</strong></p>
  <p>Keep a few icons in view, tuck the rest away, and reveal them with a click or a shortcut.</p>
  <p><sub>macOS 27 or later · Apple Silicon and Intel</sub></p>
  <p>
    <a href="https://github.com/rafaelreverberi/BarKit/releases/latest"><strong>Download for Mac</strong></a> ·
    <a href="#install">Install</a> ·
    <a href="CHANGELOG.md">Changelog</a>
  </p>
  <a href="docs/screenshots/menu-bar.png">
    <img src="docs/screenshots/menu-bar.png" width="880" alt="BarKit’s Menu Bar settings, showing a preview of the three visibility rules above a searchable list of apps." />
  </a>
</div>

## Make the menu bar yours

Choose a rule for each app BarKit can identify in the macOS menu bar settings.

| Rule | What happens |
| --- | --- |
| **Always visible** | BarKit keeps the app’s macOS visibility switch on. |
| **Hideable** | The app appears when you reveal your hideable icons. |
| **Always hidden** | BarKit keeps the app’s macOS visibility switch off. |

Press **Control–Space** to reveal or hide the middle group. You can change the shortcut in **Keyboard**, or use BarKit’s optional menu bar item as an arrow or an invisible click area. Right-click the item for settings and more actions.

**Smart** auto-hide waits until you switch windows. **Timer** hides the group after a delay you choose. macOS handles icon order, available space and system items such as Wi-Fi and Control Center. Each rule applies to the whole app.

## Install

1. Download the universal DMG from the [latest GitHub release](https://github.com/rafaelreverberi/BarKit/releases/latest).
2. Open the DMG, drag **BarKit** into **Applications**, then launch it from there.
3. Follow the welcome tour. When asked, select the **Preferences** folder for Control Center so BarKit can read and change the relevant visibility switches.

The DMG is ad hoc signed and has no Apple notarization. macOS may ask for approval on first launch. [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445)

<table>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/onboarding-access.png"><img src="docs/screenshots/onboarding-access.png" alt="The setup screen explaining why BarKit asks for access to the Control Center Preferences folder." /></a>
      <sub>Grant folder access</sub>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/onboarding-practice.png"><img src="docs/screenshots/onboarding-practice.png" alt="The practice screen with a sample menu bar for trying the reveal shortcut." /></a>
      <sub>Try the toggle in the guided tour</sub>
    </td>
  </tr>
</table>

## Settings

**General** covers login, auto-hide, appearance, language and updates. **Keyboard** lets you record a shortcut and check it for conflicts. The app interface is available in English and German.

<table>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/general.png"><img src="docs/screenshots/general.png" alt="General settings showing language, background launch, menu bar item and appearance options." /></a>
      <sub>General</sub>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/keyboard.png"><img src="docs/screenshots/keyboard.png" alt="Keyboard settings showing the configurable menu bar toggle and the Quit BarKit shortcut." /></a>
      <sub>Keyboard</sub>
    </td>
  </tr>
</table>

Explore the [welcome screen](docs/screenshots/onboarding-welcome.png), [rule preview](docs/screenshots/onboarding-ready.png) or [Diagnostics](docs/screenshots/diagnostics.png).

## Local access and recovery

BarKit uses the Control Center Preferences folder you select. It changes only the visibility field for identifiable third-party apps and saves each switch’s original value before first changing it. Your rules and recovery data stay on your Mac. Core features work offline and require no account, screen recording or keystroke monitoring.

BarKit contacts GitHub for software updates when you check manually or enable automatic checks. **Diagnostics → Report a Problem…** opens a GitHub issue draft with your app version, macOS version, Mac architecture and app language. You choose what to submit.

Before uninstalling, use **Diagnostics → Restore Switches…** to restore the macOS switches changed by BarKit. If a visible icon falls out of sync with its rule, **Diagnostics → Reload Menu Bar** asks macOS to reload the menu bar and reapplies your saved rules.

## Updates

Choose **General → Updates → Check for Updates…** to check GitHub Releases. BarKit shows the release notes in your app language and can download and prepare updates automatically. A prepared update installs when you choose **Install and Relaunch** or the next time you quit BarKit. You can turn automatic checks and installs off in **General**.

While the repository is private, use GitHub Releases from an account with access. The in-app update feed uses GitHub’s public release endpoint.

## Build from source

You’ll need Xcode 27 and the macOS 27 SDK. BarKit uses Swift 6, AppKit and SwiftUI.

```sh
git clone https://github.com/rafaelreverberi/BarKit.git
cd BarKit
./script/build_and_run.sh --verify
```

The script builds, verifies and opens `build/BarKit.app`. You can also open `BarKit.xcodeproj` and run the **BarKit** scheme in Xcode.

[Technical notes](RESEARCH.md) · [Tests and release packaging](TESTING.md) · [Changelog](CHANGELOG.md) · [Report an issue](https://github.com/rafaelreverberi/BarKit/issues)
