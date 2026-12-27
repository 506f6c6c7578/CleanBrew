import Foundation

package struct LaunchItemTracker: Sendable {
    private let layout: FileSystemLayout
    private var knownPaths: Set<String> = []

    package init(layout: FileSystemLayout = .system) {
        self.layout = layout
    }

    package mutating func acknowledgeAll() {
        knownPaths = installedPaths()
    }

    package mutating func forgetRemoved() {
        knownPaths.formIntersection(installedPaths())
    }

    package mutating func takeAdded() -> Set<String> {
        let installed = installedPaths()
        defer { knownPaths = installed }
        return installed.subtracting(knownPaths)
    }

    private func installedPaths() -> Set<String> {
        let files = LaunchItemService.directories(in: layout).flatMap { FileInspector.children(of: $0.url) }
        return Set(files.filter { LaunchDefinition(url: $0) != nil }.map(\.path))
    }
}
