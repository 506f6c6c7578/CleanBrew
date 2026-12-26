import SwiftUI

struct AboutView: View {
    private enum Page {
        static let source = URL(string: "https://github.com/506f6c6c7578/Nucleus")
        static let issues = URL(string: "https://github.com/506f6c6c7578/Nucleus/issues/new")
        static let license = URL(string: "https://github.com/506f6c6c7578/Nucleus/blob/main/LICENSE")
        static let sparkle = URL(string: "https://sparkle-project.org")
    }

    @Environment(AppState.self) private var state
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                identity
                UpdateCard(updates: state.updates)
                actions
                credits
            }
            .frame(maxWidth: 480)
            .padding(24)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { length, _ in length }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var identity: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                Text("Nucleus").font(.system(size: 48, weight: .bold))
                AppIcon(url: Bundle.main.bundleURL, length: 96)
            }
            Text("Le centre de contrôle et de sécurité open source pour macOS").foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text(version).font(.callout.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                CopyButton(
                    title: "Copier la version de Nucleus et de macOS",
                    text: "Nucleus \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
                )
            }
        }
        .multilineTextAlignment(.center)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if !ReleaseNotes.history.isEmpty {
                Button("Nouveautés") { state.opensReleaseNotes = true }
            }
            Button("Signaler un bug") { Page.issues.map { openURL($0) } }
        }
        .controlSize(.large)
    }

    private var credits: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                if let source = Page.source { Link("Code source", destination: source) }
                if let license = Page.license { Link("Licence MIT", destination: license) }
                if let sparkle = Page.sparkle { Link("Mises à jour par Sparkle", destination: sparkle) }
            }
            .underline()
            Text(Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? "")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private var version: String { String(localized: "Version \(UpdateController.currentVersion ?? String(localized: "inconnue"))") }
}

private struct UpdateCard: View {
    @Bindable var updates: UpdateController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Text("Mises à jour automatiques")
                Spacer(minLength: 8)
                Picker("Mises à jour automatiques", selection: $updates.automation) {
                    ForEach(UpdateController.Automation.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .tint(.brand)
                .labelsHidden()
                .fixedSize()
                .disabled(!updates.isAvailable)
            }
            Text(updates.automation.explanation).font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack(spacing: 16) {
                Text(status).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if updates.presenter.search == .running {
                    ProgressView().controlSize(.small)
                } else if let offer = updates.offer {
                    Button(offer.actionTitle, action: updates.acceptOffer).prominent()
                } else {
                    Button("Vérifier maintenant", action: updates.check).disabled(!updates.canCheck)
                }
            }
            .frame(minHeight: 24)
        }
        .padding(16)
        .card(cornerRadius: 14)
    }

    private var status: String {
        guard updates.isAvailable else { return String(localized: "Les mises à jour ne sont pas configurées dans cette version.") }
        if let offer = updates.offer { return String(localized: offer.title) }
        switch updates.presenter.search {
        case .running: return String(localized: "Recherche en cours...")
        case .upToDate: return String(localized: "Nucleus est à jour.")
        case let .failed(message): return message
        case .idle: break
        }
        guard let lastCheck = updates.lastCheck else { return String(localized: "Aucune recherche effectuée") }
        return String(localized: "Dernière recherche : \(lastCheck.formatted(date: .abbreviated, time: .shortened))")
    }
}

private extension UpdateController {
    enum Automation: String, CaseIterable {
        case off
        case check
        case install

        var title: LocalizedStringResource {
            switch self {
            case .off: "Non"
            case .check: "Vérifier"
            case .install: "Installer"
            }
        }

        var explanation: LocalizedStringResource {
            switch self {
            case .off: "Nucleus ne recherche aucune nouvelle version."
            case .check: "Nucleus recherche à chaque lancement, puis toutes les 6 heures, et vous laisse décider."
            case .install: "Nucleus redémarre seule quand sa fenêtre est fermée, jamais pendant une opération."
            }
        }
    }

    var automation: Automation {
        get {
            guard checksAutomatically else { return .off }
            return installsAutomatically ? .install : .check
        }
        set {
            checksAutomatically = newValue != .off
            installsAutomatically = newValue == .install
        }
    }
}
