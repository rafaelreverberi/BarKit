# Menu bar research on macOS 27

The original investigation was run on December 15, 2026, on an Apple Silicon Mac with macOS 27.3 (26C62), Xcode 27.2 (27B52), and the macOS 27.2 SDK. Measurements below are observations from that Mac.

## What BarKit ships

BarKit reads the third-party app list from the Control Center Preferences folder selected by the user. It maps rules to bundle identifiers and updates the `isAllowed` field of an existing entry only when the mapping is unambiguous. macOS handles icon positions, overflow, system items, and the menu bar on each display. BarKit uses AppKit to manage its own optional status item and a per-user LaunchAgent for background launch at login.

The backend, rule engine, live menu bar synchronization, and login launcher are implemented in [DirectMenuBarBackend.swift](BarKit/DirectMenuBarBackend.swift), [MenuBarEngine.swift](BarKit/MenuBarEngine.swift), [MenuBarConnection.swift](BarKit/MenuBarConnection.swift), and [LoginItemManager.swift](BarKit/LoginItemManager.swift).

## Public APIs and system behavior

- `NSStatusBar` creates status items for the calling app. AppKit can persist their visibility with `autosaveName`. Each item needs its own stable name. AppKit may report an item as visible even when macOS puts it in overflow. The SDK did not expose a matching API for looking up and changing the visibility of another app’s status item. [NSStatusItem.isVisible](https://developer.apple.com/documentation/appkit/nsstatusitem/isvisible) · [NSStatusItem.autosaveName](https://developer.apple.com/documentation/appkit/nsstatusitem/autosavename-swift.property)
- MenuBarAgent was active during testing. Core Graphics window queries at and near the status window level did not return individually attributable items in that session. Accessibility exposed Apple menu bar items on the agent and several apps’ items through `AXExtrasMenuBar`. The availability of that attribute varied with the app and its current state. [Core Graphics window list](https://developer.apple.com/documentation/coregraphics/cgwindowlistcopywindowinfo%28_%3A_%3A%29) · [Thaw architecture](https://github.com/thaw-app/Thaw/blob/development/docs/ARCHITECTURE.md)
- In System Settings, the app-level switches under **Menu Bar → Menu Bar Controls** are separate from system modules and Live Activities. On macOS 27.3, Accessibility reported each app’s display name and checkbox. The checkbox carried no bundle identifier. Changing BatFi’s switch while System Settings was minimized moved a neighboring icon 44 points to the right. Restoring the switch returned the icon to its previous position. [Apple’s menu bar guide](https://support.apple.com/en-ca/guide/mac-help/mchl4af84660/27/mac/27) · [Accessibility API](https://developer.apple.com/documentation/applicationservices/axuielement_h)
- A read-only inspection of MenuBarAgent preferences showed saved positions for status items and system modules. Some keys had stable names. Others included generated identifiers or dynamic content. BarKit leaves these records to macOS. When available, the app can retain Accessibility position observations, including the display ID, with a rule.
- The macOS 27 release notes did not describe a public API for changing another app’s menu bar visibility or adding custom pages to System Settings. SwiftUI’s settings scene belongs to the app that creates it. The macOS Control Center settings page is a system extension. [macOS 27 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes) · [App settings interfaces](https://developer.apple.com/documentation/foundation/adding-a-settings-interface-to-your-app)

Saved positions may change after a reboot, an update or sleep when their identifiers belong to a particular status item or session. A helper may appear as its main app later, a bundle can have several menu bar items, and overflow varies by display. AppKit, MenuBarAgent and Control Center can apply changes independently. BarKit keeps rules keyed by bundle identifier, refreshes after relevant workspace and display events, and retains rules for apps it cannot currently match.

## Approaches considered

| Approach | Observed behavior and trade-offs |
| --- | --- |
| AppKit status items | Public, event-driven APIs for the app’s own items. AppKit can persist their visibility. |
| App switches through Accessibility | Public Accessibility calls against a version-dependent interface. The prototype measured about 116–148 ms for the confirmed switch change alone, excluding the dialog and inventory work. It stopped when a control or app mapping was ambiguous. |
| Manual overflow | macOS controls the layout. Users can use Command-drag to arrange movable icons. |
| Assessment-based visibility restrictions | Undocumented behavior with reported side effects for system items and recording indicators. The restriction applies across an app. |
| Writing preferences | Requires care around undocumented formats, concurrent writers and access to the selected folder. The shipping backend limits its writes to the app visibility field. |
| Spacers, moving windows, overlays or screen capture | Layout depends on window geometry, overflow and displays. Screen capture adds a permission and processing cost. |

The earlier Accessibility prototype saved the original value before operating the corresponding control in System Settings. It could open System Settings in the background if needed and close the instance it had opened. Existing instances stayed open. macOS could briefly show its window behind the active app. A fully hidden launch did not expose usable controls on the test Mac. The app now uses the direct preferences path described below.

BarKit’s global shortcut uses `RegisterEventHotKey` and its conflict check uses `CopySymbolicHotKeys` from HIToolbox. It can detect conflicts with registered global shortcuts, system shortcuts and its own bindings. App-specific key handling is outside the scope of those checks.

## Related projects

- **Ice** used a window- and geometry-based approach. Its macOS 27 reports describe how separator items and earlier layout data alone could not recover the loaded layout. [Ice #954](https://github.com/jordanbaird/Ice/issues/954) · [Ice #1006](https://github.com/jordanbaird/Ice/issues/1006)
- **Hidden Bar** documents changes to long separator items on Golden Gate and the side effects of its direct-download visibility method. Reports include clock clicks, system items, and the camera or microphone indicator. The source was inspected locally at revision `6e69958`. [Hidden Bar releases](https://github.com/consolelabs/hidden/releases) · [macOS 27 limits](https://github.com/consolelabs/hidden/blob/develop/docs/macos27-known-limits.md)
- **Thaw** describes app-wide visibility in its macOS 27 architecture and a separate route for managing icon order. It also documents the Control Center app list. [Thaw architecture](https://github.com/thaw-app/Thaw/blob/development/docs/ARCHITECTURE.md) · [Thaw’s app-list notes](https://www.getthaw.app/docs/thaw/frequent-issues)
- **Bartender 7** documents app-wide visibility, compatibility limits for older apps, and fixes for display changes, dragging and startup timing. Its release notes do not establish the implementation details. [Bartender 7 release notes](https://www.macbartender.com/Bartender7/release_notes/)
- **BetterTouchTool** documents a layout-loading action. The developer describes the macOS 27 approaches as unofficial. The related discussions report interactions with Notification Center and app-wide visibility. [Developer discussion](https://community.folivora.ai/t/macos-27-golden-gate-menu-bar-management-broken-solutions-ice-thaw-bartender-barbee-etc/47232) · [Notification Center discussion](https://community.folivora.ai/t/hide-menu-bar-affect-notification-center/48336)

## Control Center preferences

Tuck documents the `trackedApplications` key in `~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist`. In the initial investigation, a direct read without a folder grant returned `Operation not permitted`, and a `defaults` export did not include the key. Tuck’s notes also describe an earlier whole-domain import and cases where the stored switch and the displayed icon diverged. [Tuck research](https://github.com/beaugunderson/tuck/blob/main/CLAUDE.md) · [Apple’s app data access notes](https://support.apple.com/en-us/149699)

BarKit uses an open panel and a bookmark to restore access to the selected folder. In local testing, selecting the preference file was sufficient for reading. The write through CFPreferences required the enclosing Control Center Preferences folder. On a test domain, using `CFPreferencesSetValue` and `CFPreferencesSynchronize` changed the requested key and preserved an unrelated key. [Apple’s documentation on user-selected files and bookmarks](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)

Within `trackedApplications`, BarKit updates only `isAllowed` on an existing, uniquely identified third-party record. Unknown records and additional fields are kept. Before writing, BarKit checks that the observed value and the preference snapshot are still current. Afterward, it attempts to read back the saved value. Reads, rule changes and recovery use this path without opening System Settings. Optional position observations use existing Accessibility access.

The format and how MenuBarAgent picks up changes are undocumented. In a live test with System Settings closed, BarKit confirmed both switch values in the file. A neighboring system icon moved 158 points when the test app was hidden and returned when the app was shown again.

## Stored values and the visible menu bar

In one observed stale session, the stored switches for OneDrive and Only Switch were off while their menu bar icons remained visible. The user’s `cfprefsd` process was newer than MenuBarAgent. After the affected menu bar process restarted, macOS applied the saved switches. Process order is a clue for that failure mode. It does not establish that a different session is healthy or stale. BarKit can try recovery once per affected agent instance. The Diagnostics button provides an explicit reload for other mismatches.

## Limits and recovery

- macOS controls item order, display behavior and overflow. An app can also decide whether to create its own menu bar item. One BarKit rule covers all items associated with that app.
- Accessibility frames can be stale or calculated differently when an app’s visibility switch is off. In the settings list, the macOS status is derived from the saved switch. Icons and rule previews are illustrations of the configuration.
- An ungraceful exit or direct uninstall can leave changed macOS switches in place. BarKit keeps the original values in a local journal. Use **Diagnostics → Restore Switches…** before uninstalling, or recover the journal on a suitable relaunch.
- The historical Accessibility prototype was tested live in English. Its German, French, Italian and Spanish labels were derived from Apple’s local localization data. The shipping preferences backend does not depend on those checkbox labels.
