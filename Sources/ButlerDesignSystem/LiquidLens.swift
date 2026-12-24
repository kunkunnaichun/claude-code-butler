import SwiftUI

/// The glass is a separate backdrop. Dimming the entire button also dims its SF Symbol.
public struct LiquidLens: View {
    private let tint: Color?
    private let amount: Double
    private let focus: UnitPoint?
    private let pressed: Bool
    private let hasBackdrop: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var light: Color { tint == nil ? .white : Color(red: 1, green: 0.84, blue: 0.64) }

    public init(tint: Color? = nil, amount: Double = 0.35, focus: UnitPoint? = nil,
                pressed: Bool = false, hasBackdrop: Bool = false) {
        self.tint = tint
        self.amount = amount
        self.focus = focus
        self.pressed = pressed
        self.hasBackdrop = hasBackdrop
    }

    public var body: some View {
        ZStack {
            if opaque {
                Capsule().fill(Color(white: 0.15))
            } else if !hasBackdrop {
                Color.clear.glassEffect(.clear, in: .capsule).opacity(amount)
            }
            Capsule().fill(.black.opacity(contrast == .increased ? 0.50 : 0.12))
            if let tint {
                Capsule().fill(LinearGradient(stops: [
                    .init(color: tint.opacity(0.55), location: 0),
                    .init(color: tint.opacity(0.42), location: 0.38),
                    .init(color: tint.opacity(0.31), location: 0.77),
                    .init(color: tint.opacity(0.48), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            // A narrow reflection follows the inner wall. The centre stays clear.
            Capsule().strokeBorder(
                LinearGradient(colors: [light.opacity(0.27), .clear, .clear, light.opacity(0.17)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 4.2)
                .blur(radius: 1.9)
            Capsule().strokeBorder(
                LinearGradient(stops: [
                    .init(color: light.opacity(0.56), location: 0),
                    .init(color: light.opacity(0.10), location: 0.32),
                    .init(color: light.opacity(0.04), location: 0.66),
                    .init(color: light.opacity(0.41), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85)
            if tint != nil {
                Capsule().strokeBorder(LinearGradient(stops: [
                    .init(color: .white.opacity(0.44), location: 0.12),
                    .init(color: .clear, location: 0.41),
                    .init(color: .clear, location: 0.68),
                    .init(color: light.opacity(0.35), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            if let focus {
                Capsule().fill(RadialGradient(colors: [light.opacity(pressed ? 0.32 : 0.12), .clear],
                                               center: focus, startRadius: 0, endRadius: 64))
                Capsule().strokeBorder(
                    RadialGradient(colors: [.white.opacity(0.89), .clear], center: focus,
                                   startRadius: 2, endRadius: 52), lineWidth: 1.4)
            }
        }
        .clipShape(Capsule())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
