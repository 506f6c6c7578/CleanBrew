import NucleusCore
import SwiftUI

struct Activity {
    let title: LocalizedStringResource
    var detail: String?
    var progress: WorkProgress?
    var cancel: (() -> Void)?
}

extension View {
    func loading(_ activity: Activity?) -> some View {
        modifier(LoadingModifier(activity: activity))
    }
}

private struct LoadingModifier: ViewModifier {
    let activity: Activity?

    func body(content: Content) -> some View {
        content
            .disabled(activity != nil)
            .accessibilityHidden(activity != nil)
            .overlay {
                if let activity {
                    LoadingCard(activity: activity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.ultraThinMaterial)
                        .contentShape(.rect)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: activity == nil)
    }
}

private struct LoadingCard: View {
    let activity: Activity

    var body: some View {
        VStack(spacing: 14) {
            if activity.progress == nil { ProgressView().controlSize(.large) }
            VStack(spacing: 4) {
                Text(activity.title).font(.headline)
                if let detail = activity.detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                }
            }
            .multilineTextAlignment(.center)
            if let progress = activity.progress { WorkProgressView(progress: progress).frame(width: 260) }
            if let cancel = activity.cancel { Button("Interrompre", action: cancel) }
        }
        .frame(minWidth: 190, maxWidth: 300)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .background(.background.opacity(0.75), in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.separator) }
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .padding(20)
        .accessibilityElement(children: activity.cancel == nil ? .combine : .contain)
    }
}

struct WorkProgressView: View {
    static let refreshInterval: TimeInterval = 0.1

    let progress: WorkProgress

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.refreshInterval)) { _ in
            let snapshot = progress.snapshot
            VStack(spacing: 6) {
                ProgressView(value: snapshot.fraction).progressViewStyle(.linear)
                HStack {
                    Text(snapshot.detail)
                    Spacer(minLength: 8)
                    if let fraction = snapshot.fraction { Text(fraction.formatted(.percent.precision(.fractionLength(0)))) }
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .tint(.brand)
    }
}

struct EmptySearchView: View {
    @Binding var search: String

    var body: some View {
        ContentUnavailableView {
            Label("Aucun résultat", systemImage: "magnifyingglass")
        } description: {
            Text("Rien ne correspond à « \(search) ».")
        } actions: {
            Button("Effacer la recherche") { search = "" }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyFilterView: View {
    let action: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Aucun résultat", systemImage: "line.3.horizontal.decrease.circle")
        } description: {
            Text("Rien ne correspond à ces filtres.")
        } actions: {
            Button("Effacer les filtres", action: action)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyStateView: View {
    let title: LocalizedStringResource
    let symbol: String
    var message: LocalizedStringResource?

    var body: some View {
        ContentUnavailableView {
            Label { Text(title) } icon: { Image(systemName: symbol) }
        } description: {
            if let message { Text(message) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AccessProblemView: View {
    @Environment(AppState.self) private var state
    let title: LocalizedStringResource
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label { Text(title) } icon: { Image(systemName: "lock") }
        } description: {
            Text(message)
        } actions: {
            if !state.hasFullDiskAccess { Button("Autoriser...") { state.isShowingAccessGuide = true } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ListExplanation: View {
    let text: LocalizedStringResource

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            .listRowSeparator(.hidden)
    }
}

struct ProblemList: View {
    private static let maximumHeight: CGFloat = 130

    @State private var contentHeight: CGFloat = 0
    let problems: [CleaningOutcome]

    var body: some View {
        if !problems.isEmpty {
            ScrollView {
                rows.onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(contentHeight, Self.maximumHeight))
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(problems) { outcome in
                VStack(alignment: .leading, spacing: 1) {
                    Text(outcome.url.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
                    Text(outcome.problem ?? "").font(.caption).foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension [CleaningOutcome] {
    var problems: [CleaningOutcome] { filter { $0.problem != nil } }

    var removedCount: Int { count { $0.result == .trashed } }

    func removedSize(_ sizes: [String: Int64]) -> Int64 {
        filter { $0.result == .trashed }.compactMap { sizes[$0.url.path] }.reduce(0, +)
    }

    func summary(sizes: [String: Int64] = [:]) -> String {
        let simulated = count { $0.result == .simulated }
        let result = simulated > 0
            ? String(localized: "Simulation : \(simulated) éléments à supprimer")
            : String(localized: "\(removedCount) éléments supprimés")
        let size = removedSize(sizes)
        let details = [
            size > 0 ? String(localized: "environ \(size.formatted(.byteCount(style: .file))) dans la Corbeille") : nil,
            problems.isEmpty ? nil : String(localized: "\(problems.count) conservés"),
        ]
        return ([result] + details.compactMap { $0 }).joined(separator: ", ")
    }
}
