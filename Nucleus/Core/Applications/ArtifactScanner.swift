import Foundation

package struct ArtifactScanner: Sendable {
    private struct Candidate {
        let url: URL
        let entry: LibraryEntry?
        var evidence: Evidence?
        var declaringCask: String?
    }

    private struct Assessment {
        let evidence: Evidence
        let confidence: Confidence
        let sharedWith: [String]
    }

    private let safety: SafetyGuard
    private let runtime: any ApplicationRuntime
    private let reader: LibraryReader

    package init(safety: SafetyGuard, runtime: any ApplicationRuntime, hasFullDiskAccess: Bool) {
        self.safety = safety
        self.runtime = runtime
        reader = LibraryReader(layout: safety.layout, hasFullDiskAccess: hasFullDiskAccess)
    }

    package func scan(
        _ app: AppIdentity,
        brew: BrewInventory,
        index: OwnershipIndex,
        progress: WorkProgress? = nil
    ) async -> [ArtifactItem] {
        guard (try? safety.validateIdentifier(app.bundleIdentifier)) != nil else { return [] }
        let cask = brew.cask(providing: app)
        let otherDeclarations = declarations(of: brew.casks.filter { $0.id != cask?.id })
        let candidates = await candidates(for: app, cask: cask)

        return await candidates.concurrentCompactMap(progress: progress) { candidate in
            item(for: candidate, app: app, index: index, otherDeclarations: otherDeclarations)
        }
        .sorted { ($0.confidence, $1.url.path) > ($1.confidence, $0.url.path) }
    }

    private func candidates(for app: AppIdentity, cask: BrewPackage?) async -> [Candidate] {
        let profile = OwnershipProfile(app)
        let matches = await safety.layout.scanDirectories.concurrentCompactMap { [reader] directory in
            reader.entries(in: directory).compactMap { entry in
                profile.evidence(for: entry.name, in: directory, launch: entry.launch)
                    .map { Candidate(url: entry.url, entry: entry, evidence: $0) }
            }
        }
        var candidates = Dictionary(matches.joined().map { (Self.key($0.url), $0) }) { first, _ in first }

        for url in cask?.residualPaths.flatMap(reader.expand) ?? [] {
            let key = Self.key(url)
            var candidate = candidates[key] ?? Candidate(url: url, entry: reader.entry(at: url))
            candidate.declaringCask = cask?.token
            candidates[key] = candidate
        }
        return Array(candidates.values)
    }

    private func item(
        for candidate: Candidate,
        app: AppIdentity,
        index: OwnershipIndex,
        otherDeclarations: [String: Set<String>]
    ) -> ArtifactItem? {
        guard let assessment = assess(candidate, app: app, index: index, otherDeclarations: otherDeclarations) else {
            return nil
        }
        let scope: CleaningScope = candidate.entry == nil ? .declaredPath : .libraryEntry
        guard let file = try? safety.cleanableFile(at: candidate.url, scope: scope) else { return nil }
        return ArtifactItem(
            file: file,
            locationName: candidate.entry?.directory.displayName ?? abbreviated(candidate.url.deletingLastPathComponent()),
            confidence: assessment.confidence,
            evidence: assessment.evidence,
            sharedWith: assessment.sharedWith,
            size: reader.size(of: candidate.url)
        )
    }

    private func assess(
        _ candidate: Candidate,
        app: AppIdentity,
        index: OwnershipIndex,
        otherDeclarations: [String: Set<String>]
    ) -> Assessment? {
        let claims = candidate.entry.map {
            index.claims(for: $0.name, in: $0.directory, launch: $0.launch, excluding: app)
        } ?? []
        let strongest = claims.map(\.evidence.confidence).max()
        let declarers = otherDeclarations[Self.key(candidate.url), default: []]

        func owners(from minimum: Confidence) -> [String] {
            Set(claims.filter { $0.evidence.confidence >= minimum }.map(\.app.displayName)).union(declarers).sorted()
        }

        if let evidence = candidate.evidence, evidence.confidence == .exact {
            return Assessment(evidence: evidence, confidence: .exact, sharedWith: owners(from: .exact))
        }
        if let token = candidate.declaringCask {
            let shared = owners(from: .probable)
            let isVendorShared = shared.isEmpty && strongest != nil
            return Assessment(
                evidence: .caskDeclaration(token: token),
                confidence: isVendorShared ? .weak : .exact,
                sharedWith: shared
            )
        }
        guard let evidence = candidate.evidence, strongest != .exact else { return nil }
        if evidence.confidence == .probable {
            return Assessment(
                evidence: evidence,
                confidence: strongest == .weak ? .weak : .probable,
                sharedWith: owners(from: .probable)
            )
        }
        guard claims.isEmpty, declarers.isEmpty, !isUsedElsewhere(candidate, app: app) else { return nil }
        return Assessment(evidence: evidence, confidence: .weak, sharedWith: [])
    }

    private func isUsedElsewhere(_ candidate: Candidate, app: AppIdentity) -> Bool {
        guard let identifier = candidate.entry?.name.identifier else { return false }
        return runtime.installedLocations(ofIdentifier: identifier.rawValue).contains {
            $0.path != app.bundleURL.path && !FileInspector.isPath($0.path, inside: app.bundleURL.path)
        }
    }

    private func declarations(of casks: [BrewPackage]) -> [String: Set<String>] {
        casks.reduce(into: [:]) { result, cask in
            for url in cask.residualPaths.flatMap(reader.expand) {
                result[Self.key(url), default: []].insert(cask.name)
            }
        }
    }

    private func abbreviated(_ url: URL) -> String {
        let home = safety.layout.home.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }

    private static func key(_ url: URL) -> String {
        url.path.lowercased()
    }
}
