import NucleusCore
import SwiftUI

struct RecoveryCard: View {
    @Environment(AppState.self) private var state
    @State private var balance: SpaceRecovery.Balance?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Résultat du dernier nettoyage").font(.headline)
                Spacer(minLength: 8)
                if let balance, balance.inTrash > 0 {
                    Button("Ouvrir la Corbeille") { NSWorkspace.shared.open(state.layout.trash) }
                }
                Button("Masquer", systemImage: "xmark", action: state.forgetRecovery)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Masquer")
            }
            HStack(alignment: .top, spacing: 16) {
                figure("Estimé", balance?.estimated, symbol: "ruler")
                Divider()
                figure("Encore dans la Corbeille", balance?.inTrash, symbol: "trash")
                Divider()
                figure("Vraiment libéré", balance?.freed, symbol: "checkmark.circle")
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .card()
        .task(id: state.recovery) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await load() } }
    }

    private var explanation: LocalizedStringResource {
        guard let balance else { return "Mesure en cours..." }
        if balance.inTrash > 0 { return "Videz la Corbeille pour libérer le reste. Jusque-là, vous pouvez tout restaurer depuis l'historique." }
        if balance.isLowerThanExpected {
            return "L'écart est normal : macOS garde une partie dans ses instantanés pendant quelques heures, et vos applications écrivent aussi sur le disque."
        }
        return "La mesure compare l'espace libre avant le nettoyage et maintenant. Ce que vos applications écrivent entre-temps compte aussi."
    }

    private func figure(_ title: LocalizedStringResource, _ size: Int64?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(.brandSoft) }
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(size.map { $0.formatted(.byteCount(style: .file, spellsOutZero: false)) } ?? "—").font(.title3.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        balance = await state.recoveryBalance()
    }
}
