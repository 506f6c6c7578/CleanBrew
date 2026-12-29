import Foundation
import NucleusCore

struct AuditCommands {
    let context: Context
    let output: Output

    func review() async throws {
        let review = try await currentReview()
        let findings = context.preferences.ignoredFindings.split(review.findings)
        try output.write(.object([
            "date": JSONField(review.date), "findings": .list(findings.new.map(\.json)), "ignored": .list(findings.known.map(\.json)),
            "unverified": JSONField(review.unread.map(\.key)),
        ])) {
            for finding in findings.new { Terminal.printColumns(String(localized: finding.severity.label), finding.title, finding.detail) }
            if findings.new.isEmpty { print(String(localized: "Rien à signaler.")) }
            if !findings.known.isEmpty { print(String(localized: "Points ignorés dans l'application : \(findings.known.map(\.title).formatted(.list(type: .and)))")) }
            if !review.unverified.isEmpty { print(String(localized: "Non vérifié : \(review.unverified.formatted(.list(type: .and)))")) }
        }
    }

    func report() async throws {
        let review = try await currentReview()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let records = await Context.log.records()
        print(DiagnosticReport(version: version, hasFullDiskAccess: context.hasFullDiskAccess, review: review, records: records).text, terminator: "")
    }

    func trust(named name: String) async throws {
        let app = try await context.catalog(try await context.inventory()).application(named: name)
        let trust = await ApplicationTrust.inspect(app)
        try output.write(.object([
            "name": .text(app.identity.displayName), "version": JSONField(app.version), "path": .text(app.identity.bundleURL.path),
            "publisher": JSONField(trust.signature.authority), "teamIdentifier": JSONField(trust.signature.teamIdentifier),
            "signature": .text("\(trust.signature.trust)"), "origin": JSONField(trust.quarantine?.origin),
            "permissions": trust.permissions.map { JSONField($0.map { String(localized: $0.title) }) } ?? .null,
        ])) {
            let missing = String(localized: "Aucune information")
            let permissions = trust.permissions.map { $0.isEmpty ? String(localized: "aucun") : $0.map { String(localized: $0.title) }.joined(separator: ", ") }
            Terminal.printColumns(String(localized: "Application"), app.identity.displayName, app.version ?? "", app.identity.bundleURL.path)
            Terminal.printColumns(String(localized: "Éditeur"), trust.signature.authority ?? missing, trust.signature.teamIdentifier ?? "")
            Terminal.printColumns(String(localized: "Signature"), String(localized: trust.signature.trust.label), String(localized: trust.signature.trust.explanation))
            Terminal.printColumns(String(localized: "Origine"), app.source.label, trust.quarantine?.origin ?? missing)
            Terminal.printColumns(String(localized: "Accès sensibles accordés"), permissions ?? String(localized: "non accessibles sans l'accès complet au disque"))
        }
    }

    private func currentReview() async throws -> Review {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let progress = WorkProgress()
        return await Terminal.tracking(progress) {
            await ReviewService(safety: context.safety, launchItems: context.launchItems).review(catalog: catalog, inventory: inventory, progress: progress)
        }
    }

    func architectures() async throws {
        let applications = await context.catalog(try await context.inventory()).applications
        let inventory = ArchitectureInventory()
        let progress = WorkProgress()
        let software = await Terminal.tracking(progress) { await inventory.scan(applications: applications, progress: progress) }.filter(\.support.needsUpdate)
        try output.write(.object([
            "isRosettaInstalled": .boolean(inventory.isRosettaInstalled),
            "software": .list(software.map { item in
                .object(["name": .text(item.name), "kind": .text(item.kind.rawValue), "support": .text("\(item.support)"), "path": .text(item.url.path)])
            }),
        ])) {
            Terminal.printColumns(String(localized: "Rosetta"), inventory.isRosettaInstalled ? String(localized: "installé") : String(localized: "non installé"))
            for item in software {
                Terminal.printColumns(String(localized: item.support.label), String(localized: item.kind.label), item.name, item.url.path)
            }
            if software.isEmpty { print(String(localized: "Tous vos logiciels sont prévus pour Apple Silicon.")) }
        }
    }

    func protections() async throws {
        let memory = context.preferences.ignoredFindings
        try output.list(await ProtectionService().checks()) { check in
            [String(localized: check.level.label), String(localized: check.kind.title), check.detail]
                + (memory.covers(check) ? [String(localized: "point ignoré")] : [])
        } json: { check in
            [
                "id": .text(check.kind.rawValue), "level": .text("\(check.level)"), "title": .text(String(localized: check.kind.title)),
                "detail": .text(check.detail), "isIgnored": .boolean(memory.covers(check)),
            ]
        }
    }

    func crashes() async throws {
        let progress = WorkProgress()
        let programs = await Terminal.tracking(progress) { await CrashReportService().programs(progress: progress) }.filter { !$0.isFromMacOS }
        try output.list(programs, empty: String(localized: "Aucun plantage enregistré.")) { program in
            let cause = program.reports.first.map { String(localized: $0.cause.label) } ?? ""
            return ["\(program.reports.count)", program.lastDate.formatted(.iso8601.year().month().day()), program.name, cause]
        } json: { program in
            [
                "name": .text(program.name), "count": JSONField(program.reports.count), "lastDate": JSONField(program.lastDate),
                "lastCause": JSONField(program.reports.first.map { "\($0.cause)" }), "path": JSONField(program.location?.path),
            ]
        }
    }

    func repositories() async throws {
        let inventory = RepositoryInventory(safety: context.safety)
        guard inventory.isGitInstalled else { throw InvocationError.missingGit }
        let progress = WorkProgress()
        let repositories = await Terminal.tracking(progress) { await inventory.scan(progress: progress) }
        try output.list(repositories, empty: String(localized: "Aucun dépôt Git.")) { repository in
            let details = repository.details.isEmpty ? String(localized: "à jour") : repository.details.joined(separator: ", ")
            return [repository.branch ?? "-", repository.url.path, details]
        } json: { repository in
            [
                "path": .text(repository.url.path), "branch": JSONField(repository.branch), "changedFiles": JSONField(repository.changedFiles),
                "untrackedFiles": JSONField(repository.untrackedFiles), "unpushedCommits": JSONField(repository.unpushedCommits),
                "stashes": JSONField(repository.stashes), "hasRemote": .boolean(repository.hasRemote), "lastCommit": JSONField(repository.lastCommit),
                "problem": JSONField(repository.problem.map { "\($0)" }),
            ]
        }
    }

    func models() async throws {
        let progress = WorkProgress()
        let models = await Terminal.tracking(progress) { await AIModelInventory(safety: context.safety).scan(progress: progress) }
        try output.list(models, empty: String(localized: "Aucun modèle d'IA.")) { [Terminal.size($0.size), $0.library.title, $0.name] } json: { model in
            ["name": .text(model.name), "library": .text(model.library.rawValue), "sizeBytes": .integer(model.size), "path": .text(model.file.url.path)]
        }
    }
}
