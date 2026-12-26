import SwiftUI

public enum GlassControlRim {
    public static let lineWidth: CGFloat = 0.75
    public static let clearEdgeWidth: CGFloat = 1.2
    public static let stops: [(location: Double, opacity: Double)] = [
        (0, 0.48), (0.28, 0.15), (0.60, 0.055), (1, 0.24)
    ]
}

public struct SplitPillShape: InsettableShape {
    public var radii: RectangleCornerRadii?
    public var insetAmount: CGFloat
    public var glassEdgeWidth: CGFloat?

    public init(radii: RectangleCornerRadii? = nil, insetAmount: CGFloat = 0, glassEdgeWidth: CGFloat? = nil) {
        self.radii = radii
        self.insetAmount = insetAmount
        self.glassEdgeWidth = glassEdgeWidth
    }

    public func path(in rect: CGRect) -> Path {
        let inset = insetAmount + (glassEdgeWidth ?? 0) / 2
        let insetRect = rect.insetBy(dx: inset, dy: inset)
        let path: Path
        if let radii {
            let r = RectangleCornerRadii(
                topLeading: max(0, radii.topLeading - inset),
                bottomLeading: max(0, radii.bottomLeading - inset),
                bottomTrailing: max(0, radii.bottomTrailing - inset),
                topTrailing: max(0, radii.topTrailing - inset)
            )
            path = UnevenRoundedRectangle(cornerRadii: r, style: .continuous).path(in: insetRect)
        } else {
            path = Capsule(style: .continuous).path(in: insetRect)
        }
        return glassEdgeWidth.map { path.strokedPath(StrokeStyle(lineWidth: $0)) } ?? path
    }

    public func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

public struct GlassControlButtonStyle: ButtonStyle {
    public var accent: Color?
    public var tint: Color?
    public var regular: Bool
    public var edgeOnly: Bool
    public var contentPadding: EdgeInsets?
    public var radii: RectangleCornerRadii?
    @State private var hoverLocation: CGPoint?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        accent: Color? = nil,
        tint: Color? = nil,
        regular: Bool = false,
        edgeOnly: Bool = false,
        contentPadding: EdgeInsets? = nil,
        radii: RectangleCornerRadii? = nil
    ) {
        self.accent = accent
        self.tint = tint
        self.regular = regular
        self.edgeOnly = edgeOnly
        self.contentPadding = contentPadding
        self.radii = radii
    }

    public static var action: Self {
        Self(contentPadding: EdgeInsets(top: 5, leading: 11, bottom: 5, trailing: 11))
    }

    @Environment(\.panelAppearance) private var appearance

    @ViewBuilder public func makeBody(configuration: Configuration) -> some View {
        if appearance.usesMacControls {
            configuration.label
                .padding(contentPadding ?? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .background { MacControlFace(pressed: configuration.isPressed) }
                .contentShape(Rectangle())
        } else {
            glassBody(configuration)
        }
    }

    @ViewBuilder private func glassBody(_ configuration: Configuration) -> some View {
        let pressed = isEnabled && configuration.isPressed
        let pointer = isEnabled ? hoverLocation : nil
        let activeHover = pointer != nil
        let rimIntensity = pressed ? 1.30 : (activeHover ? 1.12 : 1)
        let shape = SplitPillShape(radii: radii)
        let materialShape = SplitPillShape(radii: radii, glassEdgeWidth: edgeOnly ? GlassControlRim.clearEdgeWidth : nil)
        let baseGlass: Glass = regular ? .regular : .clear
        let glass: Glass = tint.map { baseGlass.tint($0) } ?? baseGlass

        Group {
            if let contentPadding {
                configuration.label.padding(contentPadding)
            } else {
                configuration.label
            }
        }
        .contentShape(shape)
        .glassEffect(glass.interactive(isEnabled), in: materialShape)
        .glassControlRim(color: accent ?? .white, intensity: rimIntensity, radii: radii)
        .overlay {
            if let pointer {
                GeometryReader { proxy in
                    let size = proxy.size
                    let center = UnitPoint(
                        x: min(1, max(0, pointer.x / max(1, size.width))),
                        y: min(1, max(0, pointer.y / max(1, size.height)))
                    )
                    shape.strokeBorder(
                        RadialGradient(
                            colors: [.white.opacity(pressed ? 0.72 : 0.42), .clear],
                            center: center,
                            startRadius: 0,
                            endRadius: max(13, size.height * 0.85)
                        ),
                        lineWidth: GlassControlRim.lineWidth
                    )
                }
                .allowsHitTesting(false)
            }
        }
        .scaleEffect(reduceMotion ? 1 : (pressed ? 0.97 : 1))
        .opacity(isEnabled ? 1 : 0.55)
        .animation(reduceMotion ? nil : LiquidMotion.press, value: pressed)
        .animation(.easeOut(duration: 0.16), value: activeHover)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): hoverLocation = location
            case .ended: hoverLocation = nil
            }
        }
    }
}

private struct ButlerCardBackingModifier: ViewModifier {
    let theme: ThemePalette
    let classicTint: Color
    let active: Bool
    let fusing: Bool
    let cornerRadius: CGFloat
    let borderOpacity: Double
    @Environment(\.panelAppearance) private var appearance
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        let liquid = appearance == .liquid
        let tint = liquid ? theme.liquidCardTint(increasedContrast: contrast == .increased) : classicTint
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        // An identity glass effect on a parent still flattens the native glass
        // inside its children on a translucent NSPanel. Omit that layer entirely.
        Group {
            if !active {
                content
            } else if let finish = theme.finish {
                content.background { MaterialCard(style: appearance, finish: finish) }
            } else if appearance.usesMacControls {
                content.background { MacCard(style: appearance).allowsHitTesting(false) }
            } else if opaque {
                content.background(theme.espresso, in: shape)
            } else if liquid && !fusing {
                content.background { shape.fill(tint) }
            } else {
                content.butlerPanelGlass(tint, cornerRadius: cornerRadius)
            }
        }
        .overlay {
            if active && theme.finish == nil && !appearance.usesMacControls && borderOpacity > 0.01 {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.22 * borderOpacity), location: 0.0),
                            .init(color: .clear, location: 0.18),
                            .init(color: .clear, location: 0.84),
                            .init(color: .white.opacity(0.07 * borderOpacity), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.65
                )
                .shadow(color: tint.opacity(0.45 * borderOpacity), radius: 4, y: 1.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

public extension View {
    // Avoid a masked glass layer here. On transparent NSPanels its edge composites black.
    func clearLensEdge(active: Bool = true) -> some View {
        background {
            if active {
                Capsule().fill(LinearGradient(stops: [
                    .init(color: .white.opacity(0.16), location: 0),
                    .init(color: .white.opacity(0.02), location: 0.28),
                    .init(color: .clear, location: 0.76),
                    .init(color: .white.opacity(0.065), location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
            }
        }
    }

    func glassControlRim(color: Color = .white, intensity: Double = 1, radii: RectangleCornerRadii? = nil) -> some View {
        overlay {
            SplitPillShape(radii: radii)
                .strokeBorder(
                    LinearGradient(
                        stops: GlassControlRim.stops.map {
                            .init(color: color.opacity($0.opacity * intensity), location: $0.location)
                        },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: GlassControlRim.lineWidth
                )
                .allowsHitTesting(false)
        }
    }

    func butlerPanelGlass(_ tint: Color, active: Bool = true, cornerRadius: CGFloat = 20) -> some View {
        glassEffect(active ? .clear.tint(tint) : .identity, in: .rect(cornerRadius: cornerRadius))
    }

    func butlerCrystalCard(
        _ theme: ThemePalette = .default,
        tint: Color? = nil,
        fillHeight: Bool = false,
        isGlassActive: Bool = true,
        fusing: Bool = false,
        cornerRadius: CGFloat = 20,
        borderOpacity: Double = 1.0
    ) -> some View {
        padding(isGlassActive ? 12 : 4)
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .foregroundStyle(theme.primaryText)
            .transformEnvironment(\.colorScheme) { if !theme.macControls { $0 = .dark } }
            .modifier(ButlerCardBackingModifier(
                theme: theme, classicTint: tint ?? theme.cardTint,
                active: isGlassActive, fusing: fusing,
                cornerRadius: cornerRadius, borderOpacity: borderOpacity
            ))
    }
}
