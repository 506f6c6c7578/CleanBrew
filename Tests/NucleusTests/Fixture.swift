import Foundation
@testable import Nucleus
@testable import NucleusCore
import TestSupport

@MainActor
final class Fixture {
    let sandbox: Sandbox
    let defaults: UserDefaults
    let state: AppState
    private let suite = "NucleusTests-\(UUID().uuidString)"

    init(isDryRun: Bool = false, brew: HomebrewService? = nil) throws {
        sandbox = try Sandbox()
        guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.coderInvalidValue) }
        self.defaults = defaults
        let settings = SettingsStore(defaults: defaults)
        settings.watchesRemovals = false
        settings.isDryRun = isDryRun
        state = AppState(
            settings: settings, layout: sandbox.layout, brew: brew ?? HomebrewService(executable: nil, runner: RecordingRunner()),
            runtime: StubRuntime(), trash: FolderTrash(directory: sandbox.trashDirectory)
        )
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func makeFiles(_ files: [String: Int64]) throws -> [LargeFile] {
        try files.map { path, size in
            let url = try sandbox.makeFile(sandbox.layout.home.appending(path: path))
            guard let fingerprint = FileInspector.fingerprint(of: url.path) else { throw CocoaError(.fileNoSuchFile) }
            return LargeFile(file: CleanableFile(url: url, fingerprint: fingerprint, scope: .personalFile), kind: LargeFile.Kind(fileExtension: url.pathExtension), size: size, dateAdded: nil)
        }
        .sorted { $0.id < $1.id }
    }
}
