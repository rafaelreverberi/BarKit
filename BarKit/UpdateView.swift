import AppKit
import SwiftUI

@MainActor
final class UpdateWindowController: NSWindowController {
    private let updater: AppUpdater
    private var displayedLanguage = AppLanguage.current

    init(updater: AppUpdater) {
        self.updater = updater
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 470),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = tr("Software Update", "Softwareaktualisierung")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        rebuild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func refreshLanguage() {
        guard displayedLanguage != AppLanguage.current else { return }
        displayedLanguage = AppLanguage.current
        rebuild()
    }

    func present() {
        refreshLanguage()
        showWindow(nil)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    private func rebuild() {
        let root = UpdateView(updater: updater)
            .environment(\.locale, AppLanguage.current.locale)
            .id(AppLanguage.current)
        window?.contentViewController = NSHostingController(rootView: root)
        window?.title = tr("Software Update", "Softwareaktualisierung")
    }
}

struct UpdateView: View {
    let updater: AppUpdater

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                content
                    .padding(.horizontal, 26)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
        }
        .frame(width: 520, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Software Update", "Softwareaktualisierung"))
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .padding(.bottom, 14)
    }

    private var subtitle: String {
        switch updater.phase {
        case .upToDate, .failed:
            return "BarKit \(updater.currentVersion)"
        case .checking, .idle:
            return tr("Version \(updater.currentVersion)", "Version \(updater.currentVersion)")
        case .available(let release), .downloading(let release, _), .verifying(let release),
             .ready(let release, _), .installing(let release):
            return "BarKit \(updater.currentVersion) → \(release.version)"
        }
    }

    @ViewBuilder private var content: some View {
        switch updater.phase {
        case .idle:
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("Stay up to date", "Immer aktuell"), systemImage: "arrow.triangle.2.circlepath")
                    .font(.headline)
                Text(tr("BarKit checks GitHub Releases for new versions in the background.",
                        "BarKit sucht im Hintergrund auf GitHub Releases nach neuen Versionen."))
                    .foregroundStyle(.secondary)
            }
        case .checking:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(tr("Checking for updates…", "Suche nach Updates …")).font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        case .upToDate:
            VStack(alignment: .leading, spacing: 10) {
                Label(tr("BarKit is up to date.", "BarKit ist auf dem neusten Stand."), systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                Text(tr("Version \(updater.currentVersion) is the latest release.",
                        "Version \(updater.currentVersion) ist die neuste Version."))
                    .foregroundStyle(.secondary)
                if let date = updater.lastChecked {
                    Text(tr("Last checked: \(date.formatted(date: .abbreviated, time: .shortened))",
                            "Zuletzt geprüft: \(date.formatted(date: .abbreviated, time: .shortened))"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .available(let release):
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Version \(release.version) is available.", "Version \(release.version) ist verfügbar."))
                    .font(.headline)
                notesView(release)
            }
        case .downloading(let release, let progress):
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Downloading BarKit \(release.version)…", "Lade BarKit \(release.version) herunter …"))
                    .font(.headline)
                ProgressView(value: progress)
                Text("\(Int((progress * 100).rounded())) %")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                notesView(release)
            }
        case .verifying(let release):
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(tr("Verifying update…", "Update wird geprüft …")).font(.headline)
                }
                notesView(release)
            }
        case .ready(let release, _):
            VStack(alignment: .leading, spacing: 12) {
                Label(tr("Version \(release.version) is ready to install.", "Version \(release.version) ist bereit zur Installation."),
                      systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                notesView(release)
                Text(tr("BarKit restarts to finish the update. If you close this window, the update installs the next time you quit BarKit.",
                        "BarKit startet neu, um das Update abzuschliessen. Wenn du dieses Fenster schliesst, wird das Update beim nächsten Beenden von BarKit installiert."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .installing:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(tr("Installing update…", "Update wird installiert …")).font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        case .failed(let message, let release):
            VStack(alignment: .leading, spacing: 12) {
                Label(message.value, systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                if let release {
                    Link(tr("Open the release page on GitHub", "Release-Seite auf GitHub öffnen"), destination: release.pageURL)
                }
            }
        }
    }

    @ViewBuilder private func notesView(_ release: UpdateRelease) -> some View {
        let notes = release.notes.text(for: AppLanguage.current)
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("What's New", "Neu in dieser Version"))
                .font(.subheadline.weight(.semibold))
            if notes.isEmpty {
                Text(tr("No release notes were provided.", "Keine Versionshinweise verfügbar."))
                    .foregroundStyle(.secondary)
            } else if let attributed = try? AttributedString(markdown: notes) {
                Text(attributed)
                    .font(.callout)
                    .textSelection(.enabled)
            } else {
                Text(notes)
                    .font(.callout)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 10) {
            switch updater.phase {
            case .available(let release):
                Spacer()
                Button(tr("Later", "Später")) { closeWindow() }
                Button(tr("Download Update", "Update laden")) { updater.download(release) }
                    .buttonStyle(.glassProminent)
            case .ready:
                Spacer()
                Button(tr("Later", "Später")) { closeWindow() }
                Button(tr("Install and Relaunch", "Installieren und neu starten")) { updater.installAndRelaunch() }
                    .buttonStyle(.glassProminent)
            case .failed:
                Spacer()
                Button(tr("Close", "Schliessen")) { closeWindow() }
                Button(tr("Try Again", "Erneut versuchen")) { updater.retry() }
                    .buttonStyle(.glassProminent)
            case .upToDate:
                Spacer()
                Button(tr("Close", "Schliessen")) { closeWindow() }
                Button(tr("Check Again", "Erneut prüfen")) { updater.checkManually() }
                    .buttonStyle(.glassProminent)
            case .idle:
                Spacer()
                Button(tr("Close", "Schliessen")) { closeWindow() }
                Button(tr("Check for Updates", "Nach Updates suchen")) { updater.checkManually() }
                    .buttonStyle(.glassProminent)
            case .checking, .downloading, .verifying, .installing:
                Spacer()
                Button(tr("Close", "Schliessen")) { closeWindow() }
            }
        }
    }

    private func closeWindow() {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.performClose(nil)
    }
}
