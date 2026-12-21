# Changelog

## 0.2.2

### English

- BarKit now requires a matching SHA-256 checksum before preparing an update.
- The download is built for Apple silicon, which macOS 27 requires.

### Deutsch

- BarKit prüft vor der Vorbereitung eines Updates die zum DMG gehörende SHA-256-Prüfsumme.
- Der Download ist für Macs mit Apple-Chip ausgelegt, wie es macOS 27 voraussetzt.

## 0.2.1

### English

- **Menu Bar settings** keep the grouped view ready between tab switches and refresh the app list in the background.
- **Software Update** displays formatted notes for the installed version and for available updates.
- **BarKit Login** checks the installed app's path after updates. Reopening BarKit brings forward the running instance.

### Deutsch

- Die **Menüleisten-Einstellungen** behalten die gruppierte Ansicht beim Tabwechsel bei und aktualisieren die App-Liste im Hintergrund.
- **Softwareaktualisierung** zeigt formatierte Hinweise zur installierten Version und zu verfügbaren Updates.
- **BarKit Login** prüft den Pfad der installierten App nach Updates. Beim erneuten Öffnen übernimmt die laufende Instanz.

## 0.2.0 — 2026-12-18

### English

- Automatic updates from GitHub Releases with release notes in English and German.
- New update window with one-click **Install and Relaunch**; ready updates install when BarKit quits.
- SHA-256 checksum and code signature checks before an update is installed.
- Settings and the login start setting survive updates. The login start now uses a LaunchAgent, so it stays valid after ad-hoc signed updates.
- Streamlined Diagnostics with only useful options for everyday use.
- New **Report a Problem…** button that opens a GitHub issue with version, macOS version and Mac type filled in.
- The update window comes to the front when a new version is ready.

### Deutsch

- Automatische Updates über GitHub Releases mit Versionshinweisen auf Deutsch und Englisch.
- Neues Update-Fenster mit **Installieren und neu starten** per Klick; vorbereitete Updates werden beim Beenden von BarKit installiert.
- SHA-256-Prüfsumme und Signaturprüfung vor der Installation eines Updates.
- Einstellungen und der Anmeldestart bleiben nach Updates erhalten. Der Anmeldestart nutzt jetzt einen LaunchAgent und bleibt deshalb nach ad-hoc signierten Updates gültig.
- Aufgeräumte Diagnose mit nur noch nützlichen Optionen für den Alltag.
- Neuer Button **Fehler melden …**, der ein GitHub-Issue mit Version, macOS-Version und Mac-Typ vorausgefüllt öffnet.
- Das Update-Fenster erscheint im Vordergrund, sobald eine neue Version bereit ist.

## 0.1.3

Installer wordmark polish, onboarding improvements and universal DMG packaging.

## 0.1.0 – 0.1.2

Initial BarKit releases with menu bar visibility rules, shortcuts, auto hide, onboarding and local recovery.
