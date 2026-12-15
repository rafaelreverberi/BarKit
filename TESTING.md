# Testprotokoll

15. Dezember 2026 · Apple Silicon · macOS 27.3 (26C62) · Xcode 27.3 (27C47) · macOS-SDK 27.3

## Automatisierte Tests

`xcodebuild -project BarKit.xcodeproj -scheme BarKit -destination 'platform=macOS' -derivedDataPath build/DerivedData test` · **23 Tests bestanden.**

| Bereich | Geprüft |
| --- | --- |
| Sichtbarkeit | Drei Regeln, schneller Wechsel, Übernahme alter Timer-Einstellungen und Smart-Modus bis zum Fokuswechsel |
| Deinstallierte Apps | Regeln für fehlende Apps bleiben gespeichert. Sie blockieren keine verfügbaren Regeln, den Smart-Modus oder das Fortsetzen nach einer Wiederherstellung. |
| Live-Menüleiste | Die bekannte veraltete Prozessreihenfolge wird erkannt. Das Anwenden bereits gespeicherter Regeln löst die Prüfung aus, ein reiner Lesescan führt sie nicht aus. |
| Statusabgleich | Externe Änderungen ändern die Anzeige ohne Schreibzugriff oder Regeländerung. Bei fehlendem Zugriff bleibt der letzte gelesene Wert erhalten. |
| Persistenz | JSON-Roundtrip, Sicherung, inkompatible Version, Wiederherstellung nach unterbrochener Änderung |
| Reguläres Beenden | Die Engine beendet ausstehende Änderungen. Ein ausgeblendeter Schalter und sein Wiederherstellungseintrag bleiben beim Beenden und nach dem Neustart erhalten. |
| Menüleiste und Tastatur | Alte Einstellung für das App-Symbol wird als Pfeil gelesen, unsichtbarer und deaktivierter Modus bleiben unterscheidbar. Das Einstellungs-Kürzel ist nicht registrierbar. ⌃Q ist fest belegt. |
| Control-Center-Daten | Nur eindeutige, gültige Einträge werden geändert. Fremde Zeilen und zusätzliche Felder bleiben erhalten. Apples System-Apps und Systempfade sind ausgeschlossen. |

Die Engine-Tests verwenden ein kontrolliertes Backend und temporäre Konfigurationsdateien.

## Lokale Integration

- `./script/build_and_run.sh --verify` baute und startete `build/BarKit.app`.
- Linksklick auf den Pfeil schaltete bei geschlossenem Fenster um. Rechtsklick zeigte im aktualisierten Build **Open Settings** und **Quit**. **Open Settings** öffnete das Fenster. Die Klickaktionen nutzen auch bei unsichtbarer Klickfläche dasselbe Menüleistenobjekt. **Aus** entfernte das Menüleistenobjekt.
- Die Live-Probe blendete die Apps bei geschlossenem Fenster über den Pfeil ein und beobachtete die anschliessende automatische Ausblendung mit konfiguriertem 10-Sekunden-Intervall.
- Smart liess die Apps bei geöffnetem Menü länger als die eingestellte Timer-Dauer von fünf Sekunden sichtbar. Der anschliessende App-Wechsel blendete sie wieder aus. Ein Klick ins bereits aktive Vorschau-Fenster liess die Symbole zunächst sichtbar. Nach einem Menüleisten-Kontakt blendete der nächste Klick in dieses Fenster die Symbole wieder aus.
- Eine Test-App mit gespeicherter Regel wurde aus dem Installationsordner entfernt. Ihre Regel erschien als nicht verfügbar. **Fortsetzen** wendete die Regel einer weiterhin installierten App an, obwohl ein Wiederherstellungseintrag einer fehlenden App bestehen blieb. Die Testregel wurde anschliessend entfernt.
- Bei einem realen Ausfall waren OneDrive und Only Switch als deaktiviert gespeichert, ihre Symbole standen aber noch in der Leiste. Nach dem Neustart des Menüleistenprozesses übernahm macOS die gespeicherten Werte. Der Diagnoseknopf löste anschliessend erfolgreich einen gezielten Neustart aus. Zwei normale Hotkey-Wechsel wurden im neuen Build bestätigt, ohne den gesunden Menüleistenprozess erneut zu starten.
- Das bisherige Einstellungs-Kürzel ⌥ ⇧ Leertaste öffnete von Finder aus kein BarKit-Fenster. Das erneute Öffnen der App brachte das Einstellungsfenster zurück.
- ⌃Q beendete BarKit im Hintergrund. Die bestätigten ausgeschalteten Schalter und die Einträge zur Wiederherstellung waren weiterhin gespeichert. Die Systemeinstellungen wurden nicht gestartet.
- Ein Start mit `--background` öffnete kein Fenster. Bei erneutem Öffnen der App war das Fenster wieder verfügbar. Ein tatsächliches Ab- und Anmelden wurde für diese Änderung nicht durchgeführt.

## Direktzugriff

Der zuvor auf diesem Mac erteilte Zugriff auf den Control-Center-Preferences-Ordner wurde vom neuen Release erkannt. Die früheren Live-Messungen zum Direktzugriff bestätigten das Ausblenden und Einblenden nach ungefähr 126 und 101 Millisekunden bei geschlossenem BarKit-Fenster und vollständig beendeten Systemeinstellungen. Die Werte messen den bestätigten Speicherzustand.

## Offene manuelle Prüfungen

- Anmeldeobjekt aus einer dauerhaft installierten App aktivieren und den Start nach tatsächlicher Ab- und Anmeldung oder einem Neustart prüfen.
- Mac schlafen legen und aufwecken. Externes Display mit anderer Breite anschliessen und entfernen, verschiedene Spaces und Vollbildfenster prüfen.
- Den Release-Prozess bei geändertem Schalter gewaltsam beenden und den Wiederherstellungspfad bei entzogener Ordnerfreigabe testen.
