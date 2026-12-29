import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct DeveloperToolsTests {
    private let sandbox: Sandbox

    init() throws { sandbox = try Sandbox() }

    @Test func explainsPath() async throws {
        let home = sandbox.layout.home
        try sandbox.makeFile(home.appending(path: "bin/tool"))
        try sandbox.makeFile(home.appending(path: "file"))
        try sandbox.makeFile(home.appending(path: ".zshrc"), contents: Data("# $HOME/bin\nexport PATH=\"$HOME/bin:$PATH\"\nexport API_TOKEN=x\nsource /opt/usr/bin\n".utf8))
        try sandbox.makeFile(sandbox.layout.root.appending(path: "private/etc/paths"), contents: Data("/usr/bin\n/usr/binaries\n".utf8))
        let path = ["\(home.path)/bin", "/usr/bin", "/absent", "\(home.path)/file", "bin", "\(home.path)/bin"].joined(separator: ":")
        let output = "bruit\nnucleus-environment\nPATH=\(path)\0API_TOKEN=secret\0EMPTY=\0URL=https://a:b@c.test\0MULTI=a\nb=c\0"
        let runner = RecordingRunner { _ in CommandResult(output: Data(output.utf8)) }
        let report = try await EnvironmentInspector(layout: sandbox.layout, runner: runner, shell: URL(filePath: "/bin/zsh")).report()

        #expect(report.path.map(\.status) == [.valid, .valid, .missing, .notDirectory, .relative, .duplicate(of: "\(home.path)/bin")])
        #expect(report.path.map(\.originLabel) == ["~/.zshrc:2", "\(sandbox.layout.root.path)/etc/paths:1", nil, nil, nil, "~/.zshrc:2"])
        #expect(report.variables.map(\.name) == ["API_TOKEN", "EMPTY", "MULTI", "URL"])
        #expect(report.variables.map(\.isSensitive) == [true, false, false, true])
        #expect(report.variables[0].origin?.line == 3)
        #expect(report.variables[2].value == "a\nb=c")
        #expect(runner.commands.first?.arguments.prefix(3) == ["-l", "-i", "-c"])
    }

    @Test func readsRealShellAndStopsWaiting() async throws {
        let shell = URL(filePath: "/bin/zsh")
        let report = try await EnvironmentInspector(layout: sandbox.layout, shell: shell).report()
        #expect(report.path.contains { $0.path == "/usr/bin" && $0.status == .valid })
        try sandbox.makeFile(sandbox.layout.home.appending(path: ".zshrc"), contents: Data("exec /bin/sleep 30\n".utf8))
        await #expect(throws: EnvironmentError.self) {
            try await EnvironmentInspector(layout: sandbox.layout, shell: shell, timeout: .milliseconds(500)).report()
        }
    }

    @Test func runsShellOutsideTerminal() async throws {
        let shell = URL(filePath: "/bin/sh")
        let result = try await SessionRunner().run(Command(executable: shell, arguments: ["-c", "echo \"$NAME\"; echo bruit >&2; exit 3"], environment: ["NAME": "a b"]))
        #expect(result.outputText == "a b\n")
        #expect(result.errorText == "bruit\n")
        #expect(result.status == 3)

        var identifier: pid_t?
        for try await event in SessionRunner().events(for: Command(executable: shell, arguments: ["-c", "echo $$; exec /bin/sleep 30"])) {
            guard case let .output(data) = event else { continue }
            let process = try #require(pid_t(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)))
            #expect(getsid(process) == process)
            identifier = process
            break
        }
        let process = try #require(identifier)
        let deadline = ContinuousClock.now + .seconds(5)
        while kill(process, 0) == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(kill(process, 0) == -1)
    }

    @Test func describesSSHKeys() async throws {
        let folder = sandbox.layout.home.appending(path: ".ssh")
        try sandbox.makeFile(folder.appending(path: "config"))
        let key = folder.appending(path: "id_test")
        let arguments = ["-q", "-t", "ed25519", "-N", "", "-C", "poste de test", "-f", key.path]
        #expect(try await ProcessRunner().run(Command(executable: URL(filePath: "/usr/bin/ssh-keygen"), arguments: arguments)).status == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: key.path)
        try FileManager.default.copyItem(at: folder.appending(path: "id_test.pub"), to: folder.appending(path: "seule.pub"))

        let keys = await SSHKeyInspector(layout: sandbox.layout).keys()
        #expect(SSHKeyInspector.parse("256 SHA256:abc Cl\\303\\251 \\x pro (ED25519)").map(\.comment) == ["Clé \\x pro"])
        #expect(keys.map(\.url.lastPathComponent) == ["id_test", "seule.pub"])
        #expect(keys.map(\.type) == ["ED25519", "ED25519"])
        #expect(keys.map(\.hasPrivateKey) == [true, false])
        #expect(keys.map(\.concerns) == [[.readableByOthers], []])
        #expect(keys[0].comment == "poste de test")
        #expect(keys[0].fingerprint == keys[1].fingerprint)
    }

    @Test func ranksCertificates() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let validities = [-1, 86400, 40 * 86400].map { offset in
            KeychainCertificate(id: Data(), name: "", issuer: nil, expirationDate: now.addingTimeInterval(TimeInterval(offset))).validity(at: now)
        }
        #expect(validities == [.expired, .expiringSoon, .valid])
    }

    @Test func locksUsefulToolchains() async throws {
        let home = sandbox.layout.home
        for version in ["v18.20.1", "v20.1.0", "v20.11.0", "v22.3.0", "notes"] {
            try sandbox.makeDirectory(home.appending(path: ".nvm/versions/node/\(version)"))
        }
        for version in ["3.11.4", "3.12.1"] { try sandbox.makeDirectory(home.appending(path: ".pyenv/versions/\(version)")) }
        try sandbox.makeDirectory(home.appending(path: ".pyenv/versions/3.11.4/envs/projet"))
        try sandbox.makeFile(home.appending(path: ".nvm/alias/default"), contents: Data("20\n".utf8))
        let running = home.appending(path: ".nvm/versions/node/v22.3.0/bin/node").path

        let safety = SafetyGuard(layout: sandbox.layout)
        let versions = await ToolchainInventory(safety: safety, runningExecutables: { [running] }).scan()
        let locks = Dictionary(uniqueKeysWithValues: versions.map { ($0.name, $0.lock) })
        #expect(locks == [
            "v18.20.1": nil, "v20.1.0": .defaultVersion, "v20.11.0": .defaultVersion, "v22.3.0": .inUse,
            "3.11.4": .holdsEnvironments, "3.12.1": .defaultVersion,
        ])
        #expect(throws: SafetyViolation.outsideAllowedLocations) {
            try safety.cleanableFile(at: home.appending(path: ".nvm/versions/node/notes"), scope: .toolchain)
        }
    }

    @Test(arguments: [("lts/*", "v20.1.0"), ("node", "v22.3.0"), ("../secret", "v22.3.0")])
    func followsNodeAliases(alias: String, expected: String) async throws {
        let nvm = sandbox.layout.home.appending(path: ".nvm")
        for version in ["v20.1.0", "v22.3.0"] { try sandbox.makeDirectory(nvm.appending(path: "versions/node/\(version)")) }
        for (name, target) in ["default": alias, "lts/*": "lts/iron", "lts/iron": "v20.1.0"] {
            try sandbox.makeFile(nvm.appending(path: "alias/\(name)"), contents: Data("\(target)\n".utf8))
        }
        try sandbox.makeFile(nvm.appending(path: "secret"), contents: Data("v20.1.0\n".utf8))
        let versions = await ToolchainInventory(safety: SafetyGuard(layout: sandbox.layout), runningExecutables: { [] }).scan()
        #expect(versions.filter { $0.lock == .defaultVersion }.map(\.name) == [expected])
    }

    @Test func parsesPodmanUsage() {
        let output = #"[{"Type":"Images","Total":3,"Size":"1.2GB","Reclaimable":"800MB (66%)"},{"Type":"Local Volumes","Size":"0B","Reclaimable":"0B (0%)"}]"#
        #expect(ContainerService.parseUsage(Data(output.utf8)).map(\.resource) == [.images, .volumes])
    }
}
