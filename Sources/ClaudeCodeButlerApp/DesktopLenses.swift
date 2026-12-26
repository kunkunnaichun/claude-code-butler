import ButlerCore
import SwiftUI
import ButlerDesignSystem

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
            case .account: L("官方登录", "Official account")
            case .restore: L("恢复原配置", "Restore profile")
            case .refresh: L("刷新状态", "Refresh")
            case .more: L("更多操作", "More")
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
    @Environment(\.panelAppearance) private var appearance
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
        let metal = appearance == .liquid && !opaque && contrast != .increased && LiquidCluster.supported
        ZStack(alignment: .topLeading) {
            if appearance == .liquid && !opaque {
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
            .foregroundStyle(appearance.usesMacControls ? Color.primary : .white)
            .shadow(color: .black.opacity(appearance.usesMacControls ? 0 : 0.70), radius: 1.5, y: 0.6)
            .frame(width: rect.width, height: rect.height)
            .clipShape(Capsule())
            .background {
                if appearance.usesMacControls {
                    MacControlFace(pressed: pressed == tool)
                } else if appearance == .classic {
                    let tint = ThemePalette.default.tileGlassTint(hovering: active == tool)
                    Capsule().fill(opaque ? ThemePalette.default.espresso : .clear)
                        .glassEffect(opaque ? .identity : .clear.tint(tint), in: .capsule)
                        .overlay(Capsule().strokeBorder(.white.opacity(active == tool ? 0.20 : 0.09), lineWidth: 0.6))
                        .allowsHitTesting(false)
                } else if !metal {
                    LiquidLens(tint: active == tool ? .orange : nil, hasBackdrop: true)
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
        .accessibilityLabel(close ? L("收起操作", "Less") : tool.title)
        .help(close ? L("收起操作", "Less") : tool.title)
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
