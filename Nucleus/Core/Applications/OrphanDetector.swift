import Foundation

package struct OrphanDetector: Sendable {
    private static let recentActivity: TimeInterval = 30 * 24 * 3600
    private static let knownFrameworks: [ReverseDomainIdentifier] = [
        "com.android", "com.crashlytics", "com.google.firebase", "com.google.gmp", "com.plausiblelabs.crashreporter", "com.onevcat.kingfisher",
        "com.hackemist", "com.microsoft.appcenter", "com.tcltk", "io.fabric", "io.realm", "io.sentry",
        "org.alamofire", "org.cocoapods", "org.llvm", "org.python", "org.qt-project", "org.sparkle-project",
        "org.swift", "org.webkit", "org.chromium", "org.gnu", "org.openssh", "com.openssh", "net.java", "com.oracle.java",
        "com.adobe.flashplayer", "org.cups", "org.x", "org.xquartz", "org.nodejs", "org.golang", "org.rust-lang",
    ].compactMap(ReverseDomainIdentifier.init)

    private let safety: SafetyGuard
    private let runtime: any ApplicationRuntime
    private let reader: LibraryReader

    package init(safety: SafetyGuard, runtime: any ApplicationRuntime, hasFullDiskAccess: Bool) {
        self.safety = safety
        self.runtime = runtime
        reader = LibraryReader(layout: safety.layout, hasFullDiskAccess: hasFullDiskAccess)
    }

    package func scan(brew: BrewInventory, index: OwnershipIndex, now: Date = .now, progress: WorkProgress? = nil) async -> [OrphanItem] {
        let declared = Set(brew.casks.flatMap(\.residualPaths).flatMap(reader.expand).map { $0.path.lowercased() })
        let launchIdentifiers = activeLaunchIdentifiers()
        let entries = LibraryLocation.orphanLocations.flatMap {
            reader.entries(in: safety.layout.directory(for: $0, isShared: false))
        }

        return await entries.concurrentCompactMap(progress: progress) { entry in
            guard let identifier = entry.name.identifier, identifier.hasConventionalDomain,
                  !declared.contains(entry.url.path.lowercased()),
                  !isKnown(identifier, index: index, launchIdentifiers: launchIdentifiers),
                  let file = try? safety.cleanableFile(at: entry.url, scope: .libraryEntry)
            else { return nil }
            return OrphanItem(
                file: file,
                locationName: entry.directory.displayName,
                identifier: identifier.rawValue,
                doubt: doubt(about: entry, index: index, now: now),
                size: reader.size(of: entry.url)
            )
        }
        .sorted { ($0.confidence, $1.identifier.lowercased()) > ($1.confidence, $0.identifier.lowercased()) }
    }

    private func isKnown(
        _ identifier: ReverseDomainIdentifier,
        index: OwnershipIndex,
        launchIdentifiers: [ReverseDomainIdentifier]
    ) -> Bool {
        Self.knownFrameworks.contains { identifier == $0 || identifier.isDescendant(of: $0) }
            || index.recognizes(identifier)
            || launchIdentifiers.contains(where: identifier.isRelated)
            || isRegistered(identifier)
    }

    private func isRegistered(_ identifier: ReverseDomainIdentifier) -> Bool {
        let components = identifier.rawValue.split(separator: ".")
        return (min(3, components.count) ... components.count).contains { length in
            !runtime.installedLocations(ofIdentifier: components.prefix(length).joined(separator: ".")).isEmpty
        }
    }

    private func activeLaunchIdentifiers() -> [ReverseDomainIdentifier] {
        safety.layout.scanDirectories
            .filter(\.location.holdsLaunchItems)
            .flatMap(reader.entries)
            .compactMap(\.launch)
            .filter { !$0.isProgramMissing }
            .compactMap { ReverseDomainIdentifier($0.label) }
    }

    private func doubt(about entry: LibraryEntry, index: OwnershipIndex, now: Date) -> OrphanItem.Doubt? {
        if let claim = index.claims(for: entry.name, in: entry.directory).first {
            return .vendorInstalled(claim.app.displayName)
        }
        let isInspectable = reader.hasFullDiskAccess || !entry.directory.location.requiresFullDiskAccess
        guard isInspectable, let date = FileInspector.latestModification(of: entry.url),
              now.timeIntervalSince(date) < Self.recentActivity
        else { return nil }
        return .recentlyModified(date)
    }
}
