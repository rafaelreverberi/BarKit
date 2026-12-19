import Foundation

struct AppVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    let components: [Int]

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        if let cut = text.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            text = String(text[..<cut])
        }
        let parts = text.split(separator: ".")
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        var values: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let value = Int(part) else { return nil }
            values.append(value)
        }
        components = values
    }

    static func current(in bundle: Bundle = .main) -> AppVersion {
        let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return AppVersion(short) ?? AppVersion("0")!
    }

    var description: String { components.map(String.init).joined(separator: ".") }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return false }
        }
        return true
    }
}

struct UpdateAsset: Decodable, Equatable, Sendable {
    let name: String
    let url: URL
    let size: Int?

    enum CodingKeys: String, CodingKey {
        case name, size
        case url = "browser_download_url"
    }

    init(name: String, url: URL, size: Int? = nil) {
        self.name = name
        self.url = url
        self.size = size
    }
}

struct GitHubRelease: Decodable, Equatable, Sendable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL
    let publishedAt: String?
    let prerelease: Bool
    let draft: Bool
    let assets: [UpdateAsset]

    enum CodingKeys: String, CodingKey {
        case name, body, prerelease, draft, assets
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case publishedAt = "published_at"
    }
}

struct ReleaseNotes: Equatable, Sendable {
    let english: String
    let german: String

    static func installed(for version: AppVersion, in bundle: Bundle = .main) -> ReleaseNotes {
        guard let url = bundle.url(forResource: "CHANGELOG", withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else { return parse(nil) }
        return installed(for: version, in: markdown)
    }

    static func installed(for version: AppVersion, in changelog: String) -> ReleaseNotes {
        let lines = changelog.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard let heading = lines.firstIndex(where: {
            guard $0.hasPrefix("## "), let tag = $0.dropFirst(3).split(whereSeparator: \.isWhitespace).first else {
                return false
            }
            return tag == version.description
        }) else { return parse(nil) }
        let notes = lines.suffix(from: heading + 1).prefix { !$0.hasPrefix("## ") }
        return parse(notes.joined(separator: "\n"))
    }

    static func parse(_ body: String?) -> ReleaseNotes {
        let text = (body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return ReleaseNotes(english: "", german: "") }
        var sections: [String: [String]] = [:]
        var current: String?
        for line in text.components(separatedBy: .newlines) {
            if let language = headingLanguage(line) {
                current = language
                sections[language] = []
            } else if let current {
                sections[current, default: []].append(line)
            }
        }
        if sections["en"] != nil || sections["de"] != nil {
            let english = sections["en"].map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
            let german = sections["de"].map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
            return ReleaseNotes(
                english: english.flatMap { $0.isEmpty ? nil : $0 } ?? text,
                german: german.flatMap { $0.isEmpty ? nil : $0 } ?? text
            )
        }
        return ReleaseNotes(english: text, german: text)
    }

    private static func headingLanguage(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        let title = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces).lowercased()
        switch title {
        case "english", "en", "englisch": return "en"
        case "deutsch", "de", "german": return "de"
        default: return nil
        }
    }

    func text(for language: AppLanguage) -> String {
        language == .german ? german : english
    }
}

/// Foundation keeps Markdown block information on the runs. SwiftUI Text
/// lays out inline styles, so each block needs its own view.
struct ReleaseNoteBlock: Identifiable {
    let id: Int
    let kind: PresentationIntent.Kind
    let marker: String?
    let indentation: Int
    var text: AttributedString

    static func parse(_ markdown: String) -> [ReleaseNoteBlock] {
        guard let parsed = try? AttributedString(markdown: markdown) else { return [] }
        var blocks: [ReleaseNoteBlock] = []
        var markedItems: Set<Int> = []
        for run in parsed.runs {
            guard let components = run.presentationIntent?.components,
                  let block = components.first else { continue }
            var text = AttributedString(parsed[run.range])
            text.presentationIntent = nil
            if blocks.last?.id == block.identity {
                blocks[blocks.count - 1].text.append(text)
                continue
            }
            let lists = components.filter { $0.kind == .orderedList || $0.kind == .unorderedList }
            let item = components.first { if case .listItem = $0.kind { true } else { false } }
            var marker: String?
            if let item, case .listItem(let number) = item.kind, markedItems.insert(item.identity).inserted {
                marker = lists.first?.kind == .orderedList ? "\(number)." : "•"
            } else if components.contains(where: { $0.kind == .blockQuote }) {
                marker = "│"
            }
            let indentation = marker == nil ? lists.count : max(0, lists.count - 1)
            blocks.append(ReleaseNoteBlock(id: block.identity, kind: block.kind,
                                           marker: marker, indentation: indentation, text: text))
        }
        return blocks
    }
}

struct UpdateRelease: Equatable, Sendable {
    let version: AppVersion
    let title: String
    let notes: ReleaseNotes
    let pageURL: URL
    let publishedAt: String?
    let dmg: UpdateAsset?
    let checksum: UpdateAsset?

    init(githubRelease: GitHubRelease) throws {
        guard let version = AppVersion(githubRelease.tagName) else { throw UpdateError.invalidRelease }
        self.version = version
        let trimmedName = githubRelease.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.title = trimmedName.isEmpty ? "BarKit \(version)" : trimmedName
        self.notes = ReleaseNotes.parse(githubRelease.body)
        self.pageURL = githubRelease.htmlURL
        self.publishedAt = githubRelease.publishedAt
        let assets = githubRelease.assets
        let dmgs = assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        self.dmg = dmgs.first { $0.name.lowercased().contains("universal") } ?? dmgs.first
        self.checksum = assets.first { $0.name.uppercased() == "SHA256SUMS.TXT" }
            ?? assets.first { $0.name.lowercased().contains("sha256") }
    }
}

enum ChecksumFile {
    static func hash(for filename: String, in text: String) -> String? {
        var fallback: String?
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = parts.first else { continue }
            let hash = first.lowercased()
            guard hash.count == 64, hash.allSatisfy(\.isHexDigit) else { continue }
            let rest = parts.dropFirst().joined(separator: " ")
            let name = rest.hasPrefix("*") ? String(rest.dropFirst()) : rest
            let candidate = (name as NSString).lastPathComponent
            if candidate == filename { return hash }
            if fallback == nil { fallback = hash }
        }
        return fallback
    }
}

enum UpdateError: Error, AppLocalizedError, Equatable {
    case repositoryUnavailable
    case network
    case rateLimited
    case invalidRelease
    case noInstallableAsset
    case checksumMismatch
    case checksumUnavailable
    case stagingFailed
    case verificationFailed
    case destinationNotWritable
    case installationFailed

    var message: AppText {
        switch self {
        case .repositoryUnavailable:
            AppText("No update feed is available yet. The GitHub repository may still be private, or it has no published release.",
                    "Noch kein Update-Kanal verfügbar. Das GitHub-Repository ist eventuell noch privat oder es gibt noch kein veröffentlichtes Release.")
        case .network:
            AppText("Updates could not be loaded. Check your internet connection and try again.",
                    "Updates konnten nicht geladen werden. Prüfe deine Internetverbindung und versuche es erneut.")
        case .rateLimited:
            AppText("GitHub is temporarily limiting update checks. Try again later.",
                    "GitHub begrenzt gerade die Update-Abfragen. Versuche es später erneut.")
        case .invalidRelease:
            AppText("The latest release does not contain a valid version.",
                    "Das neueste Release enthält keine gültige Version.")
        case .noInstallableAsset:
            AppText("The release does not contain a macOS installer.",
                    "Das Release enthält kein macOS-Installationspaket.")
        case .checksumMismatch:
            AppText("The downloaded update did not pass verification.",
                    "Das heruntergeladene Update hat die Prüfung nicht bestanden.")
        case .checksumUnavailable:
            AppText("The release checksum could not be read.",
                    "Die Prüfsumme des Releases konnte nicht gelesen werden.")
        case .stagingFailed:
            AppText("The update could not be prepared. Try again later.",
                    "Das Update konnte nicht vorbereitet werden. Versuche es später erneut.")
        case .verificationFailed:
            AppText("The downloaded app did not pass code verification.",
                    "Die heruntergeladene App hat die Signaturprüfung nicht bestanden.")
        case .destinationNotWritable:
            AppText("BarKit cannot replace this copy automatically. Move BarKit to Applications or install the update from the release page.",
                    "BarKit kann diese Kopie nicht automatisch ersetzen. Verschiebe BarKit in «Programme» oder installiere das Update über die Release-Seite.")
        case .installationFailed:
            AppText("The update could not be installed. Download it from the release page.",
                    "Das Update konnte nicht installiert werden. Lade es über die Release-Seite herunter.")
        }
    }
}
