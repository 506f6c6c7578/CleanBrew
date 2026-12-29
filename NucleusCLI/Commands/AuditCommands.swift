import Foundation
import NucleusCore

struct AuditCommands {
    let context: Context

    func review() async throws {
        let review = try await currentReview()
        for finding in review.findings { Terminal.printColumns(String(localized: finding.severity.label), finding.title, finding.detail) }
        if review.findings.isEmpty { print(String(localized: "Rien à signaler.")) }
        if !review.unverified.isEmpty { print(String(localized: "Non vérifié : \(review.unverified.formatted(.list(type: .and)))")) }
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
        let missing = String(localized: "Aucune information")
        let permissions = trust.permissions.map { $0.isEmpty ? String(localized: "aucun") : $0.map { String(localized: $0.title) }.joined(separator: ", ") }
        Terminal.printColumns(String(localized: "Application"), app.identity.displayName, app.version ?? "", app.identity.bundleURL.path)
        Terminal.printColumns(String(localized: "Éditeur"), trust.signature.authority ?? missing, trust.signature.teamIdentifier ?? "")
        Terminal.printColumns(String(localized: "Signature"), String(localized: trust.signature.trust.label), String(localized: trust.signature.trust.explanation))
        Terminal.printColumns(String(localized: "Origine"), app.source.label, trust.quarantine?.origin ?? missing)
        Terminal.printColumns(String(localized: "Accès sensibles accordés"), permissions ?? String(localized: "non accessibles sans l'accès complet au disque"))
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
        Terminal.printColumns(String(localized: "Rosetta"), inventory.isRosettaInstalled ? String(localized: "installé") : String(localized: "non installé"))
        for item in software {
            Terminal.printColumns(String(localized: item.support.label), String(localized: item.kind.label), item.name, item.url.path)
        }
        if software.isEmpty { print(String(localized: "Tous vos logiciels sont prévus pour Apple Silicon.")) }
    }

    func protections() async {
        for check in await ProtectionService().checks() {
            Terminal.printColumns(String(localized: check.level.label), String(localized: check.kind.title), check.detail)
        }
    }

    func crashes() async {
        let progress = WorkProgress()
        let programs = await Terminal.tracking(progress) { await CrashReportService().programs(progress: progress) }.filter { !$0.isFromMacOS }
        for program in programs {
            let cause = program.reports.first.map { String(localized: $0.cause.label) } ?? ""
            Terminal.printColumns("\(program.reports.count)", program.lastDate.formatted(.iso8601.year().month().day()), program.name, cause)
        }
        if programs.isEmpty { print(String(localized: "Aucun plantage enregistré.")) }
    }

    func repositories() async {
        let inventory = RepositoryInventory(safety: context.safety)
        guard inventory.isGitInstalled else { return print(String(localized: "Git est introuvable.")) }
        let progress = WorkProgress()
        let repositories = await Terminal.tracking(progress) { await inventory.scan(progress: progress) }
        for repository in repositories {
            let details = repository.details.isEmpty ? String(localized: "à jour") : repository.details.joined(separator: ", ")
            Terminal.printColumns(repository.branch ?? "-", repository.url.path, details)
        }
        if repositories.isEmpty { print(String(localized: "Aucun dépôt Git.")) }
    }

    func models() async {
        let progress = WorkProgress()
        let models = await Terminal.tracking(progress) { await AIModelInventory(safety: context.safety).scan(progress: progress) }
        for model in models { Terminal.printColumns(Terminal.size(model.size), model.library.title, model.name) }
        if models.isEmpty { print(String(localized: "Aucun modèle d'IA.")) }
    }
}
