import AppKit
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case menu = "Menüleiste", general = "Allgemein", keyboard = "Tastatur", diagnostics = "Diagnose"
        var id: Self { self }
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
                            Text("Ordnerzugriff einrichten").font(.headline)
                            Text("Gib den Control-Center-Ordner frei, damit BarKit die App-Schalter verwalten kann.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("Einrichten …", action: controller.showAccessGuide)
                            .buttonStyle(.glassProminent)
                            .fixedSize()
                    }
                    .padding(.vertical, 5)
                }
            }

            Section("Sichtbarkeit") {
                HStack {
                    Image(systemName: session.suspended ? "pause.circle" : (session.revealed ? "eye" : "eye.slash"))
                        .font(.title2)
                        .frame(width: 32)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.suspended ? "Verwaltung pausiert" : (session.revealed ? "Ausblendbare Apps zugelassen" : "Ausblendbare Apps deaktiviert"))
                            .font(.headline)
                        Text(engine.hint).font(.callout).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    if engine.busy { ProgressView().controlSize(.small).accessibilityLabel("Lädt") }
                    Button(session.suspended ? "Fortsetzen" : (session.revealed ? "Ausblenden" : "Einblenden")) {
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
                         ? "Hier erscheinen die Menüleisten-Apps, die macOS eindeutig zuordnen kann."
                         : "Nach der Ordnerfreigabe lädt BarKit die App-Liste von macOS.")
                        .foregroundStyle(.secondary)
                }
                if !engine.apps.isEmpty && visibleApps.isEmpty && unavailableRules.isEmpty {
                    Text("Keine passende App gefunden.").foregroundStyle(.secondary)
                }
                ForEach(visibleApps) { item in
                    appRow(item)
                }
                ForEach(unavailableRules) { item in
                    HStack {
                        Label(item.name, systemImage: "app.dashed")
                        Spacer()
                        Text("App oder Schalter nicht verfügbar").foregroundStyle(.secondary)
                        Button("Regel entfernen") { engine.stopManaging(item.id) }
                    }
                }
            } header: {
                HStack {
                    Text("Apps mit Menüleistensteuerung")
                    Spacer()
                    if !engine.apps.isEmpty {
                        TextField("Apps suchen", text: $appSearch, prompt: Text("Apps suchen"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 144)
                            .accessibilityLabel("Menüleisten-Apps suchen")
                    }
                    Button("Liste laden", systemImage: "arrow.clockwise") { engine.refresh() }
                        .labelStyle(.iconOnly)
                        .help("Liste laden")
                        .disabled(!engine.trusted || engine.busy)
                }
            } footer: {
                Text(engine.systemStatusCurrent || engine.apps.isEmpty
                     ? "Der Status zeigt den macOS-Schalter. Eine BarKit-Regel gilt für alle Symbole derselben App."
                     : "Die Liste zeigt die zuletzt gelesenen Werte. Prüfe den Zugriff und lade die Liste erneut.")
            }

            Section {
                Button("Standardanordnung wiederherstellen…") { confirmingReset = true }
                    .disabled(prefs.items.isEmpty && engine.configuration.journal.isEmpty)
            } footer: {
                Text("Setzt die von BarKit geänderten Sichtbarkeitsschalter zurück und entfernt die Regeln. Die Reihenfolge wird von macOS gespeichert.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("BarKit-Regeln zurücksetzen?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Regeln zurücksetzen", role: .destructive) { engine.recover(reset: true) }
        } message: {
            Text("BarKit stellt die zuvor gesicherten macOS-Schalter wieder her.")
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
        .accessibilityLabel("Vorschau der Regeln")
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
        let status = item.allowed ? "Aktiviert" : "Deaktiviert"
        let systemStatus = engine.systemStatusCurrent ? status : "\(status), zuletzt gelesen"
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
                    Button("BarKit-Regel entfernen") { engine.stopManaging(item.id) }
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
            .accessibilityLabel("Sichtbarkeit für \(item.name)")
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
            Section("Start") {
                Toggle("Beim Anmelden im Hintergrund starten", isOn: Binding(
                    get: { controller.loginStatus == .enabled || controller.loginStatus == .requiresApproval },
                    set: controller.setLogin))
                if controller.loginStatus == .requiresApproval {
                    Button("In den Systemeinstellungen bestätigen") { controller.setLogin(true) }
                }
                Toggle("Sichtbarkeitszustand nach Neustart wiederherstellen", isOn: binding(\.resumeVisibility))
            }
            Section {
                Picker("BarKit in der Menüleiste", selection: Binding(
                    get: { prefs.menuItemStyle },
                    set: { style in engine.updatePreferences { $0.menuItemStyle = style } }
                )) {
                    ForEach(MenuItemStyle.allCases) { style in Text(style.rawValue).tag(style) }
                }
            } header: {
                Text("Menüleiste")
            } footer: {
                Text("Linksklick blendet die ausblendbaren Apps ein oder aus. Rechtsklick öffnet das BarKit-Menü. Die unsichtbare Fläche behält ihren Platz und bleibt anklickbar.")
            }
            Section("Darstellung") {
                Toggle("Dock-Symbol anzeigen", isOn: binding(\.showDock))
                Toggle("Animationen in BarKit aktivieren", isOn: binding(\.animations))
            }
            Section {
                Picker("Automatisch ausblenden", selection: binding(\.autoHideMode)) {
                    ForEach(AutoHideMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                if prefs.autoHideMode == .timer {
                    Stepper("Nach \(prefs.delay) Sekunden", value: binding(\.delay), in: 3...120)
                }
            } header: {
                Text("Ausblendbare Apps")
            } footer: {
                Text("Smart blendet beim Wechsel zu einem anderen Fenster aus. Die Menüleiste und ihre Menüs bleiben bedienbar. Timer blendet nach der eingestellten Zeit aus.")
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
                            Button(recording == action ? "Taste drücken …" : (prefs.shortcuts[action] ?? action.standard).title) {
                                record(action)
                            }
                            .font(.body.monospacedDigit())
                            .accessibilityLabel("Tastenkombination für \(action.title)")
                            .accessibilityValue((prefs.shortcuts[action] ?? action.standard).title)
                        }
                        if let failure = controller.hotkeys.failures[action] {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                LabeledContent(ShortcutAction.quit.title, value: ShortcutAction.quit.standard.title)
                if let failure = controller.hotkeys.failures[.quit] {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption)
                }
            } header: {
                Text("Globale Tastenkombinationen")
            } footer: {
                Text("Wähle eine Kombination mit ⌃, ⌥ oder ⌘. Escape bricht die Aufnahme ab.")
            }
            Section {
                Button("Standardbelegung wiederherstellen") {
                    cancelRecording()
                    engine.updatePreferences { $0.shortcuts = Preferences().shortcuts }
                    controller.updateShortcuts()
                }
                Button("Belegung erneut prüfen", action: controller.updateShortcuts)
                Text(engine.hint).font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }

    private var diagnosticsPage: some View {
        Form {
            Section("Einführung") {
                Button("Einführung erneut anzeigen …", systemImage: "arrow.counterclockwise",
                       action: controller.showTour)
            }
            Section("Systemintegration") {
                LabeledContent("Modus", value: "Direktzugriff auf Control Center")
                LabeledContent("System", value: ProcessInfo.processInfo.operatingSystemVersionString)
                LabeledContent("Zugriff", value: engine.trusted ? "Freigegeben" : "Freigabe erforderlich")
                Button("Ordnerzugriff einrichten …", action: controller.showAccessGuide)
                Button("Ordnerzugriff prüfen", action: controller.checkAccess)
                Button("macOS-Menüleiste neu laden", action: engine.reloadMenuBar)
                    .disabled(engine.busy)
                    .help("macOS baut die Menüleiste kurz neu auf und liest die gespeicherten App-Schalter ein.")
                LabeledContent("Bildschirmaufnahme", value: "Nicht benötigt")
                LabeledContent("Eindeutig erkannte App-Schalter", value: engine.apps.count.formatted())
                LabeledContent("Erkannte Symbolpositionen", value: engine.apps.flatMap(\.positions).count.formatted())
                LabeledContent("Bildschirme", value: NSScreen.screens.count.formatted())
                if let ms = engine.lastOperation {
                    LabeledContent("Letzter Vorgang", value: "\(ms.formatted(.number.precision(.fractionLength(0)))) ms")
                }
                Text("Kamera- und Mikrofonanzeigen, Kontrollzentrum und andere Systemobjekte bleiben in der Zuständigkeit von macOS.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Wiederherstellung") {
                LabeledContent("Ausstehende Rücksetzungen", value: engine.configuration.journal.count.formatted())
                ForEach(engine.configuration.journal.keys.sorted(), id: \.self) { id in
                    if let entry = engine.configuration.journal[id] {
                        LabeledContent(entry.name, value: entry.original ? "Wieder zulassen" : "Wieder deaktivieren")
                    }
                }
                Button("Sicheren Modus aktivieren und Schalter zurücksetzen") { engine.recover() }
                Button("BarKit beenden") { NSApp.terminate(nil) }
            }
            Section("Lokales Protokoll") {
                if engine.messages.isEmpty { Text("Keine Meldungen").foregroundStyle(.secondary) }
                ForEach(Array(engine.messages.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced()).textSelection(.enabled)
                }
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
