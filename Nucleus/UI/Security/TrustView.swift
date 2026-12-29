import NucleusCore
import SwiftUI

struct TrustView<Verification: View>: View {
    @Environment(\.dismiss) private var dismiss
    @State private var trust: ApplicationTrust?
    let app: InstalledApp
    @ViewBuilder let verification: Verification

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                AppIcon(url: app.identity.bundleURL, length: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.identity.displayName).font(.title3.weight(.semibold))
                    Text(app.identity.bundleURL.abbreviatedPath)
                        .font(.technical)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if let trust { Badge(text: trust.signature.trust.label, color: trust.signature.trust.color) }
            }
            .padding(16)
            Divider()
            Form { if let trust { details(of: trust) } }
                .formStyle(.grouped)
                .loading(trust == nil ? Activity(title: "Lecture de l'application...") : nil)
            Divider()
            HStack {
                FinderButton(url: app.identity.bundleURL)
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 580, height: 640)
        .task { trust = await ApplicationTrust.inspect(app) }
    }

    @ViewBuilder
    private func details(of trust: ApplicationTrust) -> some View {
        Section("Éditeur et signature") {
            row("Éditeur", trust.signature.authority)
            row("Identifiant d'équipe", trust.signature.teamIdentifier, isTechnical: true)
            row("Identifiant de l'application", app.identity.bundleIdentifier, isTechnical: true)
            row("Version", app.version)
            LabeledContent {
                Text(trust.signature.trust.label).foregroundStyle(trust.signature.trust.color)
            } label: {
                Text("Signature")
                Text(trust.signature.trust.explanation)
            }
            if trust.signature.trust != .apple {
                LabeledContent {
                    Text(trust.signature.hasHardenedRuntime ? "Active" : "Absente")
                } label: {
                    Text("Protection renforcée")
                    Text("Le « hardened runtime » limite l'injection de code dans l'app.")
                }
            }
            LabeledContent {
                verification
            } label: {
                Text("Fichiers de l'application")
                Text("Relit tous ses fichiers et les compare à la signature.")
            }
        }
        Section("Origine") {
            row("Source", app.source.label)
            row("Téléchargement", trust.quarantine?.origin)
            if let quarantine = trust.quarantine {
                LabeledContent("Première ouverture") { Text(quarantine.isApproved ? "Ouverture approuvée" : "Pas encore approuvée") }
            }
        }
        Section("Accès sensibles accordés") {
            if let permissions = trust.permissions {
                ForEach(permissions, id: \.self) { permission in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(permission.title)
                        Text(permission.risk).font(.callout).foregroundStyle(.secondary)
                    }
                }
                if permissions.isEmpty { Text("Aucun, parmi ceux que Nucleus sait lire").foregroundStyle(.secondary) }
                if !trust.hiddenPermissions.isEmpty {
                    Text("Non lisibles sur ce Mac : \(trust.hiddenPermissions.map { String(localized: $0.title) }.formatted(.list(type: .and)))")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Non accessibles : l'accès complet au disque est nécessaire pour les lire.").foregroundStyle(.secondary)
            }
        }
        Section {
            EmptyView()
        } footer: {
            Text("Contrôle du \(trust.date.formatted(date: .long, time: .shortened)). Cette fiche décrit l'éditeur et l'origine de l'app, pas son comportement : ce n'est pas une analyse antivirus.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ title: LocalizedStringResource, _ value: String?, isTechnical: Bool = false) -> some View {
        LabeledContent {
            if let value {
                Text(value).font(isTechnical ? .technical : .body).textSelection(.enabled)
            } else {
                Text("Aucune information")
            }
        } label: {
            Text(title)
        }
    }
}
