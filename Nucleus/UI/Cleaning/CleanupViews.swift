import AppKit
import NucleusCore
import SwiftUI

protocol ScoredItem: CleanupItem {
    var confidence: Confidence { get }
}

extension ArtifactItem: ScoredItem {}
extension OrphanItem: ScoredItem {}

struct SelectAllToggle<Item: CleanupItem>: View {
    let title: LocalizedStringResource
    let items: [Item]
    let model: CleanupModel<Item>

    var body: some View {
        let sources = items.filter { !$0.isLocked }.map(model.binding)
        Toggle(sources: sources, isOn: \.self) { Text(title) }
            .toggleStyle(.checkbox)
            .tint(.brand)
            .disabled(sources.isEmpty)
            .help("Tout cocher ou tout décocher")
    }
}

struct CleanupRow<Item: CleanupItem, Detail: View>: View {
    let item: Item
    let model: CleanupModel<Item>
    var icon: RowIcon?
    var title: String?
    @ViewBuilder let detail: Detail

    var body: some View {
        HStack(spacing: 10) {
            Toggle(title ?? item.file.url.lastPathComponent, isOn: model.binding(for: item))
                .toggleStyle(.checkbox)
                .tint(.brand)
                .labelsHidden()
                .disabled(item.isLocked)
            if let icon { RowIconView(icon: icon) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? item.file.url.lastPathComponent).truncationMode(.middle)
                detail.font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            SizeText(size: item.measuredSize).font(.callout)
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
        .onTapGesture { model.setSelected(!model.selection.contains(item.id), item) }
        .help(item.file.url.path)
        .contextMenu {
            FinderButton(url: item.file.url)
        }
    }
}

struct ScoredSections<Item: ScoredItem, Detail: View>: View {
    let model: CleanupModel<Item>
    var showsIcons = false
    @ViewBuilder let detail: (Item) -> Detail

    var body: some View {
        ForEach(Confidence.allCases.reversed(), id: \.self) { confidence in
            let items = model.visibleItems.filter { $0.confidence == confidence }
            if !items.isEmpty {
                Section {
                    ForEach(items) { item in
                        CleanupRow(item: item, model: model, icon: showsIcons ? .file(item.file.url) : nil) { detail(item) }
                    }
                } header: {
                    HStack(spacing: 8) {
                        SelectAllToggle(title: confidence.title, items: items, model: model)
                        Spacer()
                        Badge(verbatim: confidence.percentage, color: confidence.color)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

struct CleanupBar<Item: CleanupItem>: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var isConfirming = false

    let model: CleanupModel<Item>
    let title: LocalizedStringResource
    let confirmation: String
    var allowsEmptySelection = false
    let action: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                SelectAllToggle(title: "Tout sélectionner", items: model.visibleItems, model: model)
                Spacer(minLength: 8)
                Text(summary).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                Button(actionTitle, role: .destructive) { isConfirming = true }
                    .prominent()
                    .disabled(isDisabled)
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.bar)
        .confirmationDialog(Text(title), isPresented: $isConfirming) {
            Button(actionTitle, role: .destructive) { Task { await action() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(settings.isDryRun ? String(localized: "Mode simulation : aucun fichier ne sera modifié.") : confirmation)
        }
    }

    private var actionTitle: LocalizedStringResource { settings.isDryRun ? "Simuler" : title }

    private var summary: String {
        let count = model.selectedFiles.count
        let size = model.selectedSizes.values.reduce(0, +).formatted(.byteCount(style: .file))
        let hidden = model.hiddenSelectionCount
        let selected = count > 0 ? [String(localized: "\(count) éléments"), size] : [String(localized: "Aucune sélection")]
        return (selected + (hidden > 0 ? [String(localized: "\(hidden) masqués, conservés")] : [])).joined(separator: " · ")
    }

    private var isDisabled: Bool {
        state.isBusy || model.isScanning
            || (!allowsEmptySelection && model.selectedFiles.isEmpty)
    }
}

struct CleanupList<Item: CleanupItem, Rows: View>: View {
    let model: CleanupModel<Item>
    var explanation: LocalizedStringResource?
    let emptyTitle: LocalizedStringResource
    var emptyMessage: LocalizedStringResource = "Tout est déjà propre."
    var prompt: LocalizedStringKey = "Nom ou chemin"
    let confirmation: LocalizedStringResource
    let scan: () async -> Void
    let clean: () async -> Void
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 0) {
            CleanupFilterBar(model: model).disabled(isScanning)
            Group {
                if model.items.isEmpty, !isScanning {
                    EmptyStateView(title: emptyTitle, symbol: "checkmark.circle", message: emptyMessage)
                } else if model.visibleItems.isEmpty, !isScanning {
                    EmptyFilterView(action: model.clearFilter)
                } else {
                    List {
                        if let explanation, !model.items.isEmpty { ListExplanation(text: explanation) }
                        rows
                    }
                    .listStyle(.inset)
                }
            }
            .loading(isScanning ? Activity(title: "Analyse en cours...", progress: model.progress ?? WorkProgress()) : nil)
            if !model.items.isEmpty {
                CleanupBar(model: model, title: "Mettre à la Corbeille", confirmation: String(localized: confirmation), action: clean)
            }
        }
        .searchable(text: Bindable(model).filter.search, prompt: prompt)
        .task { if !model.hasScanned { await scan() } }
    }

    private var isScanning: Bool { model.isScanning || !model.hasScanned }
}
