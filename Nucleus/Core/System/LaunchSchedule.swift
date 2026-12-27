import Foundation

package struct LaunchSchedule: Hashable, Sendable {
    package struct CalendarRule: Hashable, Sendable {
        let minute: Int?
        let hour: Int?
        let day: Int?
        let weekday: Int?
        let month: Int?

        init(_ values: [String: Any]) {
            func number(_ key: String) -> Int? { (values[key] as? NSNumber)?.intValue }
            minute = number("Minute")
            hour = number("Hour")
            day = number("Day")
            weekday = number("Weekday")
            month = number("Month")
        }
    }

    package enum KeepAlive: Hashable, Sendable {
        case never
        case always
        case conditional
    }

    package var runsAtLoad: Bool
    package var keepAlive: KeepAlive
    package var interval: Int?
    package let calendarRules: [CalendarRule]
    package let watchedPaths: [String]
    package let isOnDemand: Bool

    package init(_ values: [String: Any]) {
        runsAtLoad = values["RunAtLoad"] as? Bool ?? false
        keepAlive = switch values["KeepAlive"] {
        case nil: .never
        case let value as Bool: value ? .always : .never
        default: .conditional
        }
        interval = (values["StartInterval"] as? NSNumber)?.intValue
        let calendar = values["StartCalendarInterval"]
        calendarRules = (calendar as? [[String: Any]] ?? (calendar as? [String: Any]).map { [$0] } ?? []).map(CalendarRule.init)
        watchedPaths = (values["WatchPaths"] as? [String] ?? []) + (values["QueueDirectories"] as? [String] ?? [])
        isOnDemand = ["MachServices", "Sockets", "LaunchEvents"].contains { values[$0] != nil }
    }

    package var explanations: [String] {
        var explanations: [String] = []
        if runsAtLoad { explanations.append(String(localized: "Se lance à l'ouverture de session ou au démarrage du Mac")) }
        switch keepAlive {
        case .always: explanations.append(String(localized: "macOS le relance dès qu'il s'arrête"))
        case .conditional: explanations.append(String(localized: "macOS le relance sous certaines conditions"))
        case .never: break
        }
        if let interval {
            let duration = Duration.seconds(interval).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide))
            explanations.append(String(localized: "Se répète toutes les : \(duration)"))
        }
        explanations += calendarRules.map(\.explanation)
        if !watchedPaths.isEmpty {
            explanations.append(String(localized: "Se lance quand ces éléments changent : \(watchedPaths.joined(separator: ", "))"))
        }
        if isOnDemand { explanations.append(String(localized: "Se lance quand un autre programme en a besoin")) }
        return explanations.isEmpty ? [String(localized: "Ne se lance que sur demande")] : explanations
    }
}

extension LaunchSchedule.CalendarRule {
    var explanation: String {
        [monthText, dayText, weekdayText, timeText].compactMap { $0 }.joined(separator: ", ")
    }

    private var monthText: String? {
        month.flatMap { name(at: $0 - 1, in: Calendar.current.standaloneMonthSymbols) }
    }

    private var dayText: String? {
        if let day { return String(localized: "le \(day) du mois") }
        return weekday == nil ? String(localized: "tous les jours") : nil
    }

    private var weekdayText: String? {
        weekday.flatMap { name(at: $0 % 7, in: Calendar.current.standaloneWeekdaySymbols) }
    }

    private var timeText: String {
        switch (hour, minute) {
        case let (hour?, minute?): String(localized: "à \(String(format: "%02d:%02d", hour, minute))")
        case let (hour?, nil): String(localized: "chaque minute entre \(String(format: "%02d:00", hour)) et \(String(format: "%02d:59", hour))")
        case let (nil, minute?): String(localized: "chaque heure, à la minute \(String(minute))")
        case (nil, nil): String(localized: "chaque minute")
        }
    }

    private func name(at index: Int, in names: [String]) -> String? {
        names.indices.contains(index) ? names[index] : nil
    }
}

package struct LaunchConfiguration: Hashable, Sendable {
    package let contents: Data
    package let schedule: LaunchSchedule
    package let text: String

    package init?(contents: Data) {
        guard let object = try? PropertyListSerialization.propertyList(from: contents, format: nil),
              let values = object as? [String: Any], values["Label"] is String,
              let text = Self.text(of: contents, values: values)
        else { return nil }
        self.contents = contents
        self.text = text
        schedule = LaunchSchedule(values)
    }

    package func updating(_ schedule: LaunchSchedule) -> LaunchConfiguration? {
        guard let object = try? PropertyListSerialization.propertyList(from: contents, format: nil),
              var values = object as? [String: Any]
        else { return nil }
        values["RunAtLoad"] = schedule.runsAtLoad ? true : nil
        if schedule.keepAlive != .conditional { values["KeepAlive"] = schedule.keepAlive == .always ? true : nil }
        values["StartInterval"] = schedule.interval
        return Self.serialized(values).flatMap(LaunchConfiguration.init)
    }

    private static func text(of contents: Data, values: [String: Any]) -> String? {
        contents.starts(with: Data("bplist".utf8))
            ? serialized(values).map { String(decoding: $0, as: UTF8.self) }
            : String(data: contents, encoding: .utf8)
    }

    private static func serialized(_ values: [String: Any]) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }
}
