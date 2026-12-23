import CoreGraphics
import Metal
import SwiftUI

/// A single meniscus shared by up to four controls. Background sampling remains
/// inside the system glass. The GPU only receives control geometry, in points.
public struct LiquidCluster: View {
    public struct Drop: Equatable, Sendable {
        public var frame: CGRect
        public var warmth: CGFloat
        public var lift: CGFloat

        public init(frame: CGRect, warmth: CGFloat = 0, lift: CGFloat = 0) {
            self.frame = frame
            self.warmth = warmth
            self.lift = lift
        }
    }

    public static var supported: Bool { ClusterPipeline.shared != nil }
    public let drops: [Drop]
    public let light: CGPoint?

    public init(_ drops: [Drop], light: CGPoint? = nil) {
        self.light = light
        self.drops = drops
    }

    @Environment(\.displayScale) private var scale

    // Publish one transparent image in the same SwiftUI transaction as the
    // labels. A separate CAMetalLayer can present one frame later on macOS.
    public var body: some View {
        GeometryReader { proxy in
            if let image = ClusterPipeline.shared?.render(drops, light: light, size: proxy.size, scale: scale) {
                Image(decorative: image, scale: scale)
                    .resizable()
                    .interpolation(.high)
                    .transaction { $0.animation = nil }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private let clusterSource = """
#include <metal_stdlib>
using namespace metal;

struct GlassVertex { float4 position [[position]]; float2 uv; };
struct Cluster {
    float4 shape[4];  // centre, half-length of the straight portion, radius
    float4 tint;
    float4 lift;
    float4 size;  // width, height, local pointer x/y (negative when outside)
};

vertex GlassVertex clusterVertex(uint id [[vertex_id]]) {
    float2 uv = float2(id & 1u, id >> 1u);
    return { float4(uv.x*2-1, 1-uv.y*2, 0, 1), uv };
}

// Smooth minimum of capsule distance fields. Interpolate optical parameters
// with the very same weights so there is no seam across a liquid bridge.
float3 clusterField(float2 p, constant Cluster &u) {
    float3 field = float3(1000, 0, 0);
    for (uint i=0; i<4; ++i) {
        float4 s = u.shape[i];
        if (s.w < 0.2) continue;
        float2 pos = p - s.xy;
        pos.x -= clamp(pos.x, -s.z, s.z);
        float3 next = float3(length(pos)-s.w, u.tint[i], u.lift[i]);
        float k = min(s.w * 0.76, 21.5);
        float h = saturate(0.5 + 0.5*(next.x-field.x)/k);
        field = mix(next,field,h);
        field.x -= k*h*(1.0-h);
    }
    return field;
}

fragment float4 clusterFragment(GlassVertex in [[stage_in]], constant Cluster &u [[buffer(0)]]) {
    float2 p = in.uv*u.size.xy;
    float3 field = clusterField(p,u);
    float d = field.x;
    float2 grad = float2(dfdx(d),dfdy(d));
    float aa = max(0.24, length(grad)*0.75);
    if (d > 5.0) return float4(0.0);
    float2 n = grad/max(length(grad),0.0001);
    float lift = saturate(field.z);
    float depth = max(-d,0.0);
    float curve = exp(-depth/(2.35+lift*1.2));
    float rim = 1.0-smoothstep(0.12,1.08,abs(d+0.58));
    // Fresnel response with two opposing soft boxes. The highlight turns as
    // the droplet rises, while the relatively flat centre transmits colour.
    float2 key = normalize(float2(-0.62+lift*0.91,-0.84));
    float facing = dot(n,key);
    float light = pow(max(facing,0.0),5.0) + 0.64*pow(max(-facing,0.0),7.0);
    float sparkle = (0.038 + 0.33*light)*curve + (0.055+0.37*light)*rim;
    float band = exp(-powr(abs(depth-3.6)*0.34,2.0));
    sparkle += band*0.105*light;
    if (u.size.z >= 0.0) {
        float2 delta = p - u.size.zw;
        float local = exp(-dot(delta,delta)/1900.0);
        sparkle += local * (0.13 + 0.16*curve + 0.42*rim);
    }
    float warm = saturate(field.y);
    float3 dye = mix(float3(0.68,0.76,0.82),float3(1.0,0.47,0.12),warm);
    float fill = 0.021 + warm*0.32 + lift*0.035;
    float3 colour = dye*fill;
    float alpha = fill;
    float spec = saturate(sparkle*(0.87+0.35*lift));
    colour = mix(colour, mix(float3(0.98,0.99,1.0),float3(1.0,0.88,0.66),warm), spec);
    alpha += (1.0-alpha)*spec;
    float inside = 1.0-smoothstep(-aa,aa,d);
    float shade = 0.16*exp(-abs(d)*0.62)*(0.65+0.35*n.y);
    return float4(colour*inside, mix(shade,alpha,inside));
}
"""

private struct ClusterUniforms: Equatable {
    var shape0, shape1, shape2, shape3: SIMD4<Float>
    var tint, lift, size: SIMD4<Float>
}

@MainActor final class ClusterPipeline {
    static let shared = ClusterPipeline()
    private let state: MTLRenderPipelineState
    private let queue: MTLCommandQueue

    private let colourSpace = CGColorSpace(name: CGColorSpace.sRGB)
    private var target: MTLTexture?
    private var lastFrame: (uniforms: ClusterUniforms, image: CGImage)?

    private init?() {
        // The offscreen texture is shared with Core Graphics. Fall back to
        // native lenses on GPUs without shared texture storage.
        guard let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory,
              let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: clusterSource, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "clusterVertex")
            d.fragmentFunction = library.makeFunction(name: "clusterFragment")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            state = try device.makeRenderPipelineState(descriptor: d)
            self.queue = queue
        } catch {
            #if DEBUG
            NSLog("Glass cluster unavailable: %@", error.localizedDescription)
            #endif
            return nil
        }
    }

    func render(_ drops: [LiquidCluster.Drop], light: CGPoint?, size: CGSize, scale: CGFloat) -> CGImage? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let colourSpace else { return nil }
        func capsule(_ index: Int) -> SIMD4<Float> {
            guard drops.indices.contains(index) else { return .zero }
            let r = drops[index].frame
            return SIMD4(Float(r.midX), Float(r.midY), max(0, Float(r.width - r.height) * 0.5), Float(r.height * 0.5))
        }
        var uniforms = ClusterUniforms(
            shape0: capsule(0), shape1: capsule(1), shape2: capsule(2), shape3: capsule(3),
            tint: .zero, lift: .zero,
            size: SIMD4(Float(size.width), Float(size.height), Float(light?.x ?? -1), Float(light?.y ?? -1))
        )
        for (index, item) in drops.prefix(4).enumerated() {
            uniforms.tint[index] = Float(item.warmth)
            uniforms.lift[index] = Float(item.lift)
        }
        if let lastFrame, lastFrame.uniforms == uniforms,
           lastFrame.image.width == width, lastFrame.image.height == height {
            return lastFrame.image
        }
        if target?.width != width || target?.height != height {
            let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
            format.storageMode = .shared
            format.usage = .renderTarget
            target = state.device.makeTexture(descriptor: format)
        }
        guard let target, let command = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(state)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ClusterUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        command.commit()

        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colourSpace, bitmapInfo: flags),
              let pixels = context.data else { return nil }
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        target.getBytes(pixels, bytesPerRow: context.bytesPerRow, from: MTLRegionMake2D(0, 0, width, height),
                        mipmapLevel: 0)
        guard let image = context.makeImage() else { return nil }
        lastFrame = (uniforms, image)
        return image
    }
}
