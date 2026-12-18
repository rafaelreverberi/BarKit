import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case german = "de"

    static let preferenceKey = "BarKit.Language"

    static var current: Self {
        UserDefaults.standard.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .english
    }

    var id: Self { self }
    var locale: Locale { Locale(identifier: rawValue) }
    var title: String { self == .english ? "English" : "Deutsch" }
}

struct AppText: Equatable, Sendable {
    let english: String
    let german: String

    init(_ english: String, _ german: String) {
        self.english = english
        self.german = german
    }

    var value: String { AppLanguage.current == .english ? english : german }
}

protocol AppLocalizedError: LocalizedError {
    var message: AppText { get }
}

extension AppLocalizedError {
    var errorDescription: String? { message.value }
}

func tr(_ english: String, _ german: String) -> String {
    AppText(english, german).value
}
