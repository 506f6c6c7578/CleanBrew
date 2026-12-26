import Foundation

package enum AdministratorError: DescribedError, Equatable, Sendable {
    case cancelled
    case blockedByPrivacy
    case failed(String)

    package var message: LocalizedStringResource {
        switch self {
        case .cancelled: "Autorisation administrateur refusée"
        case .blockedByPrivacy: "macOS bloque cette opération : donnez à Nucleus l'accès complet au disque"
        case let .failed(message): "\(message)"
        }
    }
}

struct AdministratorRunner: Sendable {
    enum Sequence: String {
        case stopAtFirstFailure = " && "
        case runAll = " ; "
    }

    private static let interpreter = URL(filePath: "/usr/bin/osascript")
    private static let script = """
    on run argv
        do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges
    end run
    """

    let runner: any CommandRunning

    @discardableResult
    func run(_ commands: [[String]], sequence: Sequence, prompt: LocalizedStringResource) async throws -> String {
        let shellCommand = Self.shellCommand(commands, sequence: sequence)
        let result = try await runner.run(Command(
            executable: Self.interpreter,
            arguments: ["-e", Self.script, "--", shellCommand, String(localized: prompt)]
        ))
        guard result.status == 0 else { throw Self.error(from: result.errorText) }
        return result.outputText
    }

    static func shellCommand(_ commands: [[String]], sequence: Sequence) -> String {
        commands.map { $0.map(quoted).joined(separator: " ") }.joined(separator: sequence.rawValue)
    }

    private static func quoted(_ argument: String) -> String {
        "'" + argument.replacing("'", with: #"'\''"#) + "'"
    }

    private static func error(from message: String) -> AdministratorError {
        if message.contains("(-128)") { return .cancelled }
        if message.localizedCaseInsensitiveContains("operation not permitted") { return .blockedByPrivacy }
        return .failed(message.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
