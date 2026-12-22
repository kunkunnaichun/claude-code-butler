import AppKit
import QuartzCore

/// Keyable floating panel that dismisses on Escape.
public final class DismissiblePanel: NSPanel {
    public var onEscape: (() -> Void)?

    public override var canBecomeKey: Bool { true }

    public override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// Faded top glass highlight used behind the expanded panel header.
public final class HeaderGlassView: NSGlassEffectView {
    private let fadeMask = CAGradientLayer()

    public override init(frame: NSRect) {
        super.init(frame: frame)
        style = .regular
        tintColor = NSColor(white: 0.5, alpha: 0.08)
        wantsLayer = true
        fadeMask.startPoint = CGPoint(x: 0.5, y: 1)
        fadeMask.endPoint = CGPoint(x: 0.5, y: 0)
        let stops: [(NSNumber, CGFloat)] = [
            (0.00, 1.00), (0.16, 0.90), (0.32, 0.68), (0.48, 0.42),
            (0.64, 0.20), (0.78, 0.07), (0.90, 0.01), (1.00, 0.00)
        ]
        fadeMask.locations = stops.map(\.0)
        fadeMask.colors = stops.map { NSColor.black.withAlphaComponent($0.1).cgColor }
        layer?.mask = fadeMask
    }

    public required init?(coder: NSCoder) { nil }

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = bounds
        CATransaction.commit()
    }
}

/// Shared native Liquid Glass backing transferred smoothly between capsule and expanded panel.
@MainActor
public struct CapsuleGlassSurface {
    public static let backing = NSColor.black.withAlphaComponent(0.04).cgColor
    public static let highlightHeight: CGFloat = 96

    public let material = NSGlassEffectView()
    public let highlight = HeaderGlassView(frame: .zero)

    public init() {
        material.style = .clear
    }

    public func mount(in host: NSView, radius: CGFloat, includesHeader: Bool) {
        material.tintColor = includesHeader ? NSColor(white: 0.33, alpha: 0.22) : nil
        material.frame = host.bounds
        material.cornerRadius = radius
        material.autoresizingMask = [.width, .height]
        host.addSubview(material, positioned: .below, relativeTo: nil)
        guard includesHeader else { return }
        highlight.frame = NSRect(
            x: 0,
            y: host.bounds.height - Self.highlightHeight,
            width: host.bounds.width,
            height: Self.highlightHeight
        )
        highlight.cornerRadius = 0
        highlight.autoresizingMask = [.width, .minYMargin]
        highlight.layer?.opacity = 1
        host.addSubview(highlight, positioned: .above, relativeTo: material)
    }

    public func detach() {
        material.removeFromSuperview()
        highlight.removeFromSuperview()
    }
}

/// Interactive floating capsule inheriting the original directional hover rim glows, click, and elastic drag.
public final class ElasticCapsuleView: NSView {
    public private(set) var glass = CapsuleGlassSurface()
    public var material: NSGlassEffectView { glass.material }
    public var onOpen: (() -> Void)?
    public var onDrag: ((ElasticCapsuleView, CGVector) -> Void)?
    public var onDragEnded: (() -> Void)?

    private let rim = CAGradientLayer()
    private let hoverGlows = [CAGradientLayer(), CAGradientLayer()]
    private let hoverLights = [CAGradientLayer(), CAGradientLayer()]
    private let rimMask = CAShapeLayer()
    private let hoverMasks = [CAShapeLayer(), CAShapeLayer()]
    private var tracking: NSTrackingArea?
    private var mouseDownLocation: NSPoint?
    private var didDrag = false

    public func mountGlass() {
        layer?.backgroundColor = nil
        glass.mount(in: self, radius: bounds.height / 2, includesHeader: false)
    }

    public func transferGlass() -> CapsuleGlassSurface {
        glass.detach()
        layer?.backgroundColor = nil
        return glass
    }

    public func receiveGlass(_ incoming: CapsuleGlassSurface) {
        glass.detach()
        glass = incoming
        mountGlass()
    }

    public func installRim() {
        rim.startPoint = CGPoint(x: 0, y: 1)
        rim.endPoint = CGPoint(x: 1, y: 0)
        rim.colors = GlassControlRim.stops.map { NSColor.white.withAlphaComponent($0.opacity).cgColor }
        rim.locations = GlassControlRim.stops.map { NSNumber(value: $0.location) }
        rim.mask = rimMask
        for glow in hoverGlows {
            glow.type = .radial
            glow.colors = [
                NSColor(white: 1, alpha: 0.38).cgColor,
                NSColor(white: 0.86, alpha: 0.16).cgColor,
                NSColor.clear.cgColor
            ]
            glow.locations = [0, 0.38, 1]
            glow.opacity = 0
        }
        for (light, mask) in zip(hoverLights, hoverMasks) {
            light.type = .radial
            light.colors = [
                NSColor.white.cgColor,
                NSColor(white: 0.96, alpha: 0.94).cgColor,
                NSColor(white: 0.43, alpha: 0.48).cgColor,
                NSColor.clear.cgColor
            ]
            light.locations = [0, 0.28, 0.68, 1]
            light.mask = mask
            light.opacity = 0
        }
        for mask in [rimMask] + hoverMasks {
            mask.fillColor = nil
            mask.strokeColor = NSColor.black.cgColor
        }
        layer?.addSublayer(rim)
        for light in hoverGlows + hoverLights { layer?.addSublayer(light) }
        layoutRim()
    }

    public override func layout() {
        super.layout()
        layoutRim()
    }

    private func layoutRim() {
        guard bounds.width > 2, bounds.height > 2 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rim.frame = bounds
        for light in hoverGlows + hoverLights { light.frame = bounds }
        rimMask.frame = rim.bounds
        rimMask.lineWidth = GlassControlRim.lineWidth
        for (light, mask) in zip(hoverLights, hoverMasks) {
            mask.frame = light.bounds
            mask.lineWidth = 2
        }
        for mask in [rimMask] + hoverMasks {
            let outline = mask.bounds.insetBy(dx: mask.lineWidth / 2, dy: mask.lineWidth / 2)
            let radius = outline.height / 2
            mask.path = CGPath(roundedRect: outline, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        CATransaction.commit()
    }

    public func setRimVisible(_ visible: Bool) {
        clearHover(animated: false)
        rim.isHidden = !visible
        for light in hoverGlows + hoverLights { light.isHidden = !visible }
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let updated = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(updated)
        tracking = updated
    }

    public override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    public override func mouseMoved(with event: NSEvent) {
        guard window?.isVisible == true, !rim.isHidden, mouseDownLocation == nil,
              bounds.width > 0, bounds.height > 0,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let point = convert(event.locationInWindow, from: nil)
        let radius = bounds.height / 2
        let outline = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        guard outline.contains(point) else {
            if hoverLights.contains(where: { $0.opacity > 0 }) { clearHover(animated: true) }
            return
        }
        let x = (point.x - bounds.minX) / bounds.width
        let y = (point.y - bounds.minY) / bounds.height
        let progress = min(max((y - 0.26) / 0.48, 0), 1)
        let topShare = progress * progress * (3 - 2 * progress)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, edge) in [(y: CGFloat(0.06), opacity: 1 - topShare), (y: 0.94, opacity: topShare)].enumerated() {
            let center = CGPoint(x: x, y: edge.y)
            let glow = hoverGlows[index]
            let light = hoverLights[index]
            glow.removeAnimation(forKey: "capsule-hover-fade")
            light.removeAnimation(forKey: "capsule-hover-fade")
            glow.startPoint = center
            glow.endPoint = CGPoint(x: x + 100 / bounds.width, y: edge.y + 21 / bounds.height)
            glow.opacity = Float(edge.opacity)
            light.startPoint = center
            light.endPoint = CGPoint(x: x + 88 / bounds.width, y: edge.y + 23 / bounds.height)
            light.opacity = Float(edge.opacity)
        }
        CATransaction.commit()
    }

    public override func mouseExited(with event: NSEvent) { clearHover(animated: true) }

    public func clearHover(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for light in hoverGlows + hoverLights {
            let start = light.presentation()?.opacity ?? light.opacity
            light.removeAnimation(forKey: "capsule-hover-fade")
            light.opacity = 0
            if animated, start > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = start
                fade.toValue = 0
                fade.duration = 0.22
                light.add(fade, forKey: "capsule-hover-fade")
            }
        }
        CATransaction.commit()
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override func mouseDown(with event: NSEvent) {
        clearHover(animated: false)
        mouseDownLocation = event.locationInWindow
        didDrag = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation else { return }
        let offset = CGVector(dx: event.locationInWindow.x - start.x, dy: event.locationInWindow.y - start.y)
        guard didDrag || hypot(offset.dx, offset.dy) >= 4 else { return }
        didDrag = true
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        onDrag?(self, offset)
    }

    public override func mouseUp(with event: NSEvent) {
        guard mouseDownLocation != nil else { return }
        mouseDownLocation = nil
        if didDrag {
            didDrag = false
            onDragEnded?()
        } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onOpen?()
        }
    }
}

/// Elastic drag container that squashes and stretches the capsule's live Liquid Glass material.
public final class CapsuleDragGlass: NSGlassEffectContainerView {
    public let source: ElasticCapsuleView
    private let glassStage = NSView()
    private let capsules: [ElasticCapsuleView]
    private lazy var returnSpring: SpringRect = {
        let spring = SpringRect(host: self)
        spring.response = 0.36
        spring.damping = 0.65
        spring.onUpdate = { [weak self] frame in self?.showGlass(at: frame) }
        return spring
    }()

    public init(in stage: NSView, stack: NSView, source: ElasticCapsuleView, spacing: CGFloat) {
        self.source = source
        capsules = stack.subviews.compactMap { $0 as? ElasticCapsuleView }
        super.init(frame: stage.bounds)
        self.spacing = spacing
        glassStage.frame = bounds
        contentView = glassStage
        stage.addSubview(self, positioned: .below, relativeTo: stack)

        for capsule in capsules {
            capsule.setRimVisible(false)
            let rest = restingFrame(for: capsule)
            capsule.material.removeFromSuperview()
            capsule.material.frame = rest
            glassStage.addSubview(capsule.material)
        }
    }

    public required init?(coder: NSCoder) { nil }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public func pull(by offset: CGVector) {
        returnSpring.stop()
        let rest = restingFrame(for: source)
        let pullX = offset.dx / (abs(offset.dx) + 35)
        let pullY = offset.dy / (abs(offset.dy) + 24)
        let width = min(rest.width * (1 + 0.10 * abs(pullX) - 0.09 * abs(pullY)), bounds.width - 12 * abs(pullX))
        let height = rest.height * (1 + 0.18 * abs(pullY) - 0.16 * abs(pullX))
        let x = min(max(rest.midX + 13 * pullX - width / 2, bounds.minX), bounds.maxX - width)
        let y = min(max(rest.midY + 4 * pullY - height / 2, bounds.minY), bounds.maxY - height)
        showGlass(at: CGRect(x: x, y: y, width: width, height: height))
    }

    public func release(onRest: @escaping () -> Void) {
        returnSpring.onRest = onRest
        returnSpring.animate(to: restingFrame(for: source), from: source.material.frame)
    }

    public func finish() {
        returnSpring.stop()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for capsule in capsules {
            capsule.material.removeFromSuperview()
            capsule.material.frame = capsule.bounds
            capsule.material.cornerRadius = capsule.bounds.height / 2
            capsule.addSubview(capsule.material, positioned: .below, relativeTo: nil)
            capsule.setRimVisible(true)
        }
        removeFromSuperview()
        CATransaction.commit()
    }

    private func restingFrame(for capsule: ElasticCapsuleView) -> CGRect {
        capsule.convert(capsule.bounds, to: glassStage)
    }

    private func showGlass(at frame: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        source.material.frame = frame
        source.material.cornerRadius = frame.height / 2
        CATransaction.commit()
    }
}
