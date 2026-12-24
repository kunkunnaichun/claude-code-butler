import AppKit
import SwiftUI
import Combine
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
    @State private var seasonal: NSImage?

    private func refreshIcon() {
        let name = SeasonalIcon.name(at: Date())
        seasonal = name.flatMap {
            Bundle.main.url(forResource: $0, withExtension: "png", subdirectory: "SeasonalIcons")
        }.flatMap { NSImage(contentsOf: $0) }
        NSApp.applicationIconImage = seasonal
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let hot = state.hovering && !reduced
            let diameter = max(0, side - (hot ? 1 : 5))
            if let seasonal {
                Image(nsImage: seasonal)
                    .resizable().scaledToFit()
                    .frame(width: side, height: side)
                    .scaleEffect(hot ? 1.08 : 1)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            } else {
                Image(systemName: "asterisk")
                    .font(.system(size: min(14, side * 0.54), weight: .bold))
                    .rotationEffect(.degrees(hot ? 30 : 0))
                    .frame(width: diameter, height: diameter)
                    .background(.primary.opacity(opaque ? 0.14 : 0.03), in: Circle())
                    .glassEffect(opaque ? .identity : .clear.tint(state.visible
                        ? ThemePalette.default.terracotta.opacity(0.28) : .white.opacity(0.07)), in: .circle)
                    .overlay(Circle().strokeBorder(.primary.opacity(hot ? 0.38 : 0.15), lineWidth: 0.6))
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .animation(reduced ? nil : LiquidMotion.settle, value: hot)
                    .animation(reduced ? nil : LiquidMotion.settle, value: state.visible)
            }
        }
        .onAppear { refreshIcon() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshIcon() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refreshIcon() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in refreshIcon() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in refreshIcon() }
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
