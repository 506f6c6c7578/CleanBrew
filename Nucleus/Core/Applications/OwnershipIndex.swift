import Foundation

package struct OwnershipProfile: Sendable {
    package let app: AppIdentity

    private let identifier: ReverseDomainIdentifier?
    private let childIdentifiers: Set<ReverseDomainIdentifier>
    private let siblingIdentifiers: Set<ReverseDomainIdentifier>
    private let groups: Set<String>
    private let names: Set<String>
    private let vendorName: String?

    private static let genericNames: Set<String> = [
        "agent", "app", "application", "applications", "daemon", "default", "desktop", "electron", "helper",
        "install", "installer", "launcher", "main", "plugin", "plugins", "service", "services", "setup",
        "uninstall", "uninstaller", "update", "updater", "node", "java", "python", "temp", "cache", "caches",
    ]

    package init(_ app: AppIdentity) {
        self.app = app
        let identifier = ReverseDomainIdentifier(app.bundleIdentifier)
        let embedded = Set(app.embeddedIdentifiers.compactMap(ReverseDomainIdentifier.init))
        let privileged = Set(app.privilegedIdentifiers.compactMap(ReverseDomainIdentifier.init))
        self.identifier = identifier
        childIdentifiers = embedded.filter { child in identifier.map(child.isDescendant) ?? false }.union(privileged)
        siblingIdentifiers = embedded.subtracting(childIdentifiers).filter { sibling in
            identifier.map { sibling != $0 && sibling.sharesVendor(with: $0) } ?? false
        }
        groups = Set(app.applicationGroups.map { $0.lowercased() })
        names = Set(app.names.map { $0.lowercased() }).filter(Self.isDistinctive)
        vendorName = identifier?.vendorComponents?.last.flatMap { Self.isDistinctive($0) ? $0 : nil }
    }

    package func evidence(for entry: LibraryEntryName, in directory: ScanDirectory, launch: LaunchDefinition? = nil) -> Evidence? {
        if groups.contains(entry.fileName.lowercased()) { return .applicationGroup }
        if let launch, launch.targets(app) { return .launchProgram }
        let byIdentifier = entry.identifier.flatMap(evidence)
        if let byIdentifier, byIdentifier.confidence >= .probable { return byIdentifier }
        if directory.location.matchesNames {
            let stem = entry.stem.lowercased()
            if names.contains(stem) { return .applicationName }
            if stem == vendorName { return .vendorFolder }
        }
        if let team = entry.teamIdentifier, team == app.teamIdentifier { return .vendorIdentifier }
        return byIdentifier
    }

    package func isRelated(to candidate: ReverseDomainIdentifier) -> Bool {
        guard let identifier else { return false }
        return ([identifier] + childIdentifiers + siblingIdentifiers).contains(where: candidate.isRelated)
    }

    private func evidence(for candidate: ReverseDomainIdentifier) -> Evidence? {
        if candidate == identifier { return .bundleIdentifier }
        if childIdentifiers.contains(where: { candidate == $0 || candidate.isTechnicalDescendant(of: $0) }) {
            return .embeddedComponent
        }
        if siblingIdentifiers.contains(candidate) { return .vendorComponent }
        guard let identifier else { return nil }
        if candidate.isTechnicalDescendant(of: identifier) { return .embeddedComponent }
        if candidate.isDescendant(of: identifier) { return .undeclaredChild }
        return candidate.sharesVendor(with: identifier) ? .vendorIdentifier : nil
    }

    private static func isDistinctive(_ name: String) -> Bool {
        name.count >= SafetyGuard.minimumIdentifierLength && !genericNames.contains(name)
    }
}

package struct LaunchDefinition: Sendable {
    package let label: String
    package let program: String?
    package let arguments: [String]
    package let associatedIdentifiers: Set<String>

    package init?(url: URL) {
        guard let values = BundleReader.propertyList(at: url), let label = values["Label"] as? String else { return nil }
        self.label = label
        let command = values["ProgramArguments"] as? [String] ?? []
        program = values["Program"] as? String ?? command.first
        arguments = Array(command.dropFirst())
        let associated = values["AssociatedBundleIdentifiers"]
        associatedIdentifiers = Set(associated as? [String] ?? (associated as? String).map { [$0] } ?? [])
    }

    package func targets(_ app: AppIdentity) -> Bool {
        associatedIdentifiers.contains(app.bundleIdentifier)
            || program.map { FileInspector.isPath($0, inside: app.bundleURL.path) } ?? false
    }

    package var programSignature: AppSignature? {
        guard let program, program.hasPrefix("/"), FileManager.default.isReadableFile(atPath: program) else { return nil }
        return SignatureInspector.signature(of: URL(filePath: program))
    }

    package var isProgramMissing: Bool {
        guard let program, program.hasPrefix("/"), !program.hasPrefix("/Volumes/") else { return false }
        return !FileManager.default.fileExists(atPath: program)
    }
}

package struct OwnershipIndex: Sendable {
    package let profiles: [OwnershipProfile]

    package init(applications: [AppIdentity]) {
        profiles = applications.map(OwnershipProfile.init)
    }

    package func claims(
        for entry: LibraryEntryName,
        in directory: ScanDirectory,
        launch: LaunchDefinition? = nil,
        excluding app: AppIdentity? = nil
    ) -> [(app: AppIdentity, evidence: Evidence)] {
        profiles.compactMap { profile in
            guard profile.app.bundleURL != app?.bundleURL else { return nil }
            return profile.evidence(for: entry, in: directory, launch: launch).map { (profile.app, $0) }
        }
    }

    package func owner(of entry: LibraryEntryName, in directory: ScanDirectory, launch: LaunchDefinition? = nil) -> AppIdentity? {
        claims(for: entry, in: directory, launch: launch)
            .filter { $0.evidence.confidence >= .probable }
            .max { $0.evidence.confidence < $1.evidence.confidence }?
            .app
    }

    package func recognizes(_ identifier: ReverseDomainIdentifier) -> Bool {
        profiles.contains { $0.isRelated(to: identifier) }
    }
}
