import AppKit
import NucleusCore
import SwiftUI

enum KeysTab: String, CaseIterable, Identifiable {
    case ssh
    case certificates

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .ssh: "Clés SSH"
        case .certificates: "Certificats"
        }
    }
}

struct KeysView: View {
    @Environment(AppState.self) private var state
    @State private var keys: [SSHKey] = []
    @State private var certificates: [KeychainCertificate] = []
    @State private var isLoading = true

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: KeysTab.allCases, selection: $state.keysTab, title: \.title) {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(isLoading)
            }
            Group {
                switch state.keysTab {
                case .ssh: sshKeys
                case .certificates: certificateList
                }
            }
            .slides(along: .horizontal, position: state.keysTab.position)
            .loading(isLoading && keys.isEmpty && certificates.isEmpty ? Activity(title: "Lecture des clés...") : nil)
        }
        .task { await load() }
    }

    @ViewBuilder
    private var sshKeys: some View {
        if keys.isEmpty, !isLoading {
            EmptyStateView(title: "Aucune clé SSH", symbol: "key", message: "Le dossier ~/.ssh ne contient aucune clé.")
        } else {
            List {
                ListExplanation(text: "Clés du dossier ~/.ssh, en lecture seule. Nucleus n'affiche et ne copie jamais le contenu d'une clé privée.")
                ForEach(keys, content: row)
            }
            .listStyle(.inset)
        }
    }

    private func row(for key: SSHKey) -> some View {
        HStack(spacing: 10) {
            Image(systemName: key.hasPrivateKey ? "key.fill" : "key").foregroundStyle(.brandSoft).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(key.url.lastPathComponent).fontWeight(.medium)
                    Badge(verbatim: "\(key.type) \(key.bits)", color: .secondary)
                    if key.isInAgent { Badge(text: "Dans l'agent SSH", color: .safe) }
                    if !key.hasPrivateKey { Badge(text: "Clé publique seule", color: .secondary) }
                    ForEach(key.concerns, id: \.self) { Badge(text: $0.label, color: .critical) }
                }
                Text(key.fingerprint).font(.technical).foregroundStyle(.secondary).textSelection(.enabled)
                if !key.comment.isEmpty { Text(key.comment).font(.caption).foregroundStyle(.tertiary) }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 8)
            if let date = key.creationDate { Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary) }
            CopyButton(title: "Copier l'empreinte", text: key.fingerprint)
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([key.url]) }
        }
    }

    @ViewBuilder
    private var certificateList: some View {
        if certificates.isEmpty, !isLoading {
            EmptyStateView(title: "Aucun certificat", symbol: "checkmark.seal", message: "Votre Trousseau ne contient aucun certificat.")
        } else {
            List {
                ListExplanation(text: "Certificats de votre Trousseau, du plus proche de l'expiration au plus éloigné. Nucleus les lit sans les modifier : gérez-les dans Trousseaux d'accès.")
                ForEach(certificates) { certificate in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(certificate.name).fontWeight(.medium)
                            if let issuer = certificate.issuer { Text("Émis par \(issuer)").font(.caption).foregroundStyle(.secondary) }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(certificate.expirationDate.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        Badge(text: certificate.validity().label, color: certificate.validity().color)
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.inset)
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        keys = await SSHKeyInspector().keys()
        do { certificates = try await Self.readCertificates() } catch { state.report(error, title: "Certificats indisponibles") }
    }

    private nonisolated static func readCertificates() async throws -> [KeychainCertificate] {
        try CertificateInspector.certificates()
    }
}

private extension KeychainCertificate.Validity {
    var color: Color {
        switch self {
        case .expired: .critical
        case .expiringSoon: .caution
        case .valid: .safe
        }
    }
}
