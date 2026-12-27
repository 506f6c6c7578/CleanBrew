import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    static let preferenceKey = "AppleLanguages"
    static var displayed: AppLanguage? { Bundle.main.preferredLocalizations.first.flatMap(AppLanguage.init) }

    case french = "fr"
    case english = "en"

    var id: Self { self }

    var name: String {
        switch self {
        case .french: "Français"
        case .english: "English"
        }
    }

    static func chosen(in domain: [String: Any]?) -> AppLanguage? {
        (domain?[preferenceKey] as? [String])?.first
            .flatMap { Locale.Language(identifier: $0).languageCode?.identifier }
            .flatMap(AppLanguage.init)
    }
}
