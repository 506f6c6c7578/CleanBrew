import NucleusCore
import SwiftUI

struct Toast: Identifiable {
    let id = UUID()
    let message: String
    var isProblem = false
    var problems: [CleaningOutcome] = []

    var duration: Duration { isProblem ? .seconds(12) : .seconds(5) }
}

extension Toast {
    init(outcomes: [CleaningOutcome], sizes: [String: Int64] = [:]) {
        self.init(message: outcomes.summary(sizes: sizes), isProblem: !outcomes.problems.isEmpty, problems: outcomes.problems)
    }
}

struct ToastStack: View {
    private static let width: CGFloat = 340
    private static let margin: CGFloat = 14

    @Environment(AppState.self) private var state
    @State private var isExpanded = false
    @State private var isHovered = false

    var body: some View {
        CardStack(items: state.toasts, edge: .trailing, isExpanded: $isExpanded) { toast, placement in
            ToastCard(toast: toast, placement: placement, isPaused: isHovered) {
                if state.toasts.count > 1 { isExpanded.toggle() }
            } onDismiss: {
                state.dismiss(toast)
            }
        }
        .onHover { isHovered = $0 }
        .onChange(of: state.toasts.isEmpty) { isHovered = false }
        .frame(width: Self.width)
        .padding(Self.margin)
    }
}

private struct ToastCard: View {
    private static let dismissalDistance: CGFloat = 80

    @State private var offset: CGFloat = 0

    let toast: Toast
    let placement: CardPlacement
    let isPaused: Bool
    let onToggle: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: toast.isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(toast.isProblem ? .caution : .safe)
                    .accessibilityHidden(true)
                Text(toast.message).fontWeight(.medium)
                Spacer(minLength: 8)
                WaitingCount(count: placement.waitingCount)
                Button("Masquer", systemImage: "xmark", action: onDismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Masquer")
            }
            ProblemList(problems: toast.problems)
        }
        .padding(14)
        .collapsed(placement.isCollapsed)
        .card(cornerRadius: 12)
        .compositingGroup()
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .contentShape(.rect)
        .offset(x: offset)
        .animates(offset)
        .gesture(swipe)
        .onTapGesture(perform: onToggle)
        .accessibilityAction(named: Text("Tout afficher"), onToggle)
        .onChange(of: placement.isFront, initial: true) { if placement.isFront { AccessibilityNotification.Announcement(toast.message).post() } }
        .task(id: isExpiring) { await dismissAfterDelay() }
    }

    private var isExpiring: Bool { placement.isFront && !isPaused }

    private var swipe: some Gesture {
        DragGesture()
            .onChanged { offset = max(0, $0.translation.width) }
            .onEnded { value in
                if value.predictedEndTranslation.width > Self.dismissalDistance { onDismiss() } else { offset = 0 }
            }
    }

    private func dismissAfterDelay() async {
        guard isExpiring else { return }
        do { try await Task.sleep(for: toast.duration) } catch { return }
        onDismiss()
    }
}
