import Foundation
import IOKit.pwr_mgt

package struct SleepBlocker: Identifiable, Hashable, Sendable {
    package enum Effect: String, Sendable {
        case system
        case display
    }

    package struct ID: Hashable, Sendable {
        let pid: pid_t
        let effect: Effect
    }

    package let process: RunningProcess
    package let effect: Effect
    package let reasons: [String]
    package let since: Date?

    package var id: ID { ID(pid: process.pid, effect: effect) }
    package var isFromMacOS: Bool { process.protection == .macOS }
}

package struct SleepInspector: Sendable {
    private static let effects: [String: SleepBlocker.Effect] = [
        kIOPMAssertPreventUserIdleSystemSleep: .system,
        kIOPMAssertionTypePreventSystemSleep: .system,
        kIOPMAssertionTypeNoIdleSleep: .system,
        kIOPMAssertPreventUserIdleDisplaySleep: .display,
        kIOPMAssertionTypeNoDisplaySleep: .display,
    ]
    private static let lifecycleManager = URL(filePath: "/usr/libexec/runningboardd")
    private static let audioPrefix = "com.apple.audio."
    private static let beneficiaryKey = "AssertionOnBehalfOfPID"

    private let processes: any ProcessControlling

    package init(processes: any ProcessControlling = SystemProcessControl()) {
        self.processes = processes
    }

    package func blockers() -> [SleepBlocker] {
        var assertions: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&assertions) == kIOReturnSuccess,
              let values = assertions?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return [] }
        return blockers(among: values)
    }

    func blockers(among assertions: [NSNumber: [[String: Any]]]) -> [SleepBlocker] {
        let lasting = assertions.filter { processes.process($0.key.int32Value)?.executable != Self.lifecycleManager }
        let findings = lasting.flatMap { owner, values in
            values.compactMap { value -> (id: SleepBlocker.ID, reason: String?, since: Date?)? in
                guard let type = value[kIOPMAssertionTypeKey] as? String, let effect = Self.effects[type],
                      (value[kIOPMAssertionLevelKey] as? NSNumber)?.intValue != Int(kIOPMAssertionLevelOff)
                else { return nil }
                let pid = (value[Self.beneficiaryKey] as? NSNumber ?? owner).int32Value
                guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }
                return (SleepBlocker.ID(pid: pid, effect: effect), Self.reason(of: value), value["AssertStartWhen"] as? Date)
            }
        }
        return Dictionary(grouping: findings, by: \.id).compactMap { id, entries in
            processes.process(id.pid).map { process in
                SleepBlocker(
                    process: process,
                    effect: id.effect,
                    reasons: Set(entries.compactMap(\.reason)).sorted(),
                    since: entries.compactMap(\.since).min()
                )
            }
        }
        .sorted { ($0.isFromMacOS ? 1 : 0, $0.process.name.lowercased(), $0.effect.rawValue) < ($1.isFromMacOS ? 1 : 0, $1.process.name.lowercased(), $1.effect.rawValue) }
    }

    private static func reason(of assertion: [String: Any]) -> String? {
        guard let name = assertion[kIOPMAssertionNameKey] as? String else { return nil }
        return name.hasPrefix(audioPrefix) ? String(localized: "Lecture ou enregistrement audio") : name
    }
}
