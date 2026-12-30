import Foundation
import NucleusCore

enum Terminal {
    private static let clearedLine = "\r\u{1B}[K"
    private static let refreshInterval = Duration.milliseconds(100)
    private static let barLength = 24
    private static let maximumPasswordLength = 1024

    static var isInteractive: Bool { isatty(STDIN_FILENO) == 1 }

    static func printColumns(_ values: String...) {
        printColumns(values)
    }

    static func printColumns(_ values: [String]) {
        print(values.joined(separator: "\t"))
    }

    static func printError(_ message: String) {
        writeError(String(localized: "Erreur : \(message)") + "\n")
    }

    static func confirm(_ question: String) -> Bool {
        print(question + " " + String(localized: "[o/N]") + " ", terminator: "")
        fflush(stdout)
        return ["o", "oui", "y", "yes"].contains(readLine()?.trimmingCharacters(in: .whitespaces).lowercased() ?? "")
    }

    static func password(_ question: String) -> String? {
        guard isInteractive else { return nil }
        var buffer = [CChar](repeating: 0, count: maximumPasswordLength)
        defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        guard readpassphrase(question + " ", &buffer, buffer.count, RPP_REQUIRE_TTY) != nil else { return nil }
        let password = buffer.withUnsafeBufferPointer { $0.baseAddress.map { String(cString: $0) } }
        return password.flatMap { $0.isEmpty ? nil : $0 }
    }

    static func tracking<Output>(_ progress: WorkProgress..., operation: () async throws -> Output) async rethrows -> Output {
        guard isatty(STDERR_FILENO) == 1 else { return try await operation() }
        let display = Task.detached {
            while !Task.isCancelled {
                writeError(clearedLine + progressLine(progress.map(\.snapshot)))
                try? await Task.sleep(for: refreshInterval)
            }
            writeError(clearedLine)
        }
        do {
            let output = try await operation()
            display.cancel()
            await display.value
            return output
        } catch {
            display.cancel()
            await display.value
            throw error
        }
    }

    static func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }

    private static func progressLine(_ snapshots: [WorkProgress.Snapshot]) -> String {
        guard snapshots.contains(where: { $0.fraction != nil }) else { return snapshots.first?.detail ?? "" }
        let details = snapshots.count == 1 ? snapshots.map(\.detail) : []
        let fraction = snapshots.reduce(0) { $0 + ($1.fraction ?? 0) } / Double(snapshots.count)
        let filled = Int(fraction * Double(barLength))
        let bar = String(repeating: "█", count: filled) + String(repeating: "░", count: barLength - filled)
        return ([bar, fraction.formatted(.percent.precision(.fractionLength(0)))] + details).joined(separator: "  ")
    }

    private static func writeError(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }
}
