import SwiftUI

extension CaseIterable where Self: Equatable {
    var position: Int { Array(Self.allCases).firstIndex(of: self) ?? 0 }
}

extension View {
    func slides(along axis: Axis, position: Int) -> some View {
        modifier(PageSlide(axis: axis, position: position))
    }

    func appears(from edge: Edge?) -> some View {
        modifier(EdgeAppearance(edge: edge))
    }

    func animates(_ value: some Equatable) -> some View {
        modifier(ChangeAnimation(value: value))
    }
}

private struct PageSlide: ViewModifier {
    private struct Movement: Equatable {
        var count = 0
        var direction: CGFloat = 1
    }

    private struct Placement {
        var offset: CGFloat = 0
        var opacity = 1.0
    }

    private static let distance: CGFloat = 36

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var movement = Movement()
    let axis: Axis
    let position: Int

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: Placement(), trigger: movement) { view, placement in
                view
                    .offset(x: axis == .horizontal ? placement.offset : 0, y: axis == .vertical ? placement.offset : 0)
                    .opacity(placement.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.offset) {
                    MoveKeyframe(reducesMotion ? 0 : movement.direction * Self.distance)
                    SpringKeyframe(0, duration: 0.35, spring: .snappy)
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0)
                    CubicKeyframe(1, duration: 0.22)
                }
            }
            .onChange(of: position) { old, new in
                movement = Movement(count: movement.count + 1, direction: new > old ? 1 : -1)
            }
    }
}

private struct EdgeAppearance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let edge: Edge?

    func body(content: Content) -> some View {
        content.transition(movement.map { $0.combined(with: .opacity) } ?? .opacity)
    }

    private var movement: AnyTransition? { reducesMotion ? nil : edge.map(AnyTransition.move) }
}

private struct ChangeAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reducesMotion ? nil : .snappy, value: value)
    }
}
