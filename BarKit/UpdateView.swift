import AppKit
import SwiftUI

@MainActor
final class UpdateWindowController: NSWindowController {
    private let updater: AppUpdater
    private var displayedLanguage = AppLanguage.current

    init(updater: AppUpdater) {
        self.updater = updater
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 510),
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
        let root = UpdateView(
            updater: updater, installedNotes: .installed(for: updater.currentVersion),
            close: { [weak self] in self?.close() }
        )
            .environment(\.locale, AppLanguage.current.locale)
            .id(AppLanguage.current)
        window?.contentViewController = NSHostingController(rootView: root)
        window?.title = tr("Software Update", "Softwareaktualisierung")
    }
}

struct UpdateView: View {
    let updater: AppUpdater
    let installedNotes: ReleaseNotes
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content
                    let installed = installedNotes.text(for: AppLanguage.current)
                    if release == nil && !installed.isEmpty {
                        notesCard(tr("In This Version", "In dieser Version"), markdown: installed)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
                .padding(.horizontal, 26)
                .padding(.vertical, 16)
        }
        .frame(width: 560, height: 510)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var release: UpdateRelease? {
        switch updater.phase {
        case .available(let release), .downloading(let release, _), .verifying(let release),
             .ready(let release, _), .installing(let release), .failed(_, let release?):
            release
        default:
            nil
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Software Update", "Softwareaktualisierung"))
                    .font(.title2.weight(.semibold))
                Text(tr("Installed version \(updater.currentVersion)", "Installierte Version \(updater.currentVersion)"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let release {
                Text("BarKit \(release.version.description)")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 34)
        .padding(.bottom, 18)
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
            notesView(release)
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
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(tr("Update check unavailable", "Update-Suche derzeit nicht verfügbar")).font(.headline)
                        Text(message.value).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                if let release { notesView(release) }
            }
        }
    }

    private func notesView(_ release: UpdateRelease) -> some View {
        let title = release.title != "BarKit" && release.title != "BarKit \(release.version)" ? release.title : nil
        return notesCard(tr("What's New", "Neu in dieser Version"), title: title,
                         markdown: release.notes.text(for: AppLanguage.current), pageURL: release.pageURL)
    }

    private func notesCard(_ heading: String, title: String? = nil, markdown: String, pageURL: URL? = nil) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(heading)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let title {
                    Text(title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            ReleaseNotesView(markdown: markdown)
            if let pageURL {
                Link(destination: pageURL) {
                    Label(tr("Release on GitHub", "Release auf GitHub"), systemImage: "arrow.up.right")
                        .font(.caption.weight(.medium))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary)
        }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 10) {
            switch updater.phase {
            case .available(let release):
                Spacer()
                Button(tr("Later", "Später"), action: close)
                Button(tr("Download Update", "Update laden")) { updater.download(release) }
                    .buttonStyle(.glassProminent)
            case .ready:
                Spacer()
                Button(tr("Later", "Später"), action: close)
                Button(tr("Install and Relaunch", "Installieren und neu starten")) { updater.installAndRelaunch() }
                    .buttonStyle(.glassProminent)
            case .failed:
                Spacer()
                Button(tr("Close", "Schliessen"), action: close)
                Button(tr("Try Again", "Erneut versuchen")) { updater.retry() }
                    .buttonStyle(.glassProminent)
            case .upToDate:
                Spacer()
                Button(tr("Close", "Schliessen"), action: close)
                Button(tr("Check Again", "Erneut prüfen")) { updater.checkManually() }
                    .buttonStyle(.glassProminent)
            case .idle:
                Spacer()
                Button(tr("Close", "Schliessen"), action: close)
                Button(tr("Check for Updates", "Nach Updates suchen")) { updater.checkManually() }
                    .buttonStyle(.glassProminent)
            case .checking, .downloading, .verifying, .installing:
                Spacer()
                Button(tr("Close", "Schliessen"), action: close)
            }
        }
    }

}

private struct ReleaseNotesView: View {
    private let markdown: String
    private let blocks: [ReleaseNoteBlock]

    init(markdown: String) {
        self.markdown = markdown
        blocks = ReleaseNoteBlock.parse(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if markdown.isEmpty {
                Text(tr("No release notes were provided.", "Keine Versionshinweise verfügbar."))
                    .foregroundStyle(.secondary)
            } else if blocks.isEmpty {
                Text(markdown)
            } else {
                ForEach(blocks) { block in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let marker = block.marker {
                            Text(marker).foregroundStyle(.secondary).monospacedDigit()
                                .accessibilityHidden(true)
                        }
                        blockText(block)
                    }
                    .padding(.leading, CGFloat(block.indentation) * 16)
                }
            }
        }
        .font(.callout)
        .textSelection(.enabled)
        .environment(\.openURL, OpenURLAction { url in
            ["https", "http"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
    }

    @ViewBuilder private func blockText(_ block: ReleaseNoteBlock) -> some View {
        switch block.kind {
        case .header(let level):
            Text(block.text).font(level <= 2 ? .headline : .subheadline.bold())
                .accessibilityAddTraits(.isHeader)
        case .codeBlock:
            ScrollView(.horizontal) {
                Text(block.text).font(.system(.callout, design: .monospaced))
                    .padding(8)
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        case .thematicBreak:
            Divider()
        default:
            Text(block.text)
        }
    }
}
