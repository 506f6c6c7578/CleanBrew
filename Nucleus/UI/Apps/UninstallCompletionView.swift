import NucleusCore
import SwiftUI

struct UninstallCompletion {
    let appName: String
    let isResidualOnly: Bool
    let isManagedByHomebrew: Bool
    let outcomes: [CleaningOutcome]
    let removedSize: Int64
}

struct UninstallCompletionView: View {
    @Environment(AppState.self) private var state

    let completion: UninstallCompletion
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            Image(systemName: hasProblems ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 56))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(hasProblems ? .caution : .safe)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).font(.title2.weight(.semibold))
                Text(message).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 0) {
                metric(completion.outcomes.removedCount.formatted(), "Éléments supprimés")
                Divider().frame(height: 34)
                metric(completion.removedSize.formatted(.byteCount(style: .file)), "Taille mesurée")
            }
            .padding(.vertical, 14)
            .card(cornerRadius: 12)
            if hasProblems {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Éléments conservés").font(.headline)
                    ProblemList(problems: completion.outcomes.problems)
                }
                .padding(14)
                .card(cornerRadius: 12)
            }
            Spacer(minLength: 0)
            HStack {
                Button("Voir l'historique", action: showHistory)
                Spacer()
                Button("Terminé", action: onClose)
                    .prominent()
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onExitCommand(perform: onClose)
    }

    private var hasProblems: Bool { !completion.outcomes.problems.isEmpty }

    private var title: LocalizedStringResource {
        guard completion.outcomes.removedCount > 0 else { return "Rien n'a été supprimé" }
        return completion.isResidualOnly ? "Résidus de \(completion.appName) nettoyés" : "\(completion.appName) est désinstallée"
    }

    private var message: LocalizedStringResource {
        let count = completion.outcomes.removedCount
        guard count > 0 else { return "Les fichiers sont restés à leur place." }
        guard completion.isManagedByHomebrew else {
            return "Les éléments supprimés sont dans la Corbeille. Videz-la pour libérer l'espace."
        }
        return count > 1
            ? "Homebrew a supprimé l'application. Ses autres fichiers sont dans la Corbeille."
            : "Homebrew a supprimé l'application."
    }

    private func metric(_ value: String, _ label: LocalizedStringResource) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func showHistory() {
        state.section = .activity
        onClose()
    }
}
