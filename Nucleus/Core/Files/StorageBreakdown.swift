import Foundation

package struct StorageBreakdown: Hashable, Sendable {
    package enum Category: CaseIterable, Sendable {
        case applications
        case personalFiles
        case applicationData
        case otherFolders
        case remainder
    }

    package struct Part: Hashable, Identifiable, Sendable {
        package let category: Category
        package let size: Int64

        package var id: Category { category }
    }

    package let parts: [Part]
    package let isPartial: Bool

    package static func measure(layout: FileSystemLayout = .system, progress: WorkProgress? = nil) async throws -> StorageBreakdown {
        let scanner = DiskScanner(layout: layout)
        async let applications = scanner.scan(layout.root.appending(path: "Applications"))
        let home = try await scanner.scan(layout.home, progress: progress)
        return try await StorageBreakdown(applications: applications, home: home, capacity: .current(of: layout.home))
    }

    init(applications: DiskScan, home: DiskScan, capacity: VolumeCapacity?) {
        let personal = Set(SafetyGuard.duplicateFolders + ["Public"])
        var sizes: [Category: Int64] = [.applications: applications.root.size]
        for folder in home.root.children {
            let category: Category = switch folder.name {
            case "Applications": .applications
            case "Library": .applicationData
            case let name where personal.contains(name): .personalFiles
            default: .otherFolders
            }
            sizes[category, default: 0] += folder.size
        }
        if let capacity { sizes[.remainder] = max(0, capacity.total - capacity.available - sizes.values.reduce(0, +)) }
        parts = Category.allCases.compactMap { category in
            sizes[category].flatMap { $0 > 0 ? Part(category: category, size: $0) : nil }
        }
        isPartial = applications.unreadableCount + home.unreadableCount > 0
    }
}
