import NucleusCore
import SwiftUI

struct SimulatorsView: View {
    private enum Target {
        case runtime(SimulatorRuntime)
        case devices([SimulatorDevice])
    }

    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var pendingDeletion: Target?
    let model: SimulatorsModel

    var body: some View {
        content
            .loading(model.isLoading ? Activity(title: "Lecture des simulateurs...") : nil)
            .task { await model.load(state) }
            .confirmationDialog(
                Text(title),
                isPresented: Binding { pendingDeletion != nil } set: { if !$0 { pendingDeletion = nil } },
                presenting: pendingDeletion
            ) { target in
                Button(settings.isDryRun ? "Simuler" : "Supprimer définitivement", role: .destructive) { Task { await delete(target) } }
                Button("Annuler", role: .cancel) {}
            } message: { target in
                Text(warning(for: target))
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.inventory.runtimes.isEmpty, model.inventory.devices.isEmpty, !model.isLoading {
            EmptyStateView(title: "Aucun simulateur", symbol: "iphone")
        } else {
            List {
                if !model.inventory.runtimes.isEmpty {
                    ListExplanation(text: "Versions de système et appareils simulés par Xcode. Leur suppression est définitive, mais Xcode peut télécharger à nouveau une version.")
                    Section("Versions de système") { ForEach(model.inventory.runtimes, content: row) }
                }
                if !model.inventory.devices.isEmpty {
                    Section {
                        ForEach(model.inventory.devices, content: row)
                    } header: {
                        HStack {
                            Text("Appareils")
                            Spacer()
                            let unavailable = model.inventory.unavailableDevices
                            if !unavailable.isEmpty {
                                Button("Supprimer les inutilisables (\(unavailable.count))...") { pendingDeletion = .devices(unavailable) }
                                    .controlSize(.small)
                                    .disabled(state.isBusy)
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private func row(for runtime: SimulatorRuntime) -> some View {
        row(
            symbol: "square.stack.3d.up",
            name: runtime.name,
            detail: [String(localized: "\(runtime.deviceCount) appareils"), lastUse(runtime.lastUsed)],
            size: runtime.size,
            canDelete: runtime.isDeletable && !runtime.isDeleting && !runtime.isInUse,
            badge: runtime.isDeleting ? ("Suppression en cours", .caution) : runtime.isInUse ? ("Ouvert", .safe) : nil
        ) { pendingDeletion = .runtime(runtime) }
    }

    private func row(for device: SimulatorDevice) -> some View {
        row(
            symbol: device.symbol,
            name: device.name,
            detail: [device.runtimeName, lastUse(device.lastUsed)],
            size: device.size,
            canDelete: device.isShutDown,
            badge: badge(for: device)
        ) { pendingDeletion = .devices([device]) }
    }

    private func badge(for device: SimulatorDevice) -> (text: LocalizedStringResource, color: Color)? {
        guard device.isShutDown else { return ("Ouvert", .safe) }
        return device.isAvailable ? nil : ("Inutilisable", .caution)
    }

    private func row(
        symbol: String,
        name: String,
        detail: [String?],
        size: Int64?,
        canDelete: Bool,
        badge: (text: LocalizedStringResource, color: Color)?,
        onDelete: @escaping () -> Void
    ) -> some View {
        ItemRow(icon: .symbol(symbol), title: name) {
            if let badge { Badge(text: badge.text, color: badge.color) }
        } detail: {
            Text(detail.compactMap { $0 }.joined(separator: " · "))
        } trailing: {
            SizeText(size: size).font(.callout)
            Button("Supprimer", systemImage: "trash", action: onDelete)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(!canDelete || state.isBusy)
                .accessibilityLabel("Supprimer", of: name)
        }
    }

    private var title: LocalizedStringResource {
        switch pendingDeletion {
        case let .runtime(runtime): "Supprimer \(runtime.name) ?"
        case let .devices(devices) where devices.count == 1: "Supprimer \(devices[0].name) ?"
        case let .devices(devices): "Supprimer \(devices.count) appareils inutilisables ?"
        case nil: ""
        }
    }

    private func warning(for target: Target) -> LocalizedStringResource {
        switch target {
        case let .runtime(runtime) where runtime.deviceCount > 0:
            "Cette suppression est définitive. Ses \(runtime.deviceCount) appareils ne pourront plus démarrer sans cette version."
        case .runtime:
            "Cette suppression est définitive. Xcode pourra télécharger à nouveau cette version."
        case .devices:
            "Cette suppression est définitive. Les apps installées dans ces simulateurs et leurs données seront perdues."
        }
    }

    private func lastUse(_ date: Date?) -> String? {
        date.map { String(localized: "utilisé le \($0.formatted(date: .abbreviated, time: .omitted))") }
    }

    private func delete(_ target: Target) async {
        switch target {
        case let .runtime(runtime): await model.delete(runtime, state)
        case let .devices(devices): await model.delete(devices, state)
        }
    }
}

private extension SimulatorDevice {
    var symbol: String {
        let families = [("iPad", "ipad"), ("Watch", "applewatch"), ("TV", "appletv"), ("Vision", "visionpro")]
        return families.first { name.contains($0.0) }?.1 ?? "iphone"
    }
}
