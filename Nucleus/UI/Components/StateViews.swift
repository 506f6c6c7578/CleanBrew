import NucleusCore
import SwiftUI

struct Activity {
    let title: LocalizedStringResource
    var detail: String?
    var progress: WorkProgress?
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
        }
        .frame(minWidth: 190, maxWidth: 300)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .background(.background.opacity(0.75), in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.separator) }
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .padding(20)
        .accessibilityElement(children: .combine)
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

struct OutcomeSummary: View {
    let outcomes: [CleaningOutcome]
    let onDismiss: () -> Void

    var body: some View {
        if !outcomes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: outcomes.problems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(outcomes.problems.isEmpty ? .safe : .caution)
                    Text(outcomes.summary).fontWeight(.medium)
                    Spacer(minLength: 8)
                    Button("Masquer", systemImage: "xmark", action: onDismiss)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                ProblemList(problems: outcomes.problems)
            }
            .padding(12)
            .card()
        }
    }
}

struct ProblemList: View {
    private static let maximumHeight: CGFloat = 130

    let problems: [CleaningOutcome]

    var body: some View {
        if !problems.isEmpty {
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
            }
            .frame(maxHeight: Self.maximumHeight)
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

    var summary: String {
        let simulated = count { $0.result == .simulated }
        let result = simulated > 0
            ? String(localized: "Simulation : \(simulated) éléments à supprimer")
            : String(localized: "\(removedCount) éléments supprimés")
        guard !problems.isEmpty else { return result }
        return [result, String(localized: "\(problems.count) conservés")].joined(separator: ", ")
    }
}
