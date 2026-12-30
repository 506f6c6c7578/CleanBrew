import Foundation
import NucleusCore

struct InventoryCommands {
    let context: Context
    let output: Output

    func status() async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let (applicationCaches, developerCaches) = await context.caches(inventory, catalog)
        let sizes = Dictionary(applicationCaches.map { ($0.id, $0.size) } + developerCaches.map { ($0.id, $0.size) }) { first, _ in first }
        let caches = sizes.values.reduce(0, +)
        let capacity = VolumeCapacity.current()
        let lastUpdate = await context.brew.lastUpdate()
        try output.write(.object([
            "availableBytes": JSONField(capacity?.available), "totalBytes": JSONField(capacity?.total), "cacheBytes": .integer(caches),
            "applicationCount": JSONField(catalog.applications.count), "outdatedPackageCount": JSONField(inventory.outdated.count),
            "lastHomebrewUpdate": JSONField(lastUpdate),
            "hasFullDiskAccess": .boolean(context.hasFullDiskAccess), "isSimulation": .boolean(context.preferences.isDryRun),
        ])) {
            if let capacity { Terminal.printColumns(String(localized: "Espace disponible"), Terminal.size(capacity.available)) }
            Terminal.printColumns(String(localized: "Caches"), Terminal.size(caches))
            Terminal.printColumns(String(localized: "Applications"), "\(catalog.applications.count)")
            Terminal.printColumns(String(localized: "Mises à jour Homebrew"), "\(inventory.outdated.count)")
            if let lastUpdate { Terminal.printColumns(String(localized: "Dernière recherche Homebrew"), Self.moment(lastUpdate)) }
            Terminal.printColumns(String(localized: "Accès complet au disque du terminal"), Self.answer(context.hasFullDiskAccess))
            Terminal.printColumns(String(localized: "Mode simulation"), Self.answer(context.preferences.isDryRun))
            if !context.hasFullDiskAccess {
                print("\n" + String(localized: "macOS accorde cet accès application par application : celui de Nucleus ne s'étend pas au terminal. Sans lui, les analyses du terminal peuvent être incomplètes."))
            }
        }
    }

    func applications() async throws {
        let applications = await context.catalog(try await context.inventory()).applications
        try output.list(applications) { [$0.source.label, $0.identity.displayName, $0.identity.bundleIdentifier] } json: { app in
            [
                "name": .text(app.identity.displayName), "identifier": .text(app.identity.bundleIdentifier), "version": JSONField(app.version),
                "source": .text(app.source.key), "path": .text(app.identity.bundleURL.path), "lastUsed": JSONField(app.lastUsed),
            ]
        }
    }

    func artifacts(of name: String) async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let app = try catalog.application(named: name)
        let progress = WorkProgress()
        let artifacts = await Terminal.tracking(progress) {
            await context.scanner.scan(app.identity, brew: inventory, index: catalog.index, progress: progress)
        }
        try output.list(artifacts) { item in
            let sharing = item.isLocked ? " [\(String(localized: "partagé avec \(item.sharedWith.joined(separator: ", "))"))]" : ""
            return [item.confidence.percentage, item.url.path, String(localized: item.evidence.explanation) + sharing]
        } json: { item in
            [
                "path": .text(item.url.path), "confidence": JSONField(item.confidence.rawValue), "sizeBytes": JSONField(item.size),
                "evidence": .text(String(localized: item.evidence.explanation)), "sharedWith": JSONField(item.sharedWith),
            ]
        }
    }

    func orphans() async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let progress = WorkProgress()
        let orphans = await Terminal.tracking(progress) {
            await context.orphanDetector.scan(brew: inventory, index: catalog.index, progress: progress)
        }
        try output.list(orphans) { [$0.confidence.percentage, $0.file.url.path, $0.doubt.map { "\($0)" } ?? ""] } json: { item in
            ["path": .text(item.file.url.path), "confidence": JSONField(item.confidence.rawValue), "sizeBytes": JSONField(item.size)]
        }
    }

    func projects() async throws {
        let progress = WorkProgress()
        let artifacts = await Terminal.tracking(progress) {
            await ProjectArtifactInventory(safety: context.safety).scan(progress: progress)
        }
        try output.list(artifacts) { item in
            [Terminal.size(item.size), item.lastActivity?.formatted(.iso8601.year().month().day()) ?? "", item.file.url.path]
        } json: { item in
            [
                "path": .text(item.file.url.path), "kind": .text(item.artifact.rawValue), "sizeBytes": .integer(item.size),
                "lastActivity": JSONField(item.lastActivity),
            ]
        }
    }

    func packages() async throws {
        let inventory = try await context.inventory()
        let lastUpdate = await context.brew.lastUpdate()
        try output.write(.object([
            "formulae": JSONField(inventory.formulae.map(\.token)), "casks": JSONField(inventory.casks.map(\.token)),
            "outdated": .list(inventory.outdated.map { package in
                .object([
                    "name": .text(package.token), "kind": .text(package.kind.rawValue), "installedVersion": .text(package.installedVersion),
                    "latestVersion": .text(package.latestVersion),
                ])
            }),
            "lastHomebrewUpdate": JSONField(lastUpdate),
        ])) {
            print("\(inventory.formulae.count) formulae, \(inventory.casks.count) casks")
            if let lastUpdate { print(String(localized: "Dernière recherche : \(Self.moment(lastUpdate))")) }
            for package in inventory.outdated { Terminal.printColumns(package.token, package.installedVersion, package.latestVersion) }
        }
    }

    func log(matching search: String) async throws {
        let records = await Context.log.records().filter { $0.matches(search) }
        try output.write(.list(records.reversed().map { $0.json() })) {
            print(records.isEmpty ? String(localized: "Aucune opération enregistrée.") : LogReport.text(of: records.reversed()))
        }
    }

    private static func moment(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private static func answer(_ value: Bool) -> String {
        value ? String(localized: "oui") : String(localized: "non")
    }
}

private extension AppSource {
    var key: String {
        switch self {
        case .homebrew: "homebrew"
        case .appStore: "appStore"
        case .manual: "manual"
        }
    }
}
