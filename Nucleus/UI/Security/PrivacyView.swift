import NucleusCore
import SwiftUI

struct PrivacyView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openURL) private var openURL
    @State private var audit = PrivacyAudit.empty
    @State private var problem: PrivacyAuditError?
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Applications auxquelles vous avez donné un accès sensible. Nucleus lit ces autorisations sans pouvoir les changer.") {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(isLoading)
            }
            content.loading(isLoading ? Activity(title: "Lecture des autorisations...") : nil)
        }
        .task(id: state.hasFullDiskAccess) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let problem {
            ContentUnavailableView {
                Label("Autorisations illisibles", systemImage: "lock")
            } description: {
                Text(problem.localizedDescription)
            } actions: {
                if !state.hasFullDiskAccess { Button("Autoriser...") { state.isShowingAccessGuide = true } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(PrivacyPermission.allCases, id: \.self, content: section)
                if !audit.leftovers.isEmpty { leftovers }
            }
            .listStyle(.inset)
        }
    }

    private var leftovers: some View {
        Section {
            ListExplanation(text: "macOS garde l'autorisation d'une application supprimée sans l'afficher dans les Réglages Système. Elle resservirait seulement si vous réinstalliez cette application.")
            ForEach(audit.leftovers) { leftover in
                HStack(spacing: 10) {
                    Image(systemName: "questionmark.app.dashed").foregroundStyle(.secondary).frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(leftover.client).font(.technical).truncationMode(.middle)
                        Text(leftover.permissions.map { String(localized: $0.title) }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                .padding(.vertical, 2)
            }
        } header: {
            HStack(spacing: 8) {
                Text("Applications introuvables").font(.headline).foregroundStyle(.primary)
                Badge(verbatim: audit.leftovers.count.formatted(), color: .secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private func section(for permission: PrivacyPermission) -> some View {
        let grants = audit.installedGrants(for: permission)
        let isHidden = audit.hiddenPermissions.contains(permission)
        return Section {
            if isHidden {
                Text("macOS ne laisse plus aucune application lire cette liste. Consultez-la dans les Réglages Système.")
                    .foregroundStyle(.secondary)
            } else if grants.isEmpty {
                Text("Aucune application").foregroundStyle(.tertiary)
            }
            ForEach(grants, content: row)
        } header: {
            HStack(spacing: 8) {
                Text(permission.title).font(.headline).foregroundStyle(.primary)
                if !isHidden { Badge(verbatim: grants.count.formatted(), color: .brandSoft) }
                Text(permission.risk).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 8)
                Button("Gérer...") { permission.settingsURL.map { openURL($0) } }.controlSize(.small)
            }
            .padding(.vertical, 4)
        }
    }

    private func row(for grant: PrivacyGrant) -> some View {
        HStack(spacing: 10) {
            if let location = grant.location { AppIcon(url: location, length: 24) }
            VStack(alignment: .leading, spacing: 1) {
                Text(grant.name)
                Text(grant.client).font(.technical).foregroundStyle(.secondary).truncationMode(.middle)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do throws(PrivacyAuditError) {
            audit = try await PrivacyAuditService().audit()
            problem = nil
        } catch {
            problem = error
        }
    }
}
