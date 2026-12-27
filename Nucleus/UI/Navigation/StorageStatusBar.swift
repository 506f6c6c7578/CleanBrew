import NucleusCore
import SwiftUI

struct StorageStatusBar: View {
    @Environment(AppState.self) private var state
    @Environment(CachesModel.self) private var caches
    @Environment(DeveloperCachesModel.self) private var developerCaches
    @State private var availableCapacity: Int64?

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "internaldrive").foregroundStyle(.brandSoft).accessibilityHidden(true)
                Text(summary).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if caches.cleanup.isScanning || developerCaches.cleanup.isScanning {
                    MeasureProgressBar(caches: caches, developerCaches: developerCaches).frame(width: 160)
                } else if reclaimableSize == nil {
                    Button("Estimer l'espace libérable") { Task { await measure() } }.disabled(state.isLoading)
                } else {
                    Button("Libérer de l'espace...") { state.section = .storage }
                }
            }
            .prominent()
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
        .task(id: state.isCleaning) { availableCapacity = await Self.readAvailableCapacity() }
    }

    private var reclaimableSize: Int64? {
        guard caches.cleanup.hasScanned, developerCaches.cleanup.hasScanned else { return nil }
        let sizes = caches.cleanup.items.map { ($0.id, $0.size) } + developerCaches.cleanup.items.map { ($0.id, $0.size) }
        return Dictionary(sizes) { first, _ in first }.values.reduce(0, +)
    }

    private var summary: String {
        let reclaimable = reclaimableSize.map { String(localized: "\($0.formatted(.byteCount(style: .file))) de caches libérables") }
        let available = availableCapacity.map { String(localized: "\($0.formatted(.byteCount(style: .file))) disponibles sur le disque") }
        return [reclaimable, available].compactMap { $0 }.joined(separator: " · ")
    }

    private func measure() async {
        await caches.scan(state)
        await developerCaches.scan(state)
    }

    private nonisolated static func readAvailableCapacity() async -> Int64? {
        VolumeCapacity.current()?.available
    }
}

private struct MeasureProgressBar: View {
    let caches: CachesModel
    let developerCaches: DeveloperCachesModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: WorkProgressView.refreshInterval)) { _ in
            ProgressView(value: (caches.cleanup.completedFraction + developerCaches.cleanup.completedFraction) / 2)
                .progressViewStyle(.linear)
                .tint(.brand)
        }
        .accessibilityLabel("Analyse en cours...")
    }
}

private extension CleanupModel {
    var completedFraction: Double {
        guard let progress else { return hasScanned ? 1 : 0 }
        return progress.snapshot.fraction ?? 0
    }
}
