import Foundation

enum IssueReport {
    static func url(version: String, build: String, macOS: String, architecture: String, language: AppLanguage) -> URL? {
        let german = language == .german
        let prompt = german
            ? "### Was ist passiert?\n\n<!-- Beschreibe kurz, was du gemacht hast und was passiert ist. -->\n\n"
            : "### What happened?\n\n<!-- Describe what you did and what happened. -->\n\n"
        let heading = german ? "### System" : "### System"
        let versionLine = german ? "BarKit-Version" : "BarKit version"
        let macLine = german ? "macOS-Version" : "macOS version"
        let deviceLine = german ? "Mac" : "Mac"
        let languageLine = german ? "App-Sprache" : "App language"
        let body = prompt + """
        \(heading)
        - \(versionLine): \(version) (\(build))
        - \(macLine): \(macOS)
        - \(deviceLine): \(architecture)
        - \(languageLine): \(language.title)
        """
        var components = URLComponents(string: "https://github.com/rafaelreverberi/BarKit/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "title", value: german ? "Fehlerbericht: " : "Bug report: "),
            URLQueryItem(name: "body", value: body)
        ]
        return components?.url
    }
}
