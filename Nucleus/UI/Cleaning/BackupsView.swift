import NucleusCore
import SwiftUI

enum BackupsTab: String, CaseIterable, Identifiable {
    case snapshots
    case exclusions
    case devices

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .snapshots: "Instantanés"
        case .exclusions: "Dossiers exclus"
        case .devices: "iPhone et iPad"
        }
    }
}

struct BackupsView: View {
    @Environment(AppState.self) private var state
    @Environment(ScanModel<[BackupFolder]>.self) private var folders
    @Environment(ScanModel<[DeviceBackup]>.self) private var devices
    @State private var snapshots = SnapshotsModel()

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: BackupsTab.allCases, selection: $state.backupsTab, title: \.title) {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await rescan() } }
                    .disabled(isScanning || state.isCleaning)
            }
            Group {
                switch state.backupsTab {
                case .snapshots: SnapshotsView(model: snapshots)
                case .exclusions: BackupExclusionsView()
                case .devices: DeviceBackupsView()
                }
            }
            .slides(along: .horizontal, position: state.backupsTab.position)
        }
    }

    private var isScanning: Bool {
        switch state.backupsTab {
        case .snapshots: snapshots.isLoading
        case .exclusions: folders.isScanning
        case .devices: devices.isScanning
        }
    }

    private func rescan() async {
        switch state.backupsTab {
        case .snapshots: await snapshots.load(state)
        case .exclusions: await folders.scan(state)
        case .devices: await devices.scan(state)
        }
    }
}
