import SwiftUI

public enum LiquidMotion {
    public static let settle = Animation.spring(duration: 0.36, bounce: 0.29)
    public static let press = Animation.spring(duration: 0.20, bounce: 0.14)
}

/// Keep the hit target still while the complete glass surface moves.
private struct LiquidLift: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @State private var inside = false
    let amount: CGFloat
    func body(content: Content) -> some View {
        content
            .scaleEffect(enabled && inside && !reduced ? 1 + amount : 1)
            .animation(reduced ? nil : LiquidMotion.settle, value: inside)
            .onHover { inside = $0 }
            .onDisappear { inside = false }
    }
}

public extension View {
    func liquidLift(_ amount: CGFloat = 0.045) -> some View {
        modifier(LiquidLift(amount: amount))
    }
}
