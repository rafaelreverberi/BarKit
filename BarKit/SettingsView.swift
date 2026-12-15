import AppKit
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case menu, general, keyboard, diagnostics
        var id: Self { self }
        var title: String {
            switch self {
            case .menu: tr("Menu Bar", "Menüleiste")
            case .general: tr("General", "Allgemein")
            case .keyboard: tr("Keyboard", "Tastatur")
            case .diagnostics: tr("Diagnostics", "Diagnose")
            }
        }
        var symbol: String {
            switch self {
            case .menu: "menubar.rectangle"
            case .general: "gearshape"
            case .keyboard: "keyboard"
            case .diagnostics: "stethoscope"
            }
        }
    }

    let controller: AppController
    private var page: Page { controller.settingsPage }
    @State private var appSearch = ""
    @State private var recording: ShortcutAction?
    @State private var eventMonitor: Any?
    @State private var confirmingReset = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var engine: MenuBarEngine { controller.engine }
    private var prefs: Preferences { engine.configuration.preferences }
    private var session: SessionState { engine.configuration.session }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case .menu: menuPage
                case .general: generalPage
                case .keyboard: keyboardPage
                case .diagnostics: diagnosticsPage
                }
            }
            .id(page)
            .frame(maxWidth: 690, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
            .transition(.opacity)
        }
        .animation(prefs.animations && !reduceMotion ? .easeInOut(duration: 0.18) : nil, value: page)
        .task(id: page) {
            guard page == .menu else { return }
            while !Task.isCancelled {
                if controller.isSettingsWindowVisible && controller.tourPage == nil { engine.refreshSystemStatus() }
                do { try await Task.sleep(for: .seconds(2), tolerance: .milliseconds(250)) }
                catch { return }
            }
        }
        .onChange(of: page) { _, _ in cancelRecording() }
        .onChange(of: controller.tourPage) { _, _ in cancelRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in cancelRecording() }
        .onDisappear { cancelRecording() }
    }

    private var menuPage: some View {
        Form {
            if !engine.trusted {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "folder.badge.gearshape")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Set Up Folder Access", "Ordnerzugriff einrichten")).font(.headline)
                            Text(tr("Grant access to the Control Center folder so BarKit can manage your app switches.", "Gib den Control-Center-Ordner frei, damit BarKit die App-Schalter verwalten kann."))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(tr("Set Up…", "Einrichten …"), action: controller.showAccessGuide)
                            .buttonStyle(.glassProminent)
                            .fixedSize()
                    }
                    .padding(.vertical, 5)
                }
            }

            Section(tr("Visibility", "Sichtbarkeit")) {
                HStack {
                    Image(systemName: session.suspended ? "pause.circle" : (session.revealed ? "eye" : "eye.slash"))
                        .font(.title2)
                        .frame(width: 32)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.suspended ? tr("Management paused", "Verwaltung pausiert") : (session.revealed ? tr("Hideable apps allowed", "Ausblendbare Apps zugelassen") : tr("Hideable apps hidden", "Ausblendbare Apps deaktiviert")))
                            .font(.headline)
                        Text(engine.hint).font(.callout).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    if engine.busy { ProgressView().controlSize(.small).accessibilityLabel(tr("Loading", "Lädt")) }
                    Button(session.suspended ? tr("Resume", "Fortsetzen") : (session.revealed ? tr("Hide", "Ausblenden") : tr("Show", "Einblenden"))) {
                        if session.suspended { engine.resume() } else { engine.toggle() }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!engine.trusted || !engine.storageReady || prefs.items.isEmpty)
                }
                if !prefs.items.isEmpty { preview }
            }

            Section {
                if engine.apps.isEmpty {
                    Text(engine.trusted
                         ? tr("Menu bar apps that macOS can identify appear here.", "Hier erscheinen die Menüleisten-Apps, die macOS eindeutig zuordnen kann.")
                         : tr("BarKit loads the app list from macOS after you grant folder access.", "Nach der Ordnerfreigabe lädt BarKit die App-Liste von macOS."))
                        .foregroundStyle(.secondary)
                }
                if !engine.apps.isEmpty && visibleApps.isEmpty && unavailableRules.isEmpty {
                    Text(tr("No matching apps.", "Keine passende App gefunden.")).foregroundStyle(.secondary)
                }
                ForEach(visibleApps) { item in
                    appRow(item)
                }
                ForEach(unavailableRules) { item in
                    HStack {
                        Label(item.name, systemImage: "app.dashed")
                        Spacer()
                        Text(tr("App or switch unavailable", "App oder Schalter nicht verfügbar")).foregroundStyle(.secondary)
                        Button(tr("Remove Rule", "Regel entfernen")) { engine.stopManaging(item.id) }
                    }
                }
            } header: {
                HStack {
                    Text(tr("Manageable Menu Bar Apps", "Apps mit Menüleistensteuerung"))
                    Spacer()
                    if !engine.apps.isEmpty {
                        TextField(tr("Search Apps", "Apps suchen"), text: $appSearch, prompt: Text(tr("Search Apps", "Apps suchen")))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 144)
                            .accessibilityLabel(tr("Search menu bar apps", "Menüleisten-Apps suchen"))
                    }
                    Button(tr("Reload App List", "Liste laden"), systemImage: "arrow.clockwise") { engine.refresh() }
                        .labelStyle(.iconOnly)
                        .help(tr("Reload App List", "Liste laden"))
                        .disabled(!engine.trusted || engine.busy)
                }
            } footer: {
                Text(engine.systemStatusCurrent || engine.apps.isEmpty
                     ? tr("The status reflects the macOS switch. A BarKit rule applies to all icons from the same app.", "Der Status zeigt den macOS-Schalter. Eine BarKit-Regel gilt für alle Symbole derselben App.")
                     : tr("The list shows the last known values. Check folder access and reload the list.", "Die Liste zeigt die zuletzt gelesenen Werte. Prüfe den Zugriff und lade die Liste erneut."))
            }

            Section {
                Button(tr("Restore Default Visibility…", "Standardanordnung wiederherstellen…")) { confirmingReset = true }
                    .disabled(prefs.items.isEmpty && engine.configuration.journal.isEmpty)
            } footer: {
                Text(tr("Restores the visibility switches changed by BarKit and removes its rules. macOS stores the icon order.", "Setzt die von BarKit geänderten Sichtbarkeitsschalter zurück und entfernt die Regeln. Die Reihenfolge wird von macOS gespeichert."))
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(tr("Reset BarKit rules?", "BarKit-Regeln zurücksetzen?"), isPresented: $confirmingReset, titleVisibility: .visible) {
            Button(tr("Reset Rules", "Regeln zurücksetzen"), role: .destructive) { engine.recover(reset: true) }
        } message: {
            Text(tr("BarKit restores the previously saved macOS switches.", "BarKit stellt die zuvor gesicherten macOS-Schalter wieder her."))
        }
    }

    private func matchesAppSearch(_ name: String) -> Bool {
        let query = appSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || name.localizedStandardContains(query)
    }

    private var visibleApps: [MenuBarApp] {
        engine.apps
            .filter { matchesAppSearch($0.name) }
            .sorted(using: KeyPathComparator(\.name, comparator: .localizedStandard))
    }

    private var unavailableRules: [ManagedItem] {
        let available = Set(engine.apps.map(\.id))
        return prefs.items.filter { !available.contains($0.id) && matchesAppSearch($0.name) }
    }

    private var preview: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) { previewGroups }
            VStack(alignment: .leading, spacing: 10) { previewGroups }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Rule preview", "Vorschau der Regeln"))
    }

    @ViewBuilder private var previewGroups: some View {
        ForEach(Visibility.allCases) { category in
            let items = prefs.items.filter { $0.visibility == category }
            VStack(alignment: .leading, spacing: 7) {
                Text(category.title).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if items.isEmpty {
                        Text("–").foregroundStyle(.tertiary)
                    }
                    ForEach(items.prefix(4)) { item in
                        if let matched = engine.apps.first(where: { $0.id == item.id }) {
                            icon(matched.url, size: 20).help(item.name).accessibilityLabel(item.name)
                        } else {
                            Image(systemName: "app.dashed").help(item.name).accessibilityLabel(item.name)
                        }
                    }
                    if items.count > 4 { Text("+\(items.count - 4)").font(.caption.monospacedDigit()) }
                }
                .opacity(category.allowsDisplay(revealed: session.revealed) || session.suspended ? 1 : 0.45)
            }
            .frame(minWidth: 108, alignment: .leading)
        }
    }

    private func appRow(_ item: MenuBarApp) -> some View {
        let rule = prefs.items.first { $0.id == item.id }?.visibility
        let category = rule ?? (item.allowed ? .always : .hidden)
        let status = item.allowed ? tr("Enabled", "Aktiviert") : tr("Disabled", "Deaktiviert")
        let systemStatus = engine.systemStatusCurrent ? status : tr("\(status), last known", "\(status), zuletzt gelesen")
        return HStack {
            icon(item.url, size: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                Label("macOS: \(systemStatus)", systemImage: item.allowed ? "checkmark.circle" : "minus.circle")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            Spacer()
            Menu {
                if rule != nil {
                    Button(tr("Remove BarKit Rule", "BarKit-Regel entfernen")) { engine.stopManaging(item.id) }
                    Divider()
                }
                ForEach(Visibility.allCases) { visibility in
                    Button {
                        engine.setRule(visibility, for: item)
                    } label: {
                        if visibility == rule { Label(visibility.title, systemImage: "checkmark") }
                        else { Text(visibility.title) }
                    }
                }
            } label: {
                Text(category.title)
                    .frame(minWidth: 136, alignment: .trailing)
            }
            .fixedSize()
            .disabled(!engine.trusted || !engine.storageReady)
            .accessibilityLabel(tr("Visibility for \(item.name)", "Sichtbarkeit für \(item.name)"))
            .accessibilityValue("\(category.title), macOS: \(systemStatus)")
        }
        .padding(.vertical, 2)
    }

    private func icon(_ url: URL, size: CGFloat) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size)
    }

    private var generalPage: some View {
        Form {
            Section(tr("Language", "Sprache")) {
                Picker(tr("App language", "App-Sprache"), selection: Binding(
                    get: { controller.language }, set: controller.setLanguage
                )) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
            }
            Section(tr("Startup", "Start")) {
                Toggle(tr("Start in the background at login", "Beim Anmelden im Hintergrund starten"), isOn: Binding(
                    get: { controller.loginStatus == .enabled || controller.loginStatus == .requiresApproval },
                    set: controller.setLogin))
                if controller.loginStatus == .requiresApproval {
                    Button(tr("Confirm in System Settings", "In den Systemeinstellungen bestätigen")) { controller.setLogin(true) }
                }
                Toggle(tr("Restore visibility after restarting", "Sichtbarkeitszustand nach Neustart wiederherstellen"), isOn: binding(\.resumeVisibility))
            }
            Section {
                Picker(tr("BarKit in the menu bar", "BarKit in der Menüleiste"), selection: Binding(
                    get: { prefs.menuItemStyle },
                    set: { style in engine.updatePreferences { $0.menuItemStyle = style } }
                )) {
                    ForEach(MenuItemStyle.allCases) { style in Text(style.title).tag(style) }
                }
            } header: {
                Text(tr("Menu Bar", "Menüleiste"))
            } footer: {
                Text(tr("Click to show or hide apps. Right-click to open the BarKit menu. The invisible click area keeps its place and remains clickable.", "Linksklick blendet die ausblendbaren Apps ein oder aus. Rechtsklick öffnet das BarKit-Menü. Die unsichtbare Fläche behält ihren Platz und bleibt anklickbar."))
            }
            Section(tr("Appearance", "Darstellung")) {
                Toggle(tr("Show Dock icon", "Dock-Symbol anzeigen"), isOn: binding(\.showDock))
                Toggle(tr("Enable animations in BarKit", "Animationen in BarKit aktivieren"), isOn: binding(\.animations))
            }
            Section {
                Picker(tr("Automatically hide", "Automatisch ausblenden"), selection: binding(\.autoHideMode)) {
                    ForEach(AutoHideMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                if prefs.autoHideMode == .timer {
                    Stepper(tr("After \(prefs.delay) seconds", "Nach \(prefs.delay) Sekunden"), value: binding(\.delay), in: 3...120)
                }
            } header: {
                Text(tr("Hideable Apps", "Ausblendbare Apps"))
            } footer: {
                Text(tr("Smart hides icons when you switch windows. The menu bar and its menus remain usable. Timer hides icons after the selected delay.", "Smart blendet beim Wechsel zu einem anderen Fenster aus. Die Menüleiste und ihre Menüs bleiben bedienbar. Timer blendet nach der eingestellten Zeit aus."))
            }
        }.formStyle(.grouped)
    }

    private var keyboardPage: some View {
        Form {
            Section {
                ForEach(ShortcutAction.configurable) { action in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(action.title)
                            Spacer()
                            Button(recording == action ? tr("Press a Key…", "Taste drücken …") : (prefs.shortcuts[action] ?? action.standard).title) {
                                record(action)
                            }
                            .font(.body.monospacedDigit())
                            .accessibilityLabel(tr("Shortcut for \(action.title)", "Tastenkombination für \(action.title)"))
                            .accessibilityValue((prefs.shortcuts[action] ?? action.standard).title)
                        }
                        if let failure = controller.hotkeys.failures[action] {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                LabeledContent(ShortcutAction.quit.title, value: ShortcutAction.quit.standard.title)

            } header: {
                Text(tr("Keyboard Shortcuts", "Globale Tastenkombinationen"))
            } footer: {
                Text(tr("Choose a combination with Control, Option or Command. Press Escape to cancel recording.", "Wähle eine Kombination mit ⌃, ⌥ oder ⌘. Escape bricht die Aufnahme ab."))
            }
            Section {
                Button(tr("Restore Default Shortcut", "Standardbelegung wiederherstellen")) {
                    cancelRecording()
                    engine.updatePreferences { $0.shortcuts = Preferences().shortcuts }
                    controller.updateShortcuts()
                }
                Button(tr("Check Shortcut Again", "Belegung erneut prüfen"), action: controller.updateShortcuts)
                Text(engine.hint).font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }

    private var diagnosticsPage: some View {
        Form {
            Section(tr("System Integration", "Systemintegration")) {
                LabeledContent(tr("Mode", "Modus"), value: tr("Direct Control Center access", "Direktzugriff auf Control Center"))
                LabeledContent("System", value: ProcessInfo.processInfo.operatingSystemVersionString)
                LabeledContent(tr("Access", "Zugriff"), value: engine.trusted ? tr("Granted", "Freigegeben") : tr("Permission required", "Freigabe erforderlich"))
                Button(tr("Set Up Folder Access…", "Ordnerzugriff einrichten …"), action: controller.showAccessGuide)
                Button(tr("Check Folder Access", "Ordnerzugriff prüfen"), action: controller.checkAccess)
                Button(tr("Reload macOS Menu Bar", "macOS-Menüleiste neu laden"), action: engine.reloadMenuBar)
                    .disabled(engine.busy)
                    .help(tr("macOS briefly rebuilds the menu bar and reads the saved app switches.", "macOS baut die Menüleiste kurz neu auf und liest die gespeicherten App-Schalter ein."))
                LabeledContent(tr("Screen Recording", "Bildschirmaufnahme"), value: tr("Not required", "Nicht benötigt"))
                LabeledContent(tr("Matched app switches", "Eindeutig erkannte App-Schalter"), value: engine.apps.count.formatted())
                LabeledContent(tr("Detected icon positions", "Erkannte Symbolpositionen"), value: engine.apps.flatMap(\.positions).count.formatted())
                LabeledContent(tr("Displays", "Bildschirme"), value: NSScreen.screens.count.formatted())
                if let ms = engine.lastOperation {
                    LabeledContent(tr("Last operation", "Letzter Vorgang"), value: "\(ms.formatted(.number.precision(.fractionLength(0)))) ms")
                }
                Text(tr("macOS manages camera and microphone indicators, Control Center and other system items.", "Kamera- und Mikrofonanzeigen, Kontrollzentrum und andere Systemobjekte bleiben in der Zuständigkeit von macOS."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section(tr("Recovery", "Wiederherstellung")) {
                LabeledContent(tr("Pending restores", "Ausstehende Rücksetzungen"), value: engine.configuration.journal.count.formatted())
                ForEach(engine.configuration.journal.keys.sorted(), id: \.self) { id in
                    if let entry = engine.configuration.journal[id] {
                        LabeledContent(entry.name, value: entry.original ? tr("Allow again", "Wieder zulassen") : tr("Disable again", "Wieder deaktivieren"))
                    }
                }
                Button(tr("Enter Safe Mode and Restore Switches", "Sicheren Modus aktivieren und Schalter zurücksetzen")) { engine.recover() }
                Button(tr("Quit BarKit", "BarKit beenden")) { NSApp.terminate(nil) }
            }
            Section(tr("Local Log", "Lokales Protokoll")) {
                if engine.messages.isEmpty { Text(tr("No messages", "Keine Meldungen")).foregroundStyle(.secondary) }
                ForEach(Array(engine.messages.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            Section(tr("Introduction", "Einführung")) {
                Button(tr("Show Introduction Again…", "Einführung erneut anzeigen …"), systemImage: "arrow.counterclockwise",
                       action: controller.showTour)
            }
        }.formStyle(.grouped)
    }

    private func binding<Value>(_ path: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(get: { prefs[keyPath: path] }, set: { newValue in engine.updatePreferences { $0[keyPath: path] = newValue } })
    }

    private func record(_ action: ShortcutAction) {
        cancelRecording()
        recording = action
        controller.hotkeys.beginRecording()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { cancelRecording(); return nil }
            if let shortcut = HotkeyManager.shortcut(for: event) {
                removeMonitor()
                controller.setShortcut(shortcut, action: action)
            }
            return nil
        }
    }

    private func removeMonitor() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        recording = nil
    }

    private func cancelRecording() {
        guard recording != nil else { return }
        removeMonitor()
        controller.hotkeys.endRecording(prefs.shortcuts)
    }
}
