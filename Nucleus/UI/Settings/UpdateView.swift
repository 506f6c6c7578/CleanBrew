import SwiftUI

struct UpdateView: View {
    @Environment(AppState.self) private var state

    let presenter: UpdatePresenter

    var body: some View {
        if let proposal = presenter.proposal {
            ReleaseNotesLayout(
                title: "Nucleus \(proposal.notes.version) est disponible",
                subtitle: "Vous utilisez la version \(UpdateController.currentVersion ?? String(localized: "inconnue")).",
                notes: proposal.notes
            ) {
                footer(for: proposal.step)
            }
            .interactiveDismissDisabled()
        }
    }

    @ViewBuilder
    private func footer(for step: UpdateProposal.Step) -> some View {
        switch step {
        case .found:
            HStack {
                Button("Ignorer cette version", action: presenter.skip)
                Spacer()
                Button("Plus tard", role: .cancel, action: presenter.postpone).keyboardShortcut(.cancelAction)
                Button("Installer et redémarrer", action: presenter.install)
                    .prominent()
                    .keyboardShortcut(.defaultAction)
                    .disabled(state.isBusy)
                    .help(state.isBusy ? "Disponible à la fin de l'opération en cours" : "")
            }
        case let .downloading(progress):
            HStack(spacing: 16) {
                UpdateProgress(title: "Téléchargement...", value: progress)
                Button("Annuler", role: .cancel, action: presenter.cancel).keyboardShortcut(.cancelAction)
            }
        case .preparing:
            UpdateProgress(title: "Vérification et préparation...")
        case .installing:
            UpdateProgress(title: "Redémarrage de Nucleus...")
        case let .failed(message):
            HStack(spacing: 16) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Fermer", action: presenter.closeFailure).keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct UpdateProgress: View {
    let title: LocalizedStringResource
    var value: Double?

    var body: some View {
        ProgressView(value: value) {
            Text(title).font(.callout).foregroundStyle(.secondary)
        }
        .progressViewStyle(.linear)
        .tint(.brand)
    }
}
