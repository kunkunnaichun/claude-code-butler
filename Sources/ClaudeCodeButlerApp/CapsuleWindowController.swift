import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI

enum DashboardMetrics {
    static let width: CGFloat = 560
    static let maximumHeight: CGFloat = 672

    static func height(for content: CGFloat) -> CGFloat {
        min(maximumHeight, max(320, content + 112))
    }
}

struct SingleCapsuleLabel: View {
    let viewModel: ButlerViewModel
    let onOpen: () -> Void
    private var statusText: String {
        if let status = viewModel.installProgress { return status }
        if let update = viewModel.availableUpdate {
            return L("新版本 v\(update.version)", "Update v\(update.version)")
        }
        if viewModel.desktopSelected { return L("桌面端", "Desktop") }
        guard let usage = viewModel.claudeUsage else { return L("查看用量", "View usage") }
        return L("今天 \(usage.today.calls) 次", "\(usage.today.calls) calls today")
    }

    var body: some View {
        CapsuleFace(title: L(viewModel.config.displayName, "Claude Code Butler"),
                    statusText: statusText, hasUpdate: viewModel.availableUpdate != nil,
                    edge: viewModel.panelEdge, style: viewModel.preferences.panelAppearance, onOpen: onOpen)
            .task { await viewModel.refreshUsage() }
    }
}

/// Pure presentation shared by the live capsule and the settings demonstration.
struct CapsuleFace: View {
    let title: String
    let statusText: String
    let hasUpdate: Bool
    let edge: PanelEdge
    let style: PanelAppearance
    let onOpen: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: "asterisk")
                    .frame(width: 17)
                    .rotationEffect(.degrees(hovering && !reduced ? 30 : 0))
                    .scaleEffect(hovering && !reduced ? 1.15 : 1)
                    .animation(reduced ? nil : LiquidMotion.settle, value: hovering)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 5)
                if hasUpdate {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                }
                Text(statusText)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                Image(systemName: edge.expandSymbol)
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 15)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(style == .paper ? Color.white : Color.primary)
        .background {
            if style == .graphite || style == .platinum || style == .aqua {
                MacControlFace(pressed: hovering)
            } else if style == .paper || style == .sequoia {
                MacPanelBackdrop()
            }
        }
        .transformEnvironment(\.colorScheme) { if style.usesMacControls { $0 = style.scheme(system: systemScheme) } }
        .environment(\.panelAppearance, style)
        .onHover { hovering = $0 }
    }
}

/// Manages the single floating capsule anchored under the menu bar icon with exact original dimensions,
/// menu-bar flight animation, directional hover rim glows, elastic drag glass, and Liquid Glass mask morph.
@MainActor
final class CapsuleWindowController: NSObject, NSWindowDelegate {
    private let viewModel: ButlerViewModel
    private let statusItem: NSStatusItem
    private let panel: DismissiblePanel

    func updateLanguage() {
        panel.title = L(viewModel.config.displayName, "Claude Code Butler")
    }

    private let panelSurface = NSView()
    private let contentStage = NSView()
    private let glassClip = NSView()
    private var expandedGlass: CapsuleGlassSurface?
    private var currentContent: NSView?
    private var dragGlass: CapsuleDragGlass?
    private var outsideClickMonitor: Any?
    private var contentPlacement: (top: NSLayoutConstraint, x: NSLayoutConstraint, width: NSLayoutConstraint)?
    private var menuFlight: (frame: NSRect, anchor: NSPoint)?
    private var menuAnimationID = 0
    private var menuGlass: MenuGlass? {
        statusItem.button?.subviews.compactMap { $0 as? MenuGlass }.first
    }
    private var expanded = false
    private var dismissing = false
    private var wideReport = false
    private var transitioning = false
    private var pendingCollapse = false

    private let menuOpenDuration: TimeInterval = 0.62
    private let menuCloseDuration: TimeInterval = 0.48
    private let panelMotionDuration: TimeInterval = 0.42
    private let panelMotionCurve = CAMediaTimingFunction(controlPoints: 0.3, 0.12, 0.15, 1)
    private let capsuleSize = NSSize(width: 326, height: 40)
    private var measuredDashboardHeight: CGFloat?
    private var dashboardSize: NSSize {
        let height = measuredDashboardHeight ?? (viewModel.desktopSelected ? 374 : DashboardMetrics.maximumHeight)
        return NSSize(width: DashboardMetrics.width, height: height)
    }

    init(viewModel: ButlerViewModel, statusItem: NSStatusItem) {
        self.viewModel = viewModel
        self.statusItem = statusItem

        let initialFrame = NSRect(origin: .zero, size: capsuleSize)
        panel = DismissiblePanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.title = L(viewModel.config.displayName, "Claude Code Butler")
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.dismissOneLevel() }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        glassClip.frame = initialFrame
        glassClip.wantsLayer = true
        glassClip.layer?.masksToBounds = true

        contentStage.frame = initialFrame
        contentStage.autoresizingMask = [.width, .height]
        contentStage.wantsLayer = true
        contentStage.layer?.masksToBounds = true

        panelSurface.frame = glassClip.bounds
        panelSurface.autoresizingMask = [.width, .height]
        configureGlassEdge(panelSurface, radius: 30)
        panelSurface.layer?.borderWidth = 0
        panelSurface.layer?.backgroundColor = CapsuleGlassSurface.backing
        panelSurface.alphaValue = 0

        glassClip.addSubview(panelSurface)
        glassClip.addSubview(contentStage)
        panel.contentView = glassClip

        let cap = makeCapsuleView()
        contentPlacement = place(cap, size: capsuleSize)
        currentContent = cap
    }

    private var dockScreen: NSScreen?
    private var dockClick: NSPoint?

    private func useDock(_ enabled: Bool, point: NSPoint? = nil) {
        dockClick = enabled ? point : nil
        dockScreen = enabled ? (NSScreen.screens.first { screen in
            point.map { screen.frame.contains($0) } ?? false
        } ?? NSScreen.main) : nil
        viewModel.panelEdge = .top
        if let screen = dockScreen {
            viewModel.panelEdge = DockAnchor(screen: screen.frame, visible: screen.visibleFrame, click: dockClick, preferred: PanelEdge.dockPreference).edge
        }
    }

    func showInitialCapsule() {
        useDock(viewModel.preferences.entryLocation == .dock)
        showCapsule(animateEntrance: true)
    }

    func reconcileEntry() {
        let mode = viewModel.preferences.entryLocation
        if (mode == .menu && dockScreen != nil) || (mode == .dock && dockScreen == nil) {
            useDock(mode == .dock)
            reposition()
        }
    }

    private func reposition() {
        guard !transitioning, !dismissing, let (screen, anchor, _) = panelAnchor() else { return }
        if menuFlight != nil { finishMenuMotion(opening: true) }
        panel.setFrame(position(panel.frame.size, anchor: anchor, bounds: screen.visibleFrame), display: true)
        menuGlass?.state.visible = panel.isVisible && dockScreen == nil
    }

    func toggle(fromDock: Bool = false, forceShow: Bool = false) {
        guard !transitioning else {
            if !forceShow { dismissOneLevel() }
            return
        }
        let dock = fromDock || viewModel.preferences.entryLocation == .dock
        if panel.isVisible && !dismissing && dock == (dockScreen != nil) && !forceShow {
            dismissOneLevel()
            return
        }
        useDock(dock, point: dock ? NSEvent.mouseLocation : nil)
        if panel.isVisible && !dismissing {
            reposition()
            panel.makeKeyAndOrderFront(nil)
        } else {
            if menuFlight != nil { finishMenuMotion(opening: false) }
            showCapsule(animateEntrance: true)
        }
    }

    private var wasVisibleBeforeStudio = false

    func suspendForStudio() {
        pendingCollapse = false
        wasVisibleBeforeStudio = wasVisibleBeforeStudio || panel.isVisible
        viewModel.dashboardReady = false
        if menuFlight != nil { finishMenuMotion(opening: true) }
        panel.orderOut(nil)
        menuGlass?.state.visible = false
    }

    func restoreAfterStudio() {
        refreshCapsuleLabelIfCollapsed()
        guard wasVisibleBeforeStudio else { return }
        wasVisibleBeforeStudio = false
        updateGlassTransmission()
        menuGlass?.state.visible = dockScreen == nil
        panel.makeKeyAndOrderFront(nil)
        viewModel.dashboardReady = expanded && !transitioning
    }

    func expandForUpdate() {
        if !panel.isVisible { showCapsule(animateEntrance: false) }
        if !expanded { setExpanded(true) }
    }

    func refreshCapsuleLabelIfCollapsed() {
        guard !expanded, !transitioning,
              let shell = currentContent?.subviews.first as? ElasticCapsuleView else { return }
        syncCapsuleStyle(shell)
    }

    private func syncCapsuleStyle(_ shell: ElasticCapsuleView) {
        let glass = !viewModel.preferences.panelAppearance.usesMacControls
        shell.material.alphaValue = glass ? 1 : 0
        shell.setRimVisible(glass)
    }

    func tearDown() {
        pendingCollapse = false
        finishDragGlass()
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    private func showCapsule(animateEntrance: Bool) {
        guard let (screen, anchor, hasMenuAnchor) = panelAnchor() else { return }
        menuGlass?.state.visible = dockScreen == nil
        let shown = position(capsuleSize, anchor: anchor, bounds: screen.visibleFrame)
        if !animateEntrance || !hasMenuAnchor || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            if menuFlight != nil { finishMenuMotion(opening: true) }
            panel.setFrame(shown, display: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            let fromIcon = menuFlight == nil
            if fromIcon { panel.setFrame(shown, display: false) }
            prepareMenuMotion(frame: panel.frame, anchor: anchor)
            if fromIcon {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for capsule in currentContent?.subviews ?? [] { capsule.layer?.opacity = 0 }
                CATransaction.commit()
            }
            panel.makeKeyAndOrderFront(nil)
            if let flight = menuFlight { alignMenuContent(to: flight.frame) }
            animateMenu(opening: true, fromIcon: fromIcon)
        }
        installOutsideClickMonitor()
    }

    private func dismissOneLevel() {
        guard panel.isVisible, !dismissing else { return }
        if transitioning {
            setExpanded(false)
            return
        }
        finishDragGlass()
        if viewModel.activeSafeguards != nil {
            withAnimation(.spring(duration: 0.28, bounce: 0.12)) { viewModel.activeSafeguards = nil }
            setWide(false)
            return
        }
        if expanded {
            setExpanded(false)
            return
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let (_, anchor, anchored) = panelAnchor(), anchored else {
            finishMenuMotion(opening: false)
            return
        }
        prepareMenuMotion(frame: panel.frame, anchor: anchor)
        animateMenu(opening: false)
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let loc = NSEvent.mouseLocation
                guard !self.panel.frame.contains(loc),
                      !NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(loc) }) else { return }
                self.dismissOneLevel()
            }
        }
    }

    private func prepareMenuMotion(frame: NSRect, anchor: NSRect) {
        guard menuFlight == nil else { return }
        let envelope = frame.insetBy(dx: -4, dy: -4).union(anchor.insetBy(dx: -8, dy: -2))
        menuFlight = (frame, NSPoint(x: anchor.midX, y: anchor.midY))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(envelope, display: false)
        alignMenuContent(to: frame)
        CATransaction.commit()
    }

    private func alignMenuContent(to frame: NSRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentPlacement?.top.constant = panel.frame.maxY - frame.maxY
        contentPlacement?.x.constant = frame.midX - panel.frame.midX
        contentStage.layoutSubtreeIfNeeded()
        CATransaction.commit()
    }

    private func animateMenu(opening: Bool, fromIcon: Bool = false) {
        guard let flight = menuFlight, let stack = currentContent else { return }
        dismissing = !opening
        menuAnimationID += 1
        let id = menuAnimationID
        let duration = opening ? menuOpenDuration : menuCloseDuration
        let capsules = stack.subviews.compactMap { $0 as? ElasticCapsuleView }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.menuAnimationID == id else { return }
                self.finishMenuMotion(opening: opening)
            }
        }
        for capsule in capsules {
            guard let layer = capsule.layer else { continue }
            capsule.clearHover(animated: false)
            let delay = 0.012
            let icon = menuTransform(for: capsule, anchor: flight.anchor, scaleX: 0.10, scaleY: opening ? 0.06 : 0.25, travel: 1)
            let current = layer.presentation() ?? layer
            let start = fromIcon ? icon : current.transform
            let startOpacity = fromIcon ? Float(0) : current.opacity
            let end = opening ? CATransform3DIdentity : icon
            let waypoint = opening
                ? menuTransform(for: capsule, anchor: flight.anchor, scaleX: 1.008, scaleY: 1.012, travel: -0.012)
                : menuTransform(for: capsule, anchor: flight.anchor, scaleX: 0.64, scaleY: 0.74, travel: 0.40)

            layer.removeAnimation(forKey: "menu-shape")
            layer.removeAnimation(forKey: "menu-opacity")
            layer.transform = end
            layer.opacity = opening ? 1 : 0

            let arrive = opening ? 0.75 : 0.52 + delay
            let curve = opening
                ? CAMediaTimingFunction(controlPoints: 0.24, 0.65, 0.33, 1)
                : CAMediaTimingFunction(controlPoints: 0.45, 0, 0.75, 0.43)
            addMenuKeyframes(to: layer, key: "menu-shape", property: "transform",
                             values: [start, start, waypoint, end].map { NSValue(caTransform3D: $0) },
                             times: [0, delay, arrive, 1], duration: duration, curve: curve)
            addMenuKeyframes(to: layer, key: "menu-opacity", property: "opacity",
                             values: [startOpacity, startOpacity, opening ? 1 : 0.88, opening ? 1 : 0],
                             times: [0, delay, (opening ? 0.45 : 0.70) + delay, 1],
                             duration: duration, curve: CAMediaTimingFunction(name: .easeInEaseOut))

            if let label = capsule.subviews.last?.layer {
                let opacity = fromIcon ? Float(0) : (label.presentation() ?? label).opacity
                label.removeAnimation(forKey: "menu-label")
                label.opacity = opening ? 1 : 0
                addMenuKeyframes(to: label, key: "menu-label", property: "opacity",
                                 values: [opacity, opacity, opening ? 1 : 0, opening ? 1 : 0],
                                 times: [0, (opening ? 0.24 : 0.03) + delay, (opening ? 0.61 : 0.44) + delay, 1],
                                 duration: duration, curve: CAMediaTimingFunction(name: .easeInEaseOut))
            }
        }
        CATransaction.commit()
    }

    private func menuTransform(for capsule: NSView, anchor: NSPoint, scaleX: CGFloat, scaleY: CGFloat, travel: CGFloat) -> CATransform3D {
        guard let parent = capsule.superview, let layer = capsule.layer else { return CATransform3DIdentity }
        let iconInWindow = glassClip.convert(panel.convertPoint(fromScreen: anchor), from: nil)
        let visibleIcon = NSPoint(x: min(max(iconInWindow.x, 17), glassClip.bounds.maxX - 17),
                                  y: min(iconInWindow.y, glassClip.bounds.maxY - 3))
        let target = parent.convertToLayer(parent.convert(visibleIcon, from: glassClip))
        let middle = NSPoint(x: capsule.bounds.midX, y: capsule.bounds.midY)
        let center = parent.convertToLayer(capsule.convert(middle, to: parent))
        var transform = CATransform3DMakeScale(scaleX, scaleY, 1)
        transform.m41 = (target.x - center.x) * travel + (1 - scaleX) * layer.bounds.width * (0.5 - layer.anchorPoint.x)
        transform.m42 = (target.y - center.y) * travel + (1 - scaleY) * layer.bounds.height * (0.5 - layer.anchorPoint.y)
        return transform
    }

    private func addMenuKeyframes(to layer: CALayer, key: String, property: String, values: [Any], times: [Double], duration: TimeInterval, curve: CAMediaTimingFunction) {
        let animation = CAKeyframeAnimation(keyPath: property)
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: $0) }
        animation.timingFunctions = [CAMediaTimingFunction(name: .linear), curve, CAMediaTimingFunction(name: .easeOut)]
        animation.duration = duration
        layer.add(animation, forKey: key)
    }

    private func finishMenuMotion(opening: Bool) {
        menuAnimationID += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !opening { menuGlass?.state.visible = false; panel.orderOut(nil) }
        if let flight = menuFlight {
            for capsule in currentContent?.subviews ?? [] {
                capsule.layer?.removeAnimation(forKey: "menu-shape")
                capsule.layer?.removeAnimation(forKey: "menu-opacity")
                capsule.layer?.transform = CATransform3DIdentity
                capsule.layer?.opacity = 1
                capsule.subviews.last?.layer?.removeAnimation(forKey: "menu-label")
                capsule.subviews.last?.layer?.opacity = 1
            }
            contentPlacement?.top.constant = 0
            contentPlacement?.x.constant = 0
            panel.setFrame(flight.frame, display: false)
            contentStage.layoutSubtreeIfNeeded()
            menuFlight = nil
        }
        dismissing = false
        CATransaction.commit()
    }

    private func panelAnchor() -> (NSScreen, NSRect, Bool)? {
        if let previous = dockScreen, let screen = NSScreen.screens.first(where: { $0 == previous }) ?? NSScreen.main {
            let anchor = DockAnchor(screen: screen.frame, visible: screen.visibleFrame, click: dockClick, preferred: PanelEdge.dockPreference)
            viewModel.panelEdge = anchor.edge
            return (screen, anchor.rect, true)
        }
        let button = statusItem.button
        guard let screen = button?.window?.screen ?? NSScreen.main else { return nil }
        if let button, let window = button.window {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            if anchor.width > 0, screen.frame.intersects(anchor), anchor.midY >= screen.visibleFrame.maxY - 8 {
                return (screen, anchor, true)
            }
        }
        let bounds = screen.visibleFrame
        return (screen, NSRect(x: bounds.midX, y: bounds.maxY, width: 0, height: 0), false)
    }

    private func position(_ size: NSSize, anchor: NSRect, bounds: NSRect) -> NSRect {
        viewModel.panelEdge.frame(size: size, anchor: anchor, bounds: bounds)
    }

    private func configureGlassEdge(_ view: NSView, radius: CGFloat) {
        view.wantsLayer = true
        view.layer?.cornerCurve = .circular
        view.layer?.cornerRadius = radius
        view.layer?.borderWidth = 0.5
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.50).cgColor
        view.layer?.masksToBounds = true
    }

    private func makeCapsuleView() -> NSView {
        let wrapper = NSView(frame: NSRect(origin: .zero, size: capsuleSize))
        wrapper.clipsToBounds = false
        let shell = ElasticCapsuleView(frame: NSRect(origin: .zero, size: capsuleSize))
        configureGlassEdge(shell, radius: capsuleSize.height / 2)
        shell.layer?.borderWidth = 0
        shell.mountGlass()
        shell.onOpen = { [weak self] in self?.setExpanded(true) }
        shell.onDrag = { [weak self] source, offset in self?.dragCapsule(source, offset: offset) }
        shell.onDragEnded = { [weak self, weak shell] in
            guard let self, let dragGlass = self.dragGlass, dragGlass.source === shell else { return }
            dragGlass.release { [weak self] in self?.finishDragGlass() }
        }
        let label = NSHostingView(rootView: SingleCapsuleLabel(viewModel: viewModel) { [weak shell] in shell?.onOpen?() }.frame(width: capsuleSize.width, height: capsuleSize.height))
        label.frame = shell.bounds
        shell.addSubview(label)
        shell.installRim()
        syncCapsuleStyle(shell)
        wrapper.addSubview(shell)
        return wrapper
    }

    private func makeDashboardView(size: NSSize) -> NSView {
        let hosting = NSHostingView(
            rootView: MainDashboardView(
                viewModel: viewModel,
                collapse: { [weak self] in self?.setExpanded(false) },
                onToggleWide: { [weak self] wide in self?.setWide(wide) },
                onAppearanceChange: { [weak self] in self?.updateGlassTransmission() },
                onDashboardHeight: { [weak self] height in
                    guard let self, self.expanded, !self.wideReport else { return }
                    if let height { self.measuredDashboardHeight = DashboardMetrics.height(for: height) }
                    self.setWide(false)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        )
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        return hosting
    }

    private func dragCapsule(_ source: ElasticCapsuleView, offset: CGVector) {
        guard !viewModel.preferences.panelAppearance.usesMacControls, !transitioning, !dismissing, menuFlight == nil, !expanded, let stack = currentContent else { return }
        if dragGlass?.source !== source {
            finishDragGlass()
            dragGlass = CapsuleDragGlass(in: contentStage, stack: stack, source: source, spacing: 6)
        }
        dragGlass?.pull(by: offset)
    }

    private func finishDragGlass() {
        dragGlass?.finish()
        dragGlass = nil
    }

    @discardableResult
    private func place(_ view: NSView, size: NSSize, top: CGFloat = 0, x: CGFloat = 0)
    -> (top: NSLayoutConstraint, x: NSLayoutConstraint, width: NSLayoutConstraint) {
        view.translatesAutoresizingMaskIntoConstraints = false
        contentStage.addSubview(view)
        let topConstraint = view.topAnchor.constraint(equalTo: contentStage.topAnchor, constant: top)
        let xConstraint = view.centerXAnchor.constraint(equalTo: contentStage.centerXAnchor, constant: x)
        let widthConstraint = view.widthAnchor.constraint(equalToConstant: size.width)
        // A floating dashboard must track the live panel bounds. Taking the
        // final height on the first animation frame clips the footer on open.
        let heightConstraint = expanded
            ? view.heightAnchor.constraint(equalTo: contentStage.heightAnchor)
            : view.heightAnchor.constraint(equalToConstant: size.height)
        NSLayoutConstraint.activate([topConstraint, xConstraint, widthConstraint, heightConstraint])
        contentStage.layoutSubtreeIfNeeded()
        return (topConstraint, xConstraint, widthConstraint)
    }

    private func setWide(_ wide: Bool) {
        guard expanded, !transitioning, !dismissing,
              let (screen, anchor, _) = panelAnchor(),
              let placement = contentPlacement else { return }
        wideReport = wide
        updateGlassTransmission()
        let targetWidth = wide ? min(840, screen.visibleFrame.width - 24) : min(dashboardSize.width, screen.visibleFrame.width - 16)
        let targetHeight = min(wide ? 620 : dashboardSize.height, max(240, screen.visibleFrame.height - 16))
        let size = NSSize(width: targetWidth, height: targetHeight)
        guard placement.width.constant != targetWidth || panel.frame.height != targetHeight else { return }
        let targetFrame = position(size, anchor: anchor, bounds: screen.visibleFrame)

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(targetFrame, display: true, animate: false)
            placement.width.constant = size.width
            contentStage.layoutSubtreeIfNeeded()
            restorePanelSurface(visible: true)
            return
        }

        // Resize the window frame and Auto Layout constraints together so SwiftUI expands cleanly edge-to-edge.
        placement.width.constant = size.width
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.24, 0.72, 0.26, 1)
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(targetFrame, display: true)
            contentStage.layoutSubtreeIfNeeded()
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                guard self.expanded, !self.transitioning else { return }
                self.restorePanelSurface(visible: true)
                self.contentStage.layoutSubtreeIfNeeded()
            }
        }
    }

    private func setExpanded(_ targetExpanded: Bool) {
        if transitioning {
            if !targetExpanded && expanded && panel.isVisible { pendingCollapse = true }
            return
        }
        guard targetExpanded != expanded, !dismissing,
              let (screen, anchor, _) = panelAnchor() else { return }
        finishDragGlass()
        if menuFlight != nil { finishMenuMotion(opening: true) }
        expanded = targetExpanded
        if !targetExpanded {
            wideReport = false
            viewModel.activeSafeguards = nil
        }

        let targetSize: NSSize
        if targetExpanded {
            let w = min(dashboardSize.width, screen.visibleFrame.width - 16)
            let h = min(dashboardSize.height, max(260, screen.visibleFrame.height - 16))
            targetSize = NSSize(width: w, height: h)
        } else {
            targetSize = capsuleSize
        }
        let targetFrame = position(targetSize, anchor: anchor, bounds: screen.visibleFrame)
        let next = targetExpanded ? makeDashboardView(size: targetSize) : makeCapsuleView()
        let previous = currentContent
        currentContent = next
        let takeoffCapsule = targetExpanded ? (previous?.subviews.first as? ElasticCapsuleView) : nil
        let landingCapsule = targetExpanded ? nil : (next.subviews.first as? ElasticCapsuleView)

        if targetExpanded {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }

        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(targetFrame, display: false)
            restorePanelSurface(visible: targetExpanded)
            if targetExpanded { showExpandedGlass(from: takeoffCapsule) }
            else { returnExpandedGlass(to: landingCapsule) }
            previous?.removeFromSuperview()
            contentPlacement = place(next, size: targetSize)
            viewModel.dashboardReady = targetExpanded
            return
        }

        transitioning = true
        viewModel.dashboardReady = false
        let startFrame = panel.frame
        let envelope = startFrame.union(targetFrame)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if panel.frame != envelope { panel.setFrame(envelope, display: false) }
        if targetExpanded {
            panelSurface.frame = glassClip.bounds
            showExpandedGlass(from: takeoffCapsule)
        } else {
            _ = landingCapsule?.transferGlass()
        }
        let surfaceFrame = panel.convertToScreen(panelSurface.convert(panelSurface.bounds, to: nil))
        let mask = CAShapeLayer()
        mask.frame = panelSurface.bounds
        mask.path = outline(targetFrame, in: surfaceFrame, radius: targetExpanded ? 30 : 24)
        panelSurface.layer?.mask = mask
        panelSurface.alphaValue = 1

        next.alphaValue = landingCapsule == nil ? 0 : 1
        landingCapsule?.alphaValue = 0
        let placement = place(next, size: targetSize, top: envelope.maxY - targetFrame.maxY, x: targetFrame.midX - envelope.midX)
        contentPlacement = placement

        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                next.alphaValue = 1
                landingCapsule?.alphaValue = 1
                previous?.removeFromSuperview()
                placement.top.constant = 0
                placement.x.constant = 0
                self.panel.setFrame(targetFrame, display: false)
                if !targetExpanded { self.returnExpandedGlass(to: landingCapsule) }
                self.restorePanelSurface(visible: targetExpanded)
                self.contentStage.layoutSubtreeIfNeeded()
                CATransaction.commit()
                self.transitioning = false
                if self.pendingCollapse {
                    self.pendingCollapse = false
                    if targetExpanded && self.panel.isVisible {
                        self.setExpanded(false)
                        return
                    }
                }
                self.viewModel.dashboardReady = targetExpanded && self.panel.isVisible
                if targetExpanded { self.setWide(false) }
            }
        }

        let morph = CABasicAnimation(keyPath: "path")
        morph.fromValue = outline(startFrame, in: surfaceFrame, radius: targetExpanded ? 24 : 30)
        morph.duration = panelMotionDuration
        morph.timingFunction = panelMotionCurve
        mask.add(morph, forKey: "panel-outline")
        animateFrostedHeader(expanding: targetExpanded)
        CATransaction.commit()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            previous?.animator().alphaValue = 0
        }
        let revealStart = targetExpanded ? panelMotionDuration * 0.58 : panelMotionDuration * 0.76
        DispatchQueue.main.asyncAfter(deadline: .now() + revealStart) { [weak self, weak next, weak landingCapsule] in
            guard let self, self.transitioning, self.currentContent === next else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = self.panelMotionDuration - revealStart
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                if let landingCapsule { landingCapsule.animator().alphaValue = 1 }
                else { next?.animator().alphaValue = 1 }
            }
        }
    }

    private func outline(_ rect: NSRect, in frame: NSRect, radius: CGFloat) -> CGPath {
        CGPath(roundedRect: rect.offsetBy(dx: -frame.minX, dy: -frame.minY), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func showExpandedGlass(from capsule: ElasticCapsuleView?) {
        guard expandedGlass == nil else { return }
        capsule?.setRimVisible(false)
        let surface = capsule?.transferGlass() ?? CapsuleGlassSurface()
        surface.mount(in: panelSurface, radius: 30, includesHeader: true)
        expandedGlass = surface
        updateGlassTransmission()
    }

    private func updateGlassTransmission() {
        expandedGlass?.highlight.isHidden = viewModel.preferences.panelAppearance.usesMacControls
        let style = viewModel.preferences.panelAppearance
        expandedGlass?.material.alphaValue = wideReport && !style.usesMacControls ? 1 : style.materialOpacity
    }

    private func animateFrostedHeader(expanding: Bool) {
        guard let layer = expandedGlass?.highlight.layer else { return }
        layer.opacity = expanding ? 1 : 0
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = expanding ? [0, 0, 1] : [1, 0, 0]
        fade.keyTimes = expanding ? [0, 0.22, 1] : [0, 0.76, 1]
        let linear = CAMediaTimingFunction(name: .linear)
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.timingFunctions = expanding ? [linear, ease] : [ease, linear]
        fade.duration = panelMotionDuration
        layer.add(fade, forKey: "panel-header-frost")
    }

    private func returnExpandedGlass(to capsule: ElasticCapsuleView?) {
        guard let expandedGlass else { return }
        expandedGlass.highlight.isHidden = false
        expandedGlass.material.alphaValue = 1
        expandedGlass.detach()
        capsule?.receiveGlass(expandedGlass)
        if let capsule { syncCapsuleStyle(capsule) }
        self.expandedGlass = nil
    }

    private func restorePanelSurface(visible: Bool) {
        panelSurface.layer?.mask = nil
        panelSurface.frame = glassClip.bounds
        panelSurface.alphaValue = visible ? 1 : 0
    }
}
