import AppKit
import QuartzCore

/// Drives a rect with a damped spring on every display refresh.
/// The top edge is spring-driven so windows anchored near the menu bar keep their top edge stable.
@MainActor
public final class SpringRect: NSObject {
    private var value = [CGFloat](repeating: 0, count: 4)
    private var velocity = [CGFloat](repeating: 0, count: 4)
    private var target = [CGFloat](repeating: 0, count: 4)
    private var link: CADisplayLink?
    private weak var host: NSView?
    /// Seconds for one natural oscillation; smaller is snappier.
    public var response: CGFloat = 0.36
    /// 1 = no overshoot; below 1 overshoots slightly.
    public var damping: CGFloat = 0.72
    public var timeScale: TimeInterval = 1
    public var onUpdate: ((CGRect) -> Void)?
    public var onRest: (() -> Void)?

    public var isRunning: Bool { link != nil }
    public var current: CGRect { rect(value) }

    public init(host: NSView) {
        self.host = host
    }

    private func pack(_ r: CGRect) -> [CGFloat] { [r.minX, r.maxY, r.width, r.height] }

    private func rect(_ v: [CGFloat]) -> CGRect {
        CGRect(x: v[0], y: v[1] - v[3], width: max(v[2], 1), height: max(v[3], 1))
    }

    public func jump(to r: CGRect) {
        stop()
        value = pack(r)
        target = value
        velocity = [0, 0, 0, 0]
        onUpdate?(r)
    }

    /// `kick` is an initial velocity in points per second for `[x, top, width, height]`.
    public func animate(to r: CGRect, from start: CGRect? = nil, kick: [CGFloat] = [0, 0, 0, 0]) {
        if let start {
            value = pack(start)
            velocity = kick
            onUpdate?(rect(value))
        }
        target = pack(r)
        guard link == nil, let host else { return }
        let newLink = host.displayLink(target: self, selector: #selector(tick(_:)))
        newLink.add(to: .main, forMode: .common)
        link = newLink
    }

    public func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ displayLink: CADisplayLink) {
        let frame = min(max(displayLink.targetTimestamp - displayLink.timestamp, 1.0 / 240), 1.0 / 30) / timeScale
        let steps = max(1, Int((frame / (1.0 / 240)).rounded(.up)))
        let h = CGFloat(frame) / CGFloat(steps)
        let omega = 2 * CGFloat.pi / response
        let k = omega * omega
        let c = 2 * damping * omega
        for _ in 0..<steps {
            for i in 0..<4 {
                let a = -k * (value[i] - target[i]) - c * velocity[i]
                velocity[i] += a * h
                value[i] += velocity[i] * h
            }
        }
        let settled = (0..<4).allSatisfy { abs(value[$0] - target[$0]) < 0.25 && abs(velocity[$0]) < 2 }
        if settled {
            value = target
            velocity = [0, 0, 0, 0]
            stop()
            onUpdate?(rect(value))
            onRest?()
        } else {
            onUpdate?(rect(value))
        }
    }
}
