import Foundation

package struct TimeMachineSnapshot: Identifiable, Hashable, Sendable {
    package let id: String
    package let date: Date
}

package enum TimeMachineSnapshotError: LocalizedError, Sendable {
    case unavailable
    case notDeleted(Int)

    package var errorDescription: String? {
        switch self {
        case .unavailable: "Time Machine n'a pas fourni la liste des instantanés"
        case let .notDeleted(count): "Time Machine a conservé \(count) \(count > 1 ? "instantanés" : "instantané")"
        }
    }
}

package struct TimeMachineSnapshotService: Sendable {
    private static let tmutil = URL(filePath: "/usr/bin/tmutil")

    private let runner: any CommandRunning
    private let administrator: AdministratorRunner

    package init(runner: any CommandRunning = ProcessRunner()) {
        self.runner = runner
        administrator = AdministratorRunner(runner: runner)
    }

    package func snapshots() async throws -> [TimeMachineSnapshot] {
        let result = try await runner.run(Command(executable: Self.tmutil, arguments: ["listlocalsnapshotdates", "/"]))
        guard result.status == 0 else { throw TimeMachineSnapshotError.unavailable }
        return Self.parse(result.outputText)
    }

    package func delete(_ snapshots: [TimeMachineSnapshot]) async throws {
        for snapshot in try await remaining(among: snapshots) {
            _ = try await runner.run(Command(executable: Self.tmutil, arguments: Self.deletion(of: snapshot)))
        }
        let refused = try await remaining(among: snapshots)
        guard !refused.isEmpty else { return }
        try await administrator.run(
            refused.map { [Self.tmutil.path] + Self.deletion(of: $0) },
            sequence: .runAll,
            prompt: "Nucleus veut supprimer des instantanés Time Machine."
        )
        let kept = try await remaining(among: refused)
        guard kept.isEmpty else { throw TimeMachineSnapshotError.notDeleted(kept.count) }
    }

    static func parse(_ output: String) -> [TimeMachineSnapshot] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return output.split(separator: "\n").compactMap { line in
            guard line.wholeMatch(of: #/\d{4}-\d{2}-\d{2}-\d{6}/#) != nil, let date = formatter.date(from: String(line)) else { return nil }
            return TimeMachineSnapshot(id: String(line), date: date)
        }
        .sorted { $0.date > $1.date }
    }

    private static func deletion(of snapshot: TimeMachineSnapshot) -> [String] {
        ["deletelocalsnapshots", snapshot.id]
    }

    private func remaining(among snapshots: [TimeMachineSnapshot]) async throws -> [TimeMachineSnapshot] {
        try await self.snapshots().filter(snapshots.contains)
    }
}
