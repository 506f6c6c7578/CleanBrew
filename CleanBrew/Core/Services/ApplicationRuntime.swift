import AppKit

package protocol ApplicationRuntime: Sendable {
    func isRunning(_ app: AppIdentity) -> Bool
    func quit(_ app: AppIdentity) async -> Bool
    func installedLocations(ofIdentifier identifier: String) -> [URL]
}

package struct SystemApplicationRuntime: ApplicationRuntime {
    private static let quitTimeout: Duration = .seconds(10)

    package init() {}

    package func isRunning(_ app: AppIdentity) -> Bool {
        !instances(of: app).isEmpty
    }

    package func quit(_ app: AppIdentity) async -> Bool {
        instances(of: app).forEach { $0.terminate() }
        let deadline = ContinuousClock.now + Self.quitTimeout
        while isRunning(app), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { break }
        }
        return !isRunning(app)
    }

    package func installedLocations(ofIdentifier identifier: String) -> [URL] {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: identifier).filter { url in
            !url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" } && FileInspector.exists(url.path)
        }
    }

    private func instances(of app: AppIdentity) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier).filter {
            !$0.isTerminated && ($0.bundleURL.map { $0.path == app.bundleURL.path } ?? true)
        }
    }
}
