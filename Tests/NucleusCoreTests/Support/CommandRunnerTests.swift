import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct CommandRunnerTests {
    @Test func stopsACommandThatNeverAnswers() async {
        let command = Command(executable: URL(filePath: "/bin/sleep"), arguments: ["30"], timeout: .milliseconds(200))
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut("sleep")) { try await ProcessRunner().run(command) }
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func keepsTheAnswerOfAFastCommand() async throws {
        let command = Command(executable: URL(filePath: "/bin/echo"), arguments: ["$HOME; ls"], timeout: .seconds(20))
        #expect(try await ProcessRunner().run(command).outputText == "$HOME; ls\n")
    }

    @Test func refusesAnEndlessOutput() async {
        let command = Command(executable: URL(filePath: "/usr/bin/yes"), arguments: [], timeout: .seconds(20))
        await #expect(throws: CommandError.outputTooLarge("yes")) { try await ProcessRunner().run(command, maximumOutput: 1 << 20) }
    }

    @Test func treatsASilentToolAsUnknown() async {
        let service = ProtectionService(layout: FileSystemLayout(root: URL(filePath: "/var/empty"), home: URL(filePath: "/var/empty")), runner: SilentRunner())
        let checks = await service.checks()
        #expect(checks.count == ProtectionCheck.Kind.allCases.count)
        #expect(checks.allSatisfy { $0.level == .unknown })
    }

    @Test(arguments: ["/Users/test/it's here", "a; touch b", "$(id)", "`id`", "\"quoted\"", "line\nbreak", ""])
    func passesArgumentsUnchangedAsAdministrator(argument: String) async throws {
        let output = try await AdministratorRunner(runner: UnprivilegedAdministrator())
            .run([["/usr/bin/printf", "%s", argument]], sequence: .stopAtFirstFailure, prompt: "Test")
        #expect(output == argument)
    }

    @Test(arguments: [
        ("execution error: User canceled. (-128)", AdministratorError.cancelled),
        ("rm: /Library/Acme: Operation not permitted", .blockedByPrivacy),
        ("rm: /Library/Acme: No such file or directory\n", .failed("rm: /Library/Acme: No such file or directory")),
    ])
    func explainsAdministratorFailures(message: String, expected: AdministratorError) async {
        let runner = RecordingRunner { _ in CommandResult(error: Data(message.utf8), status: 1) }
        await #expect(throws: expected) {
            try await AdministratorRunner(runner: runner).run([["/bin/rm", "/Library/Acme"]], sequence: .runAll, prompt: "Test")
        }
    }
}

private struct SilentRunner: CommandRunning {
    func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        AsyncThrowingStream { $0.finish(throwing: CommandError.timedOut(command.executable.lastPathComponent)) }
    }
}
