import NucleusCore
import SwiftUI

struct CleanupCategory: Hashable, Identifiable {
    let id: String
    let title: String
}

struct CleanupFilter: Equatable {
    private static let sizes: [Int64] = [10_000_000, 50_000_000, 100_000_000, 500_000_000, 1_000_000_000, 5_000_000_000]

    var search = ""
    var minimumSize: Int64 = 0
    var category: CleanupCategory.ID?

    var isActive: Bool { self != CleanupFilter() }

    func matches(_ item: some CleanupItem) -> Bool {
        (minimumSize == 0 || (item.measuredSize ?? 0) >= minimumSize)
            && (category == nil || item.category?.id == category)
            && (search.isEmpty || ([item.file.url.abbreviatedPath] + item.searchTerms).contains { $0.localizedStandardContains(search) })
    }

    static func usefulSizes(for sizes: [Int64]) -> [Int64] {
        guard let smallest = sizes.min(), let largest = sizes.max() else { return [] }
        return Self.sizes.filter { $0 > smallest && $0 <= largest }
    }
}

struct CleanupFilterBar<Item: CleanupItem>: View {
    @Bindable var model: CleanupModel<Item>

    var body: some View {
        if model.categories.count > 1 || !model.sizeFilters.isEmpty {
            HStack(spacing: 16) {
                if model.categories.count > 1 {
                    Picker("Catégorie", selection: $model.filter.category) {
                        Text("Toutes").tag(CleanupCategory.ID?.none)
                        Divider()
                        ForEach(model.categories) { Text(verbatim: $0.title).tag(CleanupCategory.ID?.some($0.id)) }
                    }
                }
                if !model.sizeFilters.isEmpty {
                    Picker("Taille", selection: $model.filter.minimumSize) {
                        Text("Toutes").tag(Int64(0))
                        Divider()
                        ForEach(model.sizeFilters, id: \.self) { Text("Plus de \($0.formatted(.byteCount(style: .file)))").tag($0) }
                    }
                }
                Spacer(minLength: 0)
                if model.filter.isActive { Button("Effacer les filtres", action: model.clearFilter) }
            }
            .pickerStyle(.menu)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Divider()
        }
    }
}
