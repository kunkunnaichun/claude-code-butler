import AppKit
import SwiftUI
import ButlerDesignSystem

@Observable @MainActor
final class MenuGlassState {
    var hovering = false
    var visible = false
}

private struct MenuOrb: View {
    let state: MenuGlassState
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let hot = state.hovering && !reduced
            let diameter = max(0, side - (hot ? 1 : 5))
            Image(systemName: "asterisk")
                .font(.system(size: min(14, side * 0.54), weight: .bold))
                .rotationEffect(.degrees(hot ? 30 : 0))
                .frame(width: diameter, height: diameter)
                // The status item sits on the system menu bar, independent of the panel material.
                // A glass backdrop here can sample an opaque black status window.
                .background(Circle().fill(.white.opacity(opaque ? 0 : (state.visible ? 0.14 : 0.06))))
                .overlay(Circle().strokeBorder(.white.opacity(hot || opaque ? 0.96 : 0.72), lineWidth: 0.9))
                .frame(width: geometry.size.width, height: geometry.size.height)
                .animation(reduced ? nil : LiquidMotion.settle, value: hot)
                .animation(reduced ? nil : LiquidMotion.settle, value: state.visible)
        }
        .accessibilityHidden(true)
    }
}

/// NSStatusBarButton remains the only click target and accessibility element.
final class MenuGlass: NSView {
    let state = MenuGlassState()
    private var tracking: NSTrackingArea?
    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        let host = NSHostingView(rootView: MenuOrb(state: state))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { state.hovering = true }
    override func mouseExited(with event: NSEvent) { state.hovering = false }
}
