import SwiftUI
import ButlerDesignSystem

/// The glass is a separate backdrop. Dimming the entire button also dims its SF Symbol.
struct DesktopLens: View {
    var tint: Color? = nil
    var amount: Double = 0.35
    var focus: UnitPoint? = nil
    var pressed = false
    var hasBackdrop = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var light: Color { tint == nil ? .white : Color(red: 1, green: 0.84, blue: 0.64) }

    var body: some View {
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

struct DesktopRouteStyle: ButtonStyle {
    let active: Bool
    let unavailable: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @State private var pointer: CGPoint?
    private let orange = Color(red: 1, green: 0.43, blue: 0.085)

    func makeBody(configuration: Configuration) -> some View {
        let inside = enabled && pointer != nil
        let down = configuration.isPressed
        configuration.label
            .shadow(color: unavailable ? .clear : .black.opacity(0.70), radius: 1.4, y: 0.6)
            .shadow(color: unavailable ? .clear : .black.opacity(0.30), radius: 4, y: 1)
            .background {
                if unavailable {
                    Capsule().fill(ThemePalette.default.cream)
                        .overlay(DiagonalCautionStripes(color: .black.opacity(0.03)).clipShape(Capsule()))
                } else {
                    GeometryReader { geo in
                        DesktopLens(tint: active ? orange : nil,
                                    amount: active ? 0.38 : 0.44,
                                    focus: inside && !reduced ? pointer.map {
                                        UnitPoint(x: $0.x / max(1, geo.size.width), y: $0.y / max(1, geo.size.height))
                                    } : nil, pressed: down)
                    }
                }
            }
            .contentShape(Capsule())
            .scaleEffect(reduced ? 1 : (down ? 0.976 : 1))
            .opacity(enabled ? 1 : 0.64)
            .animation(reduced ? nil : LiquidMotion.press, value: down)
            .onContinuousHover { phase in
                guard !reduced else { return }
                switch phase {
                case .active(let point): pointer = point
                case .ended: pointer = nil
                }
            }
    }
}

// The morphing tab interaction is adapted from LiquidGlassTabBars, MIT.
// See Resources/ThirdPartyNotices.txt. Button titles and hit targets stay above
// the native glass container to avoid dimming the symbols on macOS.
struct DesktopGlassTools: View {
    enum Tool: String, Identifiable {
        case account, restore, refresh, more
        var id: Self { self }
        var icon: String {
            switch self {
            case .account: "person.crop.circle"
            case .restore: "arrow.uturn.backward"
            case .refresh: "arrow.clockwise"
            case .more: "ellipsis"
            }
        }
        var title: String {
            switch self {
            case .account: "官方登录"
            case .restore: "恢复原配置"
            case .refresh: "刷新状态"
            case .more: "更多操作"
            }
        }
    }

    let installed: Bool
    let readable: Bool
    let canRestore: Bool
    let refreshSpin: Double
    let confirming: Bool
    @Binding var open: Bool
    @Binding var hovered: Tool?
    let perform: (Tool) -> Void

    @FocusState private var focused: Tool?
    @State private var pressed: Tool?
    @State private var holdSpace = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var items: [Tool] {
        var result = [Tool]()
        if installed { result.append(.account) }
        if canRestore { result.append(.restore) }
        result.append(.refresh)
        return result
    }

    var body: some View {
        let expanded = open && items.count > 1 && !confirming
        let roles = items.count > 1 ? items + [.more] : items
        let active = confirming ? nil : pressed ?? hovered ?? focused
        let spread = expanded || (items.count == 1 && !confirming)
        let tall = expanded || (holdSpace && !reduced)
        LiquidDeck(
            roles: roles, active: active, readable: readable, refreshSpin: refreshSpin,
            hovered: $hovered, pressed: $pressed, focus: $focused,
            spread: spread ? 1 : 0, pressure: pressed == nil || reduced ? 0 : 1,
            emphasis: weights(roles, active),
            perform: { tool in
                if tool == .more {
                    hovered = nil
                    open.toggle()
                } else {
                    perform(tool)
                }
            }
        )
        // A click releases pressure and changes spread in the same transaction.
        // Give the split priority over the shorter press and hover springs.
        .animation(reduced ? nil : .spring(response: 0.72, dampingFraction: 0.76), value: spread)
        .animation(reduced ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: active)
        .animation(reduced ? nil : LiquidMotion.press, value: pressed)
        .opacity(confirming ? 0 : 1)
        .animation(reduced ? nil : .easeOut(duration: 0.11).delay(confirming ? 0.04 : 0.09), value: confirming)
        .disabled(confirming)
        .allowsHitTesting(!confirming)
        .accessibilityHidden(confirming)
        .frame(height: tall ? LiquidControlLayout.height : LiquidControlLayout.compactHeight, alignment: .top)
        .frame(maxWidth: .infinity)
        // The NSPanel resizes as soon as SwiftUI measures its content. Let the
        // meniscus clear the bottom edge before asking AppKit to shrink it.
        .task(id: expanded) {
            if expanded {
                holdSpace = true
            } else {
                if !reduced && holdSpace {
                    do { try await Task.sleep(for: .milliseconds(330)) } catch { return }
                }
                holdSpace = false
            }
        }
        .onChange(of: confirming) { _, showing in
            if showing {
                hovered = nil
                pressed = nil
                focused = nil
            }
        }
        .onDisappear { hovered = nil }
    }

    private func weights(_ roles: [Tool], _ active: Tool?) -> LiquidDeck.Weights {
        func value(_ i: Int) -> CGFloat { roles.indices.contains(i) && active == roles[i] ? 1 : 0 }
        return .init(.init(value(0), value(1)), .init(value(2), value(3)))
    }
}

/// All three passes use the same interpolated frames. The symbols never belong
/// to the blur layer, and hit targets stay attached to the moving droplets.
private struct LiquidDeck: View, Animatable {
    typealias Tool = DesktopGlassTools.Tool
    typealias Pair = AnimatablePair<CGFloat, CGFloat>
    typealias Weights = AnimatablePair<Pair, Pair>
    let roles: [Tool]
    let active: Tool?
    let readable: Bool
    let refreshSpin: Double
    @Binding var hovered: Tool?
    @Binding var pressed: Tool?
    var focus: FocusState<Tool?>.Binding
    nonisolated var spread: CGFloat
    nonisolated var pressure: CGFloat
    nonisolated var emphasis: Weights
    let perform: (Tool) -> Void

    @State private var pointer: CGPoint?
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var interactive

    nonisolated var animatableData: AnimatablePair<Pair, Weights> {
        get { .init(.init(spread, pressure), emphasis) }
        set {
            spread = newValue.first.first
            pressure = newValue.first.second
            emphasis = newValue.second
        }
    }

    var body: some View {
        let drops = LiquidControlLayout.drops(
            count: roles.last == .more ? roles.count - 1 : roles.count,
            spread: spread,
            emphasis: [emphasis.first.first, emphasis.first.second, emphasis.second.first, emphasis.second.second],
            pressure: pressure
        )
        let metal = !opaque && contrast != .increased && LiquidCluster.supported
        ZStack(alignment: .topLeading) {
            if !opaque {
                // Nested native glass may lag a frame when two capsules cross.
                // Let the shared meniscus take over during the actual split.
                ForEach(roles.indices, id: \.self) { i in
                    let rect = drops[i].frame
                    let resting = min(1, max(0, (spread - 0.77) * 5))
                    // The bottom button shares the panel glass directly. Another
                    // native layer there can leave a rectangular highlight.
                    let transmission = roles[i] == .more ? (metal ? 0 : 1) : resting
                    Color.clear
                        .frame(width: max(0.1, rect.width), height: max(0.1, rect.height))
                        .glassEffect(.clear, in: .capsule)
                        .opacity(transmission * (metal ? 0.36 : 0.45))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
            if metal {
                LiquidCluster(drops, light: reduced || active == nil ? nil : pointer)
            }
            ForEach(roles.indices, id: \.self) { i in
                control(roles[i], drop: drops[i], metal: metal)
            }
        }
        .frame(width: LiquidControlLayout.width, height: LiquidControlLayout.height)
        .onContinuousHover { phase in
            guard !reduced else { return }
            switch phase {
            case .active(let p): pointer = p
            case .ended: pointer = nil
            }
        }
    }

    private func control(_ tool: Tool, drop: LiquidCluster.Drop, metal: Bool) -> some View {
        let rect = drop.frame
        let close = tool == .more && spread > 0.5
        let enabled = interactive && (tool != .account || readable)
        let opacity = tool == .more ? 1 : min(1, max(0, (spread - 0.55) * 4))
        let turn = min(1, max(0, (spread - 0.30) * 2.5))
        return Button {
            perform(tool)
        } label: {
            HStack(spacing: 0) {
                if tool == .more {
                    ZStack {
                        Image(systemName: tool.icon)
                            .scaleEffect(1 - turn * 0.52)
                            .opacity(max(0, 1 - 2 * turn))
                        Image(systemName: "xmark")
                            .rotationEffect(.degrees(-45 * (1 - turn)))
                            .scaleEffect(0.5 + turn * 0.5)
                            .opacity(max(0, 2 * turn - 1))
                    }
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 25)
                } else {
                    Image(systemName: tool.icon)
                        .font(.system(size: 21, weight: .medium))
                        .rotationEffect(.degrees(tool == .refresh ? refreshSpin : 0))
                        .frame(width: 25)
                    Text(tool.title)
                        .font(.system(size: 14, weight: .semibold))
                        .fixedSize().padding(.leading, 7)
                        .frame(width: 80 * drop.lift, alignment: .leading)
                        .clipped().opacity(min(1, max(0, (drop.lift - 0.55) * 2.4)))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.70), radius: 1.5, y: 0.6)
            .frame(width: rect.width, height: rect.height)
            .clipShape(Capsule())
            .background {
                if !metal {
                    DesktopLens(tint: active == tool ? .orange : nil, hasBackdrop: true)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(OrbPressStyle { down in
            if down { pressed = tool }
            else if pressed == tool { pressed = nil }
        })
        .focused(focus, equals: tool)
        .disabled(!enabled || opacity < 0.98)
        .allowsHitTesting(opacity >= 0.98)
        .opacity(opacity * (tool == .account && !readable ? 0.48 : 1))
        .accessibilityHidden(opacity < 0.98)
        .accessibilityLabel(close ? "收起操作" : tool.title)
        .help(close ? "收起操作" : tool.title)
        .onHover { inside in
            if inside && enabled && opacity >= 0.98 { hovered = tool }
            else if hovered == tool { hovered = nil }
        }
        .position(x: rect.midX, y: rect.midY)
    }
}

/// Observe the system button press without replacing native click or key handling.
private struct OrbPressStyle: ButtonStyle {
    var update: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, down in update(down) }
            .onDisappear { if configuration.isPressed { update(false) } }
    }
}
