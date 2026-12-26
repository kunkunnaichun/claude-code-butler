import AquaForge
import AppKit
import Metal
import Observation
import QuartzCore
import SwiftUI

private final class SlidingGlassBridgeView: NSView {
    weak var engine: SlidingGlassEngine?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        engine?.hostWindowChanged(window)
    }
}

private struct SlidingGlassBridge: NSViewRepresentable {
    let engine: SlidingGlassEngine

    func makeNSView(context: Context) -> SlidingGlassBridgeView {
        let view = SlidingGlassBridgeView(frame: .zero)
        view.engine = engine
        engine.attachHost(view)
        return view
    }

    func updateNSView(_ nsView: SlidingGlassBridgeView, context: Context) {
        nsView.engine = engine
        engine.attachHost(nsView)
    }

    static func dismantleNSView(_ nsView: SlidingGlassBridgeView, coordinator: ()) {
        nsView.engine?.detachHost(nsView)
    }
}

/// Drives segmented capsule position, width, lift, and rubber-band over-pull on display sync.
@MainActor
@Observable
public final class SlidingGlassEngine: NSObject {
    @ObservationIgnored private(set) var midX: CGFloat = 0
    @ObservationIgnored private(set) var width: CGFloat = 0
    @ObservationIgnored private(set) var height: CGFloat = 0
    @ObservationIgnored private(set) var velocityX: CGFloat = 0
    @ObservationIgnored private(set) var visualVelocityX: CGFloat = 0
    @ObservationIgnored private(set) var lift: CGFloat = 0
    @ObservationIgnored private(set) var overPull: CGFloat = 0
    private(set) var highlightedIndex: Int = 0
    private(set) var hasInitialized = false
    @ObservationIgnored var fallbackObservationActive = (SlidingGlassLensPipeline.shared == nil)

    @ObservationIgnored private var velocityWidth: CGFloat = 0
    @ObservationIgnored private var velocityLift: CGFloat = 0
    @ObservationIgnored private var velocityOverPull: CGFloat = 0
    @ObservationIgnored private var rawDragVelocityX: CGFloat = 0
    @ObservationIgnored private var lastDragTargetX: CGFloat = 0
    @ObservationIgnored private var lastDragTime: CFTimeInterval = 0

    @ObservationIgnored private var targetMidX: CGFloat = 0
    @ObservationIgnored private var targetWidth: CGFloat = 0
    @ObservationIgnored private var targetLift: CGFloat = 0
    @ObservationIgnored private var targetOverPull: CGFloat = 0

    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var positionResponse: CGFloat = 0.28
    @ObservationIgnored private var positionDamping: CGFloat = 0.68
    @ObservationIgnored private var widthResponse: CGFloat = 0.22
    @ObservationIgnored private var widthDamping: CGFloat = 0.80

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private weak var hostView: NSView?
    @ObservationIgnored weak var lensView: SlidingGlassLensNSView?

    var dropletScale: (x: CGFloat, y: CGFloat) {
        let l = min(1.3, max(0, lift))
        let vel = visualVelocityX
        let speedNorm = abs(vel) / (abs(vel) + 380)
        let wallPress = min(1, abs(overPull))
        let sx = max(0.84, 1.0 + 0.105 * l + 0.18 * speedNorm - 0.08 * wallPress)
        let sy = max(0.84, 1.0 + 0.26 * l - 0.11 * speedNorm + 0.06 * wallPress)
        return (sx, sy)
    }

    func attachHost(_ view: NSView) { hostView = view }

    func detachHost(_ view: NSView) {
        if hostView === view {
            stopLink()
            hostView = nil
        }
    }

    func hostWindowChanged(_ window: NSWindow?) {
        if window == nil {
            snapToTargets()
            stopLink()
            lensView?.drawFrame()
        } else {
            lensView?.drawFrame()
            if needsTick() { ensureLink() }
        }
    }

    func resetGesture() {
        isDragging = false
        targetLift = 0
        targetOverPull = 0
        lastDragTime = 0
        snapToTargets()
        stopLink()
        lensView?.drawFrame()
    }

    func snap(to frame: CGRect, index: Int) {
        stopLink()
        hasInitialized = true
        highlightedIndex = index
        targetMidX = frame.midX
        targetWidth = frame.width
        targetLift = 0
        targetOverPull = 0
        midX = frame.midX
        width = frame.width
        height = frame.height
        lift = 0
        overPull = 0
        lastDragTime = 0
        zeroVelocities()
        lensView?.drawFrame()
    }

    var isAnimating: Bool { link != nil }

    func beginPress(over frame: CGRect? = nil) {
        if let frame {
            targetMidX = frame.midX
            targetWidth = frame.width
            height = frame.height
            positionResponse = 0.18
            positionDamping = 0.83
        }
        targetLift = 1
        ensureLink()
        lensView?.drawFrame()
    }

    func trackDrag(midX targetX: CGFloat, width targetW: CGFloat, overPull pull: CGFloat, index: Int) {
        let now = CACurrentMediaTime()
        if isDragging, lastDragTime > 0 {
            let eventDT = now - lastDragTime
            if eventDT >= 0.002 && eventDT <= 0.15 {
                let sample = (targetX - lastDragTargetX) / CGFloat(eventDT)
                rawDragVelocityX = min(1400, max(-1400, sample))
            } else if eventDT > 0.15 {
                rawDragVelocityX = 0
            }
        } else {
            rawDragVelocityX = 0
        }
        lastDragTargetX = targetX
        lastDragTime = now
        isDragging = true
        if fallbackObservationActive { highlightedIndex = index }
        targetMidX = targetX
        targetWidth = targetW
        targetLift = 1
        targetOverPull = pull
        positionResponse = 0.045
        positionDamping = 0.94
        widthResponse = 0.12
        widthDamping = 0.86
        ensureLink()
    }

    func release(to index: Int, frame: CGRect, tapImpulse: Bool) {
        let releaseVel = abs(visualVelocityX) > abs(velocityX) ? visualVelocityX : velocityX
        isDragging = false
        lastDragTime = 0
        rawDragVelocityX = 0
        highlightedIndex = index
        height = frame.height
        targetMidX = frame.midX
        targetWidth = frame.width
        targetLift = 0
        targetOverPull = 0
        positionResponse = 0.28
        positionDamping = 0.58
        widthResponse = 0.22
        widthDamping = 0.68
        velocityX = min(1150, max(-1150, releaseVel))
        visualVelocityX = velocityX
        if tapImpulse { velocityLift += 4.5 }
        ensureLink()
    }

    func retarget(to frame: CGRect, index: Int) {
        guard hasInitialized else {
            snap(to: frame, index: index)
            return
        }
        height = frame.height
        let unchanged = highlightedIndex == index
            && abs(targetMidX - frame.midX) < 0.25
            && abs(targetWidth - frame.width) < 0.25
        guard !unchanged else { return }

        isDragging = false
        lastDragTime = 0
        rawDragVelocityX = 0
        highlightedIndex = index
        targetMidX = frame.midX
        targetWidth = frame.width
        targetLift = 0
        targetOverPull = 0
        positionResponse = 0.28
        positionDamping = 0.68
        widthResponse = 0.22
        widthDamping = 0.76
        ensureLink()
    }

    private func needsTick() -> Bool {
        isDragging
            || abs(midX - targetMidX) >= 0.15
            || abs(velocityX) >= 1.5
            || abs(width - targetWidth) >= 0.15
            || abs(velocityWidth) >= 1.5
            || abs(lift - targetLift) >= 0.005
            || abs(velocityLift) >= 0.05
            || abs(overPull - targetOverPull) >= 0.005
            || abs(velocityOverPull) >= 0.05
    }

    private func snapToTargets() {
        midX = targetMidX
        width = targetWidth
        lift = targetLift
        overPull = targetOverPull
        zeroVelocities()
    }

    private func zeroVelocities() {
        velocityX = 0
        visualVelocityX = 0
        rawDragVelocityX = 0
        velocityWidth = 0
        velocityLift = 0
        velocityOverPull = 0
    }

    private func ensureLink() {
        guard link == nil else { return }
        guard let host = hostView, host.window != nil else {
            snapToTargets()
            return
        }
        let newLink = host.displayLink(target: self, selector: #selector(tick(_:)))
        newLink.add(to: .main, forMode: .common)
        link = newLink
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    private func stepSpring(
        value: inout CGFloat,
        velocity: inout CGFloat,
        target: CGFloat,
        response: CGFloat,
        damping: CGFloat,
        h: CGFloat
    ) {
        let omega = 2 * CGFloat.pi / max(0.01, response)
        let k = omega * omega
        let c = 2 * damping * omega
        let a = -k * (value - target) - c * velocity
        velocity += a * h
        value += velocity * h
    }

    @objc private func tick(_ displayLink: CADisplayLink) {
        guard hostView?.window != nil else {
            snapToTargets()
            stopLink()
            return
        }

        let dt = min(max(displayLink.targetTimestamp - displayLink.timestamp, 1.0 / 240.0), 1.0 / 30.0)
        let steps = max(4, Int((dt * 600).rounded(.up)))
        let h = CGFloat(dt) / CGFloat(steps)

        var x = midX, vx = velocityX
        var w = width, vw = velocityWidth
        var l = lift, vl = velocityLift
        var p = overPull, vp = velocityOverPull
        let pullResp: CGFloat = isDragging ? 0.05 : 0.24
        let pullDamp: CGFloat = isDragging ? 0.92 : 0.68

        for _ in 0..<steps {
            stepSpring(value: &x, velocity: &vx, target: targetMidX, response: positionResponse, damping: positionDamping, h: h)
            stepSpring(value: &w, velocity: &vw, target: targetWidth, response: widthResponse, damping: widthDamping, h: h)
            stepSpring(value: &l, velocity: &vl, target: targetLift, response: 0.16, damping: 0.74, h: h)
            stepSpring(value: &p, velocity: &vp, target: targetOverPull, response: pullResp, damping: pullDamp, h: h)
        }

        if isDragging {
            if lastDragTime > 0, (CACurrentMediaTime() - lastDragTime) > 0.032 {
                rawDragVelocityX = 0
            }
            let alpha = 1 - exp(-CGFloat(dt) / 0.030)
            visualVelocityX += (rawDragVelocityX - visualVelocityX) * alpha
        } else {
            visualVelocityX = vx
        }

        midX = x; velocityX = vx
        width = w; velocityWidth = vw
        lift = l; velocityLift = vl
        overPull = p; velocityOverPull = vp

        if !isDragging && !needsTick() {
            snapToTargets()
            stopLink()
        }
        lensView?.drawFrame()
    }
}

private let slidingGlassLensMSL = """
#include <metal_stdlib>
using namespace metal;

struct LensVertexOut {
    float4 position [[position]];
    float2 uv;
};

struct SlidingGlassLensUniforms {
    float2 viewSize;
    float2 texOrigin;
    float2 texSize;
    float2 pillCenter;
    float2 pillHalfSize;
    float2 squashScale;
    float  lift;
    float  velX;
    float  optical;
};

vertex LensVertexOut slidingGlassVertex(uint vid [[vertex_id]]) {
    float2 pos[4] = { {-1, -1}, {1, -1}, {-1, 1}, {1, 1} };
    float2 uv[4]  = { {0, 1}, {1, 1}, {0, 0}, {1, 0} };
    LensVertexOut out;
    out.position = float4(pos[vid], 0, 1);
    out.uv = uv[vid];
    return out;
}

float sdLensCapsule(float2 p, float2 halfSize) {
    float r = halfSize.y;
    float2 q = abs(p) - float2(max(0.0, halfSize.x - r), 0.0);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float2 lensCapsuleNormal(float2 p, float2 halfSize) {
    float eps = 0.75;
    float dx = sdLensCapsule(p + float2(eps, 0), halfSize) - sdLensCapsule(p - float2(eps, 0), halfSize);
    float dy = sdLensCapsule(p + float2(0, eps), halfSize) - sdLensCapsule(p - float2(0, eps), halfSize);
    float2 g = float2(dx, dy);
    float len = length(g);
    return len > 1e-4 ? g / len : float2(0, -1);
}

float4 sampleLensText(texture2d<float> tex, sampler s, float2 pt, float2 origin, float2 size) {
    float2 local = pt - origin;
    if (local.x < 0.0 || local.x > size.x || local.y < 0.0 || local.y > size.y) {
        return float4(0.0);
    }
    return tex.sample(s, local / size);
}

fragment float4 slidingGlassFragment(
    LensVertexOut in [[stage_in]],
    texture2d<float> calmTex [[texture(0)]],
    texture2d<float> brightTex [[texture(1)]],
    constant SlidingGlassLensUniforms& u [[buffer(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 pt = in.uv * u.viewSize;
    float2 rel = (pt - u.pillCenter) / u.squashScale;
    float sd = sdLensCapsule(rel, u.pillHalfSize);

    float4 baseCol = sampleLensText(calmTex, s, pt, u.texOrigin, u.texSize);

    if (sd > 0.5) {
        float2 shadowRel = (pt - (u.pillCenter + float2(0.0, 2.0 + 1.5 * u.lift))) / u.squashScale;
        float ssd = sdLensCapsule(shadowRel, u.pillHalfSize);
        float shadowStrength = 0.065 + 0.11 * u.lift;
        float shadowAlpha = ssd > 0.0 ? exp(-ssd * 0.28) * shadowStrength : 0.0;
        float4 sh = float4(0.0, 0.0, 0.0, shadowAlpha);
        return sh * (1.0 - baseCol.a) + baseCol;
    }

    float inward = max(0.0, -sd);
    float r = max(1.0, u.pillHalfSize.y);
    float rimWidth = min(r * 0.96, 11.0);
    float edgeT = clamp(inward / rimWidth, 0.0, 1.0);
    float bezelSlope = pow(1.0 - edgeT, 1.75);
    float2 nrm = lensCapsuleNormal(rel, u.pillHalfSize);

    float motion = clamp(u.lift + min(1.0, abs(u.velX) / 360.0) * 0.75, 0.0, 1.45);
    float mag = 0.003 + 0.028 * motion;
    float2 radialOffset = -rel * mag * (1.0 - 0.24 * bezelSlope);
    float refractionProfile = mix(bezelSlope * bezelSlope, bezelSlope, 0.46 * clamp(u.lift, 0.0, 1.0));
    float refractStrength = (0.8 + 4.8 * motion) * refractionProfile;
    float liftMix = u.optical * smoothstep(0.0, 1.0, motion);
    float edgeDepth = saturate(1.0 - inward / (r * 0.82));
    float bend = edgeDepth * edgeDepth;
    refractStrength = mix(refractStrength, (3.0 + 3.6 * motion) * bend, liftMix);
    radialOffset -= rel * (0.064 * liftMix * (1.0 - bend));
    float2 sampleBase = pt + radialOffset - nrm * refractStrength;

    float disp = (0.03 + 0.20 * motion) * refractionProfile;
    float4 sampleR = sampleLensText(brightTex, s, sampleBase + nrm * disp, u.texOrigin, u.texSize);
    float4 sampleG = sampleLensText(brightTex, s, sampleBase, u.texOrigin, u.texSize);
    float4 sampleB = sampleLensText(brightTex, s, sampleBase - nrm * disp, u.texOrigin, u.texSize);
    float3 dispRGB = mix(sampleG.rgb, float3(sampleR.r, sampleG.g, sampleB.b), clamp(0.10 + 0.42 * motion, 0.0, 0.65));
    float dispA = max(sampleG.a, max(sampleR.a, sampleB.a) * (0.18 + 0.35 * min(1.0, motion)));
    float4 refractedText = float4(min(dispRGB, float3(dispA)), dispA);

    float dirBias = clamp(u.velX / 480.0, -0.50, 0.50);
    float topLight = clamp(0.5 - (rel.y / r) * 0.62 - (rel.x / max(1.0, u.pillHalfSize.x)) * (0.14 + dirBias * 0.40), 0.0, 1.0);
    float fresnel = pow(1.0 - edgeT, 2.5);
    float softLight = pow(topLight, 1.6);
    float glassAlpha = (0.17 + 0.09 * softLight + 0.035 * motion) * fresnel;
    float3 glassRGB = mix(float3(0.92, 0.94, 0.96), float3(1.0, 0.99, 0.98), topLight);

    float2 lightDir = normalize(float2(0.50 + liftMix * dirBias, 0.86));
    float topArc = pow(clamp(dot(-nrm, lightDir), 0.0, 1.0), 1.35) * (1.0 - smoothstep(0.0, 1.3, inward));
    float bottomCaustic = pow(clamp(dot(nrm, lightDir), 0.0, 1.0), 1.6) * (1.0 - smoothstep(0.15, 2.6, inward));
    float3 edgeLight = float3(1.0, 0.99, 0.98) * (topArc * (0.28 + 0.22 * motion))
                     + float3(0.98, 0.90, 0.82) * (bottomCaustic * (0.14 + 0.14 * motion));
    float bodyAlpha = clamp(glassAlpha + topArc * (0.16 + 0.10 * motion) + bottomCaustic * 0.10, 0.0, 0.46);
    float3 bodyColor = min(glassRGB * glassAlpha + edgeLight * 0.50, float3(bodyAlpha));
    float4 surface = float4(bodyColor, bodyAlpha);

    float aa = 1.0 - smoothstep(-0.7, 0.5, sd);
    float4 lensOut = refractedText + surface * (1.0 - refractedText.a);
    return mix(baseCol, lensOut, aa);
}
"""

private struct SlidingGlassLensUniforms {
    var viewSize: SIMD2<Float>
    var texOrigin: SIMD2<Float>
    var texSize: SIMD2<Float>
    var pillCenter: SIMD2<Float>
    var pillHalfSize: SIMD2<Float>
    var squashScale: SIMD2<Float>
    var lift: Float
    var velX: Float
    var optical: Float
}

@MainActor
final class SlidingGlassLensPipeline {
    static let shared: SlidingGlassLensPipeline? = SlidingGlassLensPipeline()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipelineState: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: slidingGlassLensMSL, options: nil),
              let vertexFn = library.makeFunction(name: "slidingGlassVertex"),
              let fragmentFn = library.makeFunction(name: "slidingGlassFragment") else {
            return nil
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        guard let state = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
        self.device = device
        self.queue = queue
        self.pipelineState = state
    }
}

private final class SlidingGlassMetalSurface: NSView {
    let metalLayer = CAMetalLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        if let shared = SlidingGlassLensPipeline.shared {
            metalLayer.device = shared.device
            metalLayer.pixelFormat = .bgra8Unorm
            metalLayer.isOpaque = false
            metalLayer.framebufferOnly = false
            metalLayer.maximumDrawableCount = 3
            metalLayer.displaySyncEnabled = false
            metalLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
            metalLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer = metalLayer
        }
    }

    required init?(coder: NSCoder) { nil }
}

final class SlidingGlassLensNSView: NSView {
    var optical = false
    private let backdropGlass = NSGlassEffectView()
    private let metalSurface = SlidingGlassMetalSurface(frame: .zero)
    private var calmTex: MTLTexture?
    private var brightTex: MTLTexture?
    private var cachedKey: String = ""
    private var texSize: CGSize = .zero

    weak var engine: SlidingGlassEngine? {
        didSet { engine?.lensView = self }
    }
    var padX: CGFloat = 16
    var padY: CGFloat = 8

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        backdropGlass.style = .clear
        backdropGlass.wantsLayer = true
        addSubview(backdropGlass)

        metalSurface.frame = bounds
        metalSurface.autoresizingMask = [.width, .height]
        addSubview(metalSurface)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        metalSurface.metalLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        drawFrame()
    }

    override func layout() {
        super.layout()
        metalSurface.frame = bounds
        metalSurface.metalLayer.frame = metalSurface.bounds
        drawFrame()
    }

    @discardableResult
    func updateTexturesIfNeeded(key: String, size: CGSize, makeStrip: (Bool) -> AnyView) -> Bool {
        guard let shared = SlidingGlassLensPipeline.shared, size.width > 8, size.height > 8 else { return false }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let fullKey = "\(key)|\(Int((scale * 10).rounded()))"
        guard fullKey != cachedKey else { return false }
        guard let calmImage = renderImage(view: makeStrip(false), size: size, scale: scale),
              let brightImage = renderImage(view: makeStrip(true), size: size, scale: scale) else { return false }
        calmTex = uploadTexture(calmImage, device: shared.device)
        brightTex = uploadTexture(brightImage, device: shared.device)
        texSize = size
        cachedKey = fullKey
        drawFrame()
        return true
    }

    private func renderImage(view: AnyView, size: CGSize, scale: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        return renderer.cgImage
    }

    private func uploadTexture(_ image: CGImage, device: MTLDevice) -> MTLTexture? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        return tex
    }

    func drawFrame() {
        guard let shared = SlidingGlassLensPipeline.shared,
              let calmTex, let brightTex,
              let engine, engine.hasInitialized,
              engine.width > 4, engine.height > 4,
              bounds.width > 4, bounds.height > 4,
              window != nil else { return }

        let dropletScale = engine.dropletScale
        let scaledW = max(20, engine.width * dropletScale.x)
        let scaledH = max(18, engine.height * dropletScale.y)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropGlass.frame = NSRect(
            x: padX + engine.midX - scaledW / 2,
            y: (bounds.height - scaledH) / 2,
            width: scaledW,
            height: scaledH
        )
        backdropGlass.cornerRadius = scaledH / 2
        CATransaction.commit()

        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let metalLayer = metalSurface.metalLayer
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)

        guard let drawable = metalLayer.nextDrawable(),
              let cmd = shared.queue.makeCommandBuffer() else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rpd.colorAttachments[0].storeAction = .store

        var uniforms = SlidingGlassLensUniforms(
            viewSize: SIMD2(Float(bounds.width), Float(bounds.height)),
            texOrigin: SIMD2(Float(padX), Float(padY)),
            texSize: SIMD2(Float(texSize.width), Float(texSize.height)),
            pillCenter: SIMD2(Float(padX + engine.midX), Float(padY + texSize.height / 2)),
            pillHalfSize: SIMD2(Float(engine.width / 2), Float(engine.height / 2)),
            squashScale: SIMD2(Float(dropletScale.x), Float(dropletScale.y)),
            lift: Float(min(1.2, max(0, engine.lift))),
            velX: Float(engine.visualVelocityX),
            optical: optical ? 1 : 0
        )

        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }
        enc.setRenderPipelineState(shared.pipelineState)
        enc.setFragmentTexture(calmTex, index: 0)
        enc.setFragmentTexture(brightTex, index: 1)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<SlidingGlassLensUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

private struct SlidingGlassLensLayer: NSViewRepresentable {
    let engine: SlidingGlassEngine
    let trackSize: CGSize
    let padX: CGFloat
    let padY: CGFloat
    let optical: Bool
    let renderKey: String
    let makeStrip: (Bool) -> AnyView

    func makeNSView(context: Context) -> SlidingGlassLensNSView {
        let view = SlidingGlassLensNSView(frame: .zero)
        view.optical = optical
        view.padX = padX
        view.padY = padY
        view.engine = engine
        view.updateTexturesIfNeeded(key: renderKey, size: trackSize, makeStrip: makeStrip)
        return view
    }

    func updateNSView(_ nsView: SlidingGlassLensNSView, context: Context) {
        nsView.optical = optical
        nsView.padX = padX
        nsView.padY = padY
        nsView.engine = engine
        let rebuilt = nsView.updateTexturesIfNeeded(key: renderKey, size: trackSize, makeStrip: makeStrip)
        if !rebuilt, !engine.isAnimating {
            nsView.drawFrame()
        }
    }

    static func dismantleNSView(_ nsView: SlidingGlassLensNSView, coordinator: ()) {
        if nsView.engine?.lensView === nsView { nsView.engine?.lensView = nil }
        nsView.engine = nil
    }
}

private struct SlidingGlassThumb: View {
    let engine: SlidingGlassEngine

    var body: some View {
        if engine.hasInitialized, engine.width > 4, engine.height > 4 {
            let lift = min(1.2, max(0, engine.lift))
            let scale = engine.dropletScale
            Capsule()
                .fill(.clear)
                .glassEffect(.clear, in: .capsule)
                .glassControlRim(intensity: 1 + 0.25 * lift)
                .frame(width: max(20, engine.width), height: max(18, engine.height))
                .scaleEffect(x: scale.x, y: scale.y, anchor: .center)
                .offset(x: engine.midX - engine.width / 2, y: 0)
                .transaction { $0.animation = nil }
                .allowsHitTesting(false)
        }
    }
}

public struct SlidingGlassTrack<Value: Hashable>: View {
    public let theme: ThemePalette
    @Binding public var selection: Value
    public let items: [(value: Value, label: String)]
    public var usesSerif: Bool
    public var useSystemFont: Bool
    public var onPreviewSelection: ((Value?) -> Void)?

    @State private var itemFrames: [Value: CGRect] = [:]
    @State private var trackSize: CGSize = .zero
    @State private var engine = SlidingGlassEngine()
    @State private var isDragging = false
    @State private var didMove = false
    @State private var pressStarted = false
    @State private var pendingPress: Task<Void, Never>?
    @State private var grabOffset: CGFloat = 0
    @State private var lastPreviewIndex: Int?

    public init(
        theme: ThemePalette = .default,
        selection: Binding<Value>,
        items: [(value: Value, label: String)],
        usesSerif: Bool = false,
        useSystemFont: Bool = false,
        onPreviewSelection: ((Value?) -> Void)? = nil
    ) {
        self.theme = theme
        self._selection = selection
        self.items = items
        self.usesSerif = usesSerif
        self.useSystemFont = useSystemFont
        self.onPreviewSelection = onPreviewSelection
    }

    private var selectedIndex: Int {
        items.firstIndex(where: { $0.value == selection }) ?? 0
    }

    private func currentFrames() -> [CGRect]? {
        guard !items.isEmpty else { return nil }
        let frames = items.compactMap { itemFrames[$0.value] }
        guard frames.count == items.count,
              frames.allSatisfy({ $0.width > 4 && $0.height > 4 }) else { return nil }
        return frames
    }

    private func rubberBandMid(_ raw: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> (midX: CGFloat, overPull: CGFloat) {
        let limit: CGFloat = 11
        let curve: CGFloat = 22
        if raw < minVal {
            let over = minVal - raw
            let offset = limit * (over / (over + curve))
            return (minVal - offset, -offset / limit)
        }
        if raw > maxVal {
            let over = raw - maxVal
            let offset = limit * (over / (over + curve))
            return (maxVal + offset, offset / limit)
        }
        return (raw, 0)
    }

    private func interpolatedWidth(at x: CGFloat, frames: [CGRect]) -> CGFloat {
        guard let first = frames.first, let last = frames.last else { return 0 }
        if x <= first.midX { return first.width }
        if x >= last.midX { return last.width }
        for i in 0..<(frames.count - 1) {
            let a = frames[i], b = frames[i + 1]
            if x >= a.midX && x <= b.midX {
                let t = (x - a.midX) / max(1, b.midX - a.midX)
                return a.width + (b.width - a.width) * t
            }
        }
        return last.width
    }

    private func nearestIndex(to x: CGFloat, in frames: [CGRect]) -> Int {
        guard !frames.isEmpty else { return 0 }
        var best = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (i, frame) in frames.enumerated() {
            let dist = abs(frame.midX - x)
            if dist < bestDist { bestDist = dist; best = i }
        }
        return best
    }

    private func segmentFont(medium: Bool) -> Font {
        if useSystemFont { return .system(size: 12, weight: medium ? .semibold : .medium) }
        return usesSerif
            ? FontPalette.serif(size: 13, display: false, medium: medium)
            : FontPalette.sans(size: 12, medium: medium)
    }

    @ViewBuilder
    private func labelStrip(bright: Bool) -> some View {
        let hPad: CGFloat = items.count >= 5 ? 5 : (items.count == 4 ? 8 : 11)
        let activeColor = useSystemFont ? Color.white : theme.primaryText
        let calmColor = useSystemFont ? Color.white.opacity(0.76) : theme.secondaryText
        HStack(spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.element.value) { _, item in
                ZStack {
                    Text(item.label).font(segmentFont(medium: true)).lineLimit(1).minimumScaleFactor(0.86).hidden()
                    Text(item.label)
                        .font(segmentFont(medium: useSystemFont ? bright : (usesSerif ? bright : false)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .foregroundStyle(bright ? activeColor : calmColor)
                }
                .padding(.horizontal, hPad)
                .padding(.vertical, 4.5)
                .frame(maxWidth: items.count > 2 ? .infinity : nil)
            }
        }
    }

    @Environment(\.panelAppearance) private var appearance

    public var body: some View {
        switch appearance {
        case .aqua:
            Aqua.SegmentedControl(values: items.map(\.value), selection: $selection) { value in
                Text(items.first { $0.value == value }?.label ?? "")
            }
        case .platinum, .paper, .graphite:
            PeriodSegments(items: items, selection: $selection)
        case .sequoia:
            Picker("", selection: $selection) {
                ForEach(items, id: \.value) { item in Text(item.label).tag(item.value) }
            }
            .labelsHidden().pickerStyle(.segmented).fixedSize()
        default:
            glassTrack
        }
    }

    @ViewBuilder private var glassTrack: some View {
        let usesMetalLens = SlidingGlassLensPipeline.shared != nil && trackSize.width > 8 && trackSize.height > 8
        let activeHighlight = usesMetalLens ? selectedIndex : (engine.hasInitialized ? engine.highlightedIndex : selectedIndex)
        let hPad: CGFloat = items.count >= 5 ? 5 : (items.count == 4 ? 8 : 11)
        let activeColor = useSystemFont ? Color.white : theme.primaryText
        let calmColor = useSystemFont ? Color.white.opacity(0.76) : theme.secondaryText

        HStack(spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.element.value) { index, item in
                let highlighted = activeHighlight == index
                ZStack {
                    Text(item.label).font(segmentFont(medium: true)).lineLimit(1).minimumScaleFactor(0.86).hidden().accessibilityHidden(true)
                    Text(item.label)
                        .font(segmentFont(medium: highlighted))
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .foregroundStyle(usesMetalLens ? Color.clear : (highlighted ? activeColor : calmColor))
                }
                .padding(.horizontal, hPad)
                .padding(.vertical, 4.5)
                .frame(maxWidth: items.count > 2 ? .infinity : nil)
                .contentShape(Capsule())
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("trackInner")) } action: { rect in
                    itemFrames[item.value] = rect
                    guard !pressStarted, let frames = currentFrames() else { return }
                    let idx = min(selectedIndex, frames.count - 1)
                    if !engine.hasInitialized { engine.snap(to: frames[idx], index: idx) }
                    else { engine.retarget(to: frames[idx], index: idx) }
                }
                .accessibilityElement()
                .accessibilityLabel(item.label)
                .accessibilityAddTraits(selection == item.value ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction {
                    if let frames = currentFrames(), frames.indices.contains(index) {
                        engine.release(to: index, frame: frames[index], tapImpulse: index == selectedIndex)
                    }
                    if item.value != selection {
                        withAnimation(.spring(duration: 0.30, bounce: 0.22)) { selection = item.value }
                    }
                }
            }
        }
        .coordinateSpace(name: "trackInner")
        .onGeometryChange(for: CGSize.self) { $0.size } action: { trackSize = $0 }
        .background(alignment: .topLeading) {
            if !usesMetalLens { SlidingGlassThumb(engine: engine) }
        }
        .overlay {
            if usesMetalLens {
                let renderKey = "\(usesSerif)|\(useSystemFont)|\(items.map(\.label).joined(separator: "\u{1F}"))|\(Int(trackSize.width.rounded()))x\(Int(trackSize.height.rounded()))"
                SlidingGlassLensLayer(
                    engine: engine,
                    trackSize: trackSize,
                    padX: 16,
                    padY: 8,
                    optical: !useSystemFont,
                    renderKey: renderKey,
                    makeStrip: { bright in AnyView(labelStrip(bright: bright)) }
                )
                .frame(width: trackSize.width + 32, height: trackSize.height + 16)
                .allowsHitTesting(false)
            }
        }
        .background(SlidingGlassBridge(engine: engine).allowsHitTesting(false))
        .padding(3)
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.55).allowsHitTesting(false)
        }
        .contentShape(Capsule())
        .onChange(of: selectedIndex) { _, newIndex in
            guard !isDragging, let frames = currentFrames(), frames.indices.contains(newIndex) else { return }
            engine.retarget(to: frames[newIndex], index: newIndex)
        }
        .onChange(of: items.map(\.value)) { _, newValues in
            let validSet = Set(newValues)
            itemFrames = itemFrames.filter { validSet.contains($0.key) }
            guard !isDragging, let frames = currentFrames() else { return }
            let idx = min(selectedIndex, frames.count - 1)
            engine.retarget(to: frames[idx], index: idx)
        }
        .onDisappear {
            pendingPress?.cancel(); pendingPress = nil
            isDragging = false; didMove = false; pressStarted = false; lastPreviewIndex = nil
            onPreviewSelection?(nil)
            engine.resetGesture()
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("trackInner"))
                .onChanged { value in
                    guard let frames = currentFrames() else { return }
                    if !pressStarted {
                        pressStarted = true
                        didMove = false
                        let thumbMinX = engine.midX - engine.width / 2
                        let thumbMaxX = engine.midX + engine.width / 2
                        let insideThumb = value.startLocation.x >= (thumbMinX - 6) && value.startLocation.x <= (thumbMaxX + 6)
                        grabOffset = insideThumb ? (value.startLocation.x - engine.midX) : 0
                        if insideThumb {
                            engine.beginPress()
                        } else {
                            let idx = nearestIndex(to: value.startLocation.x, in: frames)
                            let pressedValue = items[idx].value
                            pendingPress = Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(120))
                                guard !Task.isCancelled, pressStarted, !didMove, let frame = itemFrames[pressedValue] else { return }
                                engine.beginPress(over: frame)
                            }
                        }
                    }
                    if abs(value.translation.width) > 3 || didMove {
                        if !didMove { pendingPress?.cancel(); pendingPress = nil; didMove = true; isDragging = true }
                        let rawMid = value.location.x - grabOffset
                        let minMid = frames[0].midX, maxMid = frames[frames.count - 1].midX
                        let (boundedMid, overPull) = rubberBandMid(rawMid, min: minMid, max: maxMid)
                        let clampedWidthX = min(maxMid, max(minMid, boundedMid))
                        let hovered = nearestIndex(to: clampedWidthX, in: frames)
                        engine.trackDrag(midX: boundedMid, width: interpolatedWidth(at: clampedWidthX, frames: frames), overPull: overPull, index: hovered)
                        if onPreviewSelection != nil, hovered != lastPreviewIndex, items.indices.contains(hovered) {
                            lastPreviewIndex = hovered
                            withAnimation(.spring(duration: 0.28, bounce: 0.16)) { onPreviewSelection?(items[hovered].value) }
                        }
                    }
                }
                .onEnded { value in
                    pendingPress?.cancel(); pendingPress = nil
                    let wasDragging = didMove
                    isDragging = false; didMove = false; pressStarted = false; lastPreviewIndex = nil
                    guard let frames = currentFrames() else {
                        withAnimation(.spring(duration: 0.28, bounce: 0.16)) { onPreviewSelection?(nil) }
                        engine.resetGesture()
                        return
                    }
                    let targetIdx: Int
                    if wasDragging {
                        let currentNearest = nearestIndex(to: engine.midX, in: frames)
                        let releaseVel = engine.visualVelocityX
                        if abs(releaseVel) >= 165 {
                            let projected = nearestIndex(to: engine.midX + releaseVel * 0.095, in: frames)
                            targetIdx = min(frames.count - 1, max(0, min(currentNearest + 1, max(currentNearest - 1, projected))))
                        } else {
                            targetIdx = currentNearest
                        }
                    } else {
                        targetIdx = nearestIndex(to: value.location.x, in: frames)
                    }
                    engine.release(to: targetIdx, frame: frames[targetIdx], tapImpulse: !wasDragging && targetIdx == selectedIndex)
                    let changed = items.indices.contains(targetIdx) && items[targetIdx].value != selection
                    if changed || onPreviewSelection != nil {
                        withAnimation(.spring(duration: 0.30, bounce: 0.20)) {
                            onPreviewSelection?(nil)
                            if changed { selection = items[targetIdx].value }
                        }
                    }
                }
        )
    }
}
