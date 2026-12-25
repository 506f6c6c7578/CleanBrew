import Foundation

@MainActor
package final class ApplicationWatcher {
    private static let settlingDelay: Duration = .seconds(10)

    private let directories: [URL]
    private let onChange: @MainActor () async -> Void
    private var sources: [any DispatchSourceFileSystemObject] = []
    private var pendingChange: Task<Void, Never>?

    package init(directories: [URL], onChange: @escaping @MainActor () async -> Void) {
        self.directories = directories
        self.onChange = onChange
    }

    package func start() {
        guard sources.isEmpty else { return }
        sources = directories.compactMap(makeSource)
    }

    package func stop() {
        pendingChange?.cancel()
        sources.forEach { $0.cancel() }
        sources = []
    }

    package nonisolated static func removedApplications(
        among known: [InstalledApp],
        runtime: any ApplicationRuntime
    ) -> [InstalledApp] {
        known.filter { app in
            !FileInspector.exists(app.identity.bundleURL.path)
                && runtime.installedLocations(ofIdentifier: app.identity.bundleIdentifier).isEmpty
        }
    }

    private func makeSource(for directory: URL) -> (any DispatchSourceFileSystemObject)? {
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleChange() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private func scheduleChange() {
        pendingChange?.cancel()
        pendingChange = Task { [onChange] in
            try? await Task.sleep(for: Self.settlingDelay)
            guard !Task.isCancelled else { return }
            await onChange()
        }
    }
}
