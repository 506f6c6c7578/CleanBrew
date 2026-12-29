import Foundation

enum ReviewSchedule: String, CaseIterable, Identifiable {
    case never
    case daily
    case weekly

    static let checkInterval: TimeInterval = 3600

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .never: "Jamais"
        case .daily: "Chaque jour"
        case .weekly: "Chaque semaine"
        }
    }

    var period: TimeInterval? {
        switch self {
        case .never: nil
        case .daily: 86400
        case .weekly: 7 * 86400
        }
    }
}
