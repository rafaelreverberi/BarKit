# BarKit

<img src="BarKit/Assets.xcassets/BrandMark.imageset/BarKit.png" width="96" alt="BarKit App-Icon">

**Deine Menüleiste, deine Regeln.** BarKit verwaltet die Sichtbarkeit von Drittanbieter-Apps in der macOS-Menüleiste. Die App ist nativ in Swift, SwiftUI und AppKit gebaut und läuft lokal auf deinem Mac.

## Funktionen

- Pro App wählen, ob ihre Symbole immer sichtbar, ausblendbar oder immer ausgeblendet sind.
- Ausblendbare Apps per Tastenkombination oder über ein optionales Menüleistenelement umschalten.
- Bei einem Fensterwechsel oder nach einem Timer automatisch ausblenden.
- Apps durchsuchen, den aktuellen macOS-Schalter prüfen und gespeicherte Einstellungen wiederherstellen.
- Mit einer interaktiven Einführung starten und zwischen den Einstellungsbereichen über eine native Liquid-Glass-Leiste wechseln.

## DMG installieren

Lade das Universal-DMG aus den [GitHub Releases](https://github.com/rafaelreverberi/BarKit/releases). Der Download ist für Personen mit Zugriff auf das private Repository verfügbar. Öffne das DMG und ziehe **BarKit** in **Programme**. Der Build unterstützt Apple Silicon und Intel auf kompatiblen Macs mit macOS 27 oder neuer.

BarKit ist ad hoc signiert und hat keine Apple-Notarisierung. macOS kann beim ersten Öffnen eine Warnung anzeigen. Wenn du dich für die Freigabe entscheidest, öffne nach dem ersten Startversuch **Systemeinstellungen → Datenschutz & Sicherheit → Dennoch öffnen** und bestätige anschliessend **Öffnen**. [Apple zur Freigabe beim ersten Start](https://support.apple.com/de-ch/102445)

## Aus dem Quellcode starten

Du brauchst **macOS 27 oder neuer** und **Xcode 27 mit macOS-SDK 27**. Geprüft wurde mit macOS und Xcode 27.3. Das Xcode-Projekt und alle benötigten App-Assets sind im Repository enthalten.

```sh
git clone https://github.com/rafaelreverberi/BarKit.git
cd BarKit
./script/build_and_run.sh --verify
```

Für den Clone ist Zugriff auf dieses private Repository nötig. Das Skript baut die lokal signierte App unter `build/BarKit.app` und öffnet sie. Du kannst auch `BarKit.xcodeproj` in Xcode öffnen und das Schema **BarKit** starten. Starte jeweils nur eine laufende Kopie.

Beim ersten Start führt BarKit durch die Ordnerfreigabe. Wähle im Dialog den Ordner **Preferences** von `group.com.apple.controlcenter` und klicke auf **Ordner freigeben**. Anschliessend kannst du im Bereich **Menüleiste** pro App eine Regel festlegen. Unter **Diagnose → Einführung erneut anzeigen …** lässt sich die Einführung jederzeit wieder öffnen.

Unter **General → Language** wählst du die App-Sprache. Beim ersten Start verwendet BarKit Englisch.

## Bedienung

| Standardkürzel | Aktion |
| --- | --- |
| ⌃ Leertaste | Ausblendbare Symbole umschalten |
| ⌘Q | BarKit beenden |

Unter **Tastatur** kannst du die konfigurierbaren Kürzel ändern und Konflikte prüfen. ⌃ Leertaste kann mit dem Wechsel der macOS-Eingabequelle kollidieren.

- Unter **Allgemein → Menüleiste** wählst du **Pfeil**, **Unsichtbare Klickfläche** oder **Aus**. Ein Linksklick schaltet um. Ein Rechts- oder ⌃-Klick öffnet das BarKit-Menü.
- Unter **Allgemein → Automatisch ausblenden** wählst du **Smart**, **Timer** oder **Aus**. Smart lässt die Symbole bei der Interaktion mit der Menüleiste sichtbar und blendet sie beim Wechsel in ein anderes Fenster wieder aus.
- Über **Beim Anmelden im Hintergrund starten** kannst du BarKit ohne sichtbares Fenster starten lassen. Finder, Spotlight oder das BarKit-Menü öffnen die Einstellungen wieder.

## Lokaler Zugriff und Wiederherstellung

BarKit liest die App-Liste aus dem von dir freigegebenen Control-Center-Ordner und ändert dort die Sichtbarkeitsschalter für eindeutig zugeordnete Drittanbieter-Apps. Die Regeln, Originalwerte und Sicherungen liegen in `~/Library/Application Support/BarKit/`. Für diese Funktion braucht BarKit keine Bildschirmaufnahme.

Eine Regel gilt für alle Menüleistensymbole derselben App. macOS entscheidet über Symbolposition, Überlauf und verfügbaren Platz. Die Anbindung an die Control-Center-App-Liste hängt vom macOS-Format ab. Falls der sichtbare Zustand hinter dem gespeicherten Wert zurückbleibt, kannst du unter **Diagnose** die macOS-Menüleiste neu laden.

Vor einer Deinstallation aktiviere unter **Diagnose** den sicheren Modus, damit BarKit die gesicherten Schalter zurücksetzen kann. Prüfe, dass keine Rücksetzungen ausstehen, deaktiviere den Anmeldestart und beende die App. Beim regulären Beenden bleiben die aktuellen Sichtbarkeitsschalter bestehen.

## Entwicklung und Tests

```sh
xcodebuild -project BarKit.xcodeproj -scheme BarKit \
  -destination 'platform=macOS' -derivedDataPath build/DerivedData test
```

Die Tests verwenden ein kontrolliertes Backend und temporäre Konfigurationen. Das mitgelieferte Projekt lässt sich direkt bauen. XcodeGen brauchst du nur, wenn du nach einer Änderung an `project.yml` das Projekt mit `xcodegen generate` neu erzeugen willst.

- [Technische Recherche und bekannte Grenzen](RESEARCH.md)
- [Testprotokoll und manuelle Prüfungen](TESTING.md)

Das Release-DMG samt SHA-256-Prüfsumme wird mit `./script/package_dmg.sh` nach `build/distribution/` gebaut. Für die Erstellung werden Xcode, ImageMagick und `uv` benötigt. Das Installationsfenster verwendet den Pro-Black-Hintergrund aus dem Onboarding und einen statischen Export des mit SwiftUI Liquid Glass gerenderten Schriftzugs. Der Renderer liegt in `script/dmg_glass_wordmark.swift`, der Retina-Export in `script/dmg_assets/ProBlack.png`.
