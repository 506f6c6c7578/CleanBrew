import NucleusCore
import SwiftUI

struct MenuBarContent: View {
    private static let width: CGFloat = 320

    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var capacity: VolumeCapacity?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let capacity { storage(capacity) }
            TileButton { open(.processes) } tile: { SystemLoadTile() }
            VStack(spacing: 0) {
                review
                if !state.inventory.outdated.isEmpty {
                    Divider()
                    row("Mises à jour Homebrew", symbol: AppSection.packages.symbol, value: state.inventory.outdated.count.formatted()) { open(.packages) }
                }
                ForEach(state.removedApplications) { app in
                    Divider()
                    row("Examiner \(app.identity.displayName)...", symbol: "trash", color: .caution) { close { state.reviewRemoval(app) } }
                }
                if let offer = state.updates.offer {
                    Divider()
                    row(offer.menuTitle, symbol: "arrow.down.circle", color: .safe) { close(then: state.acceptUpdateOffer) }
                }
            }
            .card()
            HStack {
                Button("Ouvrir Nucleus") { open(state.section) }.prominent()
                Spacer()
                Button("Réglages...") { open(.settings) }
                Button("Quitter") { NSApplication.shared.terminate(nil) }.accessibilityLabel("Quitter Nucleus")
            }
        }
        .padding(14)
        .frame(width: Self.width)
        .buttonBorderShape(.capsule)
        .taskWhileVisible(id: state.isCleaning) { capacity = await Self.readCapacity() }
    }

    private func storage(_ capacity: VolumeCapacity) -> some View {
        TileButton { open(.storage) } tile: {
            VStack(alignment: .leading, spacing: 8) {
                Label { Text(capacity.availableLabel) } icon: { Image(systemName: "internaldrive").foregroundStyle(.brandSoft) }
                    .fontWeight(.medium)
                    .lineLimit(1)
                ProgressView(value: 1 - capacity.availableFraction).tint(.brand).accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var review: some View {
        let count = state.findings.new.count
        if state.overview.isScanning {
            row("Votre Mac est passé en revue...", symbol: AppSection.overview.symbol) { open(.overview) }
        } else if state.overview.value == nil {
            row("Faire le Bilan", symbol: AppSection.overview.symbol) { Task { await state.overview.scan(state) } }
        } else if count == 0 {
            row("Rien à signaler", symbol: "checkmark.circle", color: .safe) { open(.overview) }
        } else {
            row("\(count) points à examiner", symbol: AppSection.overview.symbol, color: .caution) { open(.overview) }
        }
    }

    private func row(
        _ title: LocalizedStringResource, symbol: String, color: Color = .brandSoft, value: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 20).accessibilityHidden(true)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if let value { Text(value).monospacedDigit().foregroundStyle(.secondary) }
                RowChevron()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func open(_ section: AppSection) {
        close {
            state.section = section
            state.openMainWindow()
        }
    }

    private func close(then action: () -> Void) {
        dismiss()
        action()
    }

    private nonisolated static func readCapacity() async -> VolumeCapacity? { .current() }
}
