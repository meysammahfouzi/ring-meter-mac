import SwiftUI

/// How things appear when the pointer arrives: they pop in one after another, and leave together.
enum RevealTiming {
    /// The wait before the item at this place in its group starts.
    static func delay(order: Int, showing: Bool) -> Double {
        showing ? 0.045 * Double(order) : 0
    }
}

private struct Reveal: ViewModifier {
    let shown: Bool
    let order: Int
    /// Where it comes from, relative to where it ends up.
    let from: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(visible || reduceMotion ? 1 : 0.4)
            .offset(visible || reduceMotion ? .zero : from)
            .opacity(visible ? 1 : 0)
            .onAppear { update(shown) }
            .onChange(of: shown) { update($0) }
    }

    private func update(_ showing: Bool) {
        // On the next turn, once a window that grows for the pointer has settled: otherwise
        // the move to the new place gets animated too.
        RunLoop.main.perform(inModes: [.common]) {
            let motion: Animation = showing
                ? .spring(response: 0.35, dampingFraction: 0.62).delay(RevealTiming.delay(order: order, showing: true))
                : .easeIn(duration: 0.15)
            withAnimation(motion) { visible = showing }
        }
    }
}

extension View {
    /// Pops the view in while `shown`; `order` staggers the items of a group.
    func reveal(_ shown: Bool, order: Int = 0, from: CGSize = CGSize(width: 0, height: 8)) -> some View {
        modifier(Reveal(shown: shown, order: order, from: from))
    }
}
