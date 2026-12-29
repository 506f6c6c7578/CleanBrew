import NucleusCore
import SwiftUI

struct StorageStatusBar: View {
    @Environment(AppState.self) private var state
    @Environment(CachesModel.self) private var caches
    @Environment(DeveloperCachesModel.self) private var developerCaches
    @State private var availableCapacity: Int64?

    var body: some View {
        let space = ReclaimableSpace(caches: caches, developerCaches: developerCaches)
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "internaldrive").foregroundStyle(.brandSoft).accessibilityHidden(true)
                Text(summary(reclaimable: space.size)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 8)
                ReclaimButton(space: space)
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
        .task(id: state.isCleaning) { availableCapacity = await Self.readAvailableCapacity() }
    }

    private func summary(reclaimable: Int64?) -> String {
        let reclaimable = reclaimable.map { String(localized: "\($0.formatted(.byteCount(style: .file))) de caches libérables") }
        let available = availableCapacity.map { String(localized: "\($0.formatted(.byteCount(style: .file))) disponibles sur le disque") }
        return [reclaimable, available].compactMap { $0 }.joined(separator: " · ")
    }

    private nonisolated static func readAvailableCapacity() async -> Int64? {
        VolumeCapacity.current()?.available
    }
}

@MainActor
struct ReclaimableSpace {
    let caches: CachesModel
    let developerCaches: DeveloperCachesModel

    var isMeasuring: Bool { caches.cleanup.isScanning || developerCaches.cleanup.isScanning }

    var size: Int64? {
        guard caches.cleanup.hasScanned, developerCaches.cleanup.hasScanned else { return nil }
        let sizes = caches.cleanup.items.map { ($0.id, $0.size) } + developerCaches.cleanup.items.map { ($0.id, $0.size) }
        return Dictionary(sizes) { first, _ in first }.values.reduce(0, +)
    }

    func measure(_ state: AppState) async {
        await caches.scan(state)
        await developerCaches.scan(state)
    }
}

struct ReclaimButton: View {
    @Environment(AppState.self) private var state
    let space: ReclaimableSpace

    var body: some View {
        Group {
            if space.isMeasuring {
                MeasureProgressBar(caches: space.caches, developerCaches: space.developerCaches).frame(width: 160)
            } else if space.size == nil {
                Button("Estimer l'espace libérable") { Task { await space.measure(state) } }.disabled(state.isLoading)
            } else {
                Button("Libérer de l'espace...") { state.show(StorageTab.summary) }
            }
        }
        .prominent()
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
