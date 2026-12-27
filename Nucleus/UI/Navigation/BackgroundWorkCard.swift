import NucleusCore
import SwiftUI

struct BackgroundWorkCard: View {
    @Environment(AppState.self) private var state
    let work: BackgroundWork
    let placement: CardPlacement
    @Binding var isExpanded: Bool

    var body: some View {
        Button(action: activate) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 1) {
                    work.title.font(.callout.weight(.medium))
                    detail.font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                WaitingCount(count: placement.waitingCount)
            }
            .padding(10)
            .collapsed(placement.isCollapsed)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(placement.waitingCount > 0 ? "Tout afficher" : "Revenir à cette page")
        .card()
    }

    private func activate() {
        if placement.waitingCount > 0 { isExpanded = true } else { state.open(work) }
    }

    @ViewBuilder
    private var detail: some View {
        if work.command != nil {
            Text("Commande en cours...")
        } else {
            TimelineView(.periodic(from: .now, by: WorkProgressView.refreshInterval)) { _ in
                if let fraction = work.progress?.snapshot.fraction {
                    Text("En cours, \(fraction.formatted(.percent.precision(.fractionLength(0))))")
                } else {
                    Text("En cours...")
                }
            }
        }
    }
}
