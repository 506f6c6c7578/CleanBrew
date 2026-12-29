import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ContainerTests {
    private static let identifier = String(repeating: "a1", count: 32)
    private static let docker = """
    {"ID":"\(identifier)","Names":"site-web","Image":"nginx:1.27","State":"exited","Status":"Exited (0) 2 hours ago","Ports":""}
    {"ID":"b2b2b2b2b2b2","Names":"base","Image":"postgres:17","State":"running","Status":"Up 3 hours","Ports":"127.0.0.1:5432->5432/tcp"}
    """
    private static let podman = """
    [{"Id":"c3c3c3c3c3c3","Names":["cache"],"Image":"redis:8","State":"Running","Status":"Up 1 hour",
      "Ports":[{"host_ip":"","container_port":6379,"host_port":6380,"range":1,"protocol":"tcp"}]}]
    """

    private func service(_ runner: any CommandRunning) -> ContainerService {
        ContainerService(engine: .docker, executable: URL(filePath: "/usr/local/bin/docker"), runner: runner)
    }

    private func container(_ id: String = identifier) -> Container {
        Container(id: id, name: "site-web", image: "nginx", state: .running, status: "", ports: "")
    }

    @Test func readsTheContainersOfDocker() {
        let containers = ContainerService.parseContainers(Data(Self.docker.utf8))
        #expect(containers.map(\.name) == ["base", "site-web"])
        #expect(containers.map(\.state) == [.running, .exited])
        #expect(containers.map(\.ports) == ["127.0.0.1:5432->5432/tcp", ""])
    }

    @Test func readsTheContainersOfPodman() {
        let containers = ContainerService.parseContainers(Data(Self.podman.utf8))
        #expect(containers.map(\.name) == ["cache"])
        #expect(containers.map(\.state) == [.running])
        #expect(containers.map(\.ports) == ["0.0.0.0:6380->6379/tcp"])
    }

    @Test func distinguishesAnEmptyListFromASilentEngine() async {
        let empty = await service(RecordingRunner()).containers()
        let silent = await service(RecordingRunner { _ in CommandResult(status: 1) }).containers()
        #expect(empty?.containers == [])
        #expect(silent != nil && silent?.containers == nil)
    }

    @Test func sortsTheMessagesAndHidesSecrets() async throws {
        let runner = RecordingRunner { _ in
            CommandResult(
                output: Data("2026-01-01T10:00:00.1Z Prêt\n2026-01-01T10:00:02.1Z PASSWORD=azerty123\n".utf8),
                error: Data("2026-01-01T10:00:01.1Z Attention\n".utf8)
            )
        }
        let lines = try await service(runner).logs(of: container())
        #expect(lines.map(\.text).prefix(2) == ["Prêt", "Attention"])
        #expect(lines.count == 3)
        #expect(!lines.contains { $0.text.contains("azerty123") })
        #expect(runner.commands.allSatisfy { $0.timeout != nil && $0.arguments.last == Self.identifier })
    }

    @Test(arguments: ["--help", "", "site web", "../a1b2c3d4e5f6"])
    func refusesAnUnexpectedIdentifier(id: String) async {
        let runner = RecordingRunner()
        await #expect(throws: ContainerError.self) { try await service(runner).logs(of: container(id)) }
        #expect(runner.commands.isEmpty)
    }
}
