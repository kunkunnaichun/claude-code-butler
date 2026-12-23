import CoreGraphics
import Metal
import Testing
@testable import ButlerDesignSystem

@Suite("Liquid glass highlights")
struct LiquidClusterTests {
    @Test("The glass has clear centres, a lit rim and a bridge only at close range",
          .enabled(if: MTLCreateSystemDefaultDevice()?.hasUnifiedMemory == true))
    @MainActor func opticalEdges() throws {
        let renderer = try #require(ClusterPipeline.shared)
        let size = CGSize(width: 160, height: 80)
        let left = LiquidCluster.Drop(frame: CGRect(x: 12, y: 10, width: 60, height: 60))
        let right = LiquidCluster.Drop(frame: CGRect(x: 88, y: 10, width: 60, height: 60))
        let idle = try #require(renderer.render([left, right], light: nil, size: size, scale: 2))
        #expect(idle.width == 320 && idle.height == 160)
        #expect(try alpha(idle, x: 42, y: 40) < 20)
        #expect(try alpha(idle, x: 24, y: 16) > 80)
        #expect(try alpha(idle, x: 80, y: 40) < 25)
        #expect(try alpha(idle, x: 0, y: 0) == 0)

        let close = LiquidCluster.Drop(frame: right.frame.offsetBy(dx: -9, dy: 0), warmth: 1, lift: 1)
        let joined = try #require(renderer.render([left, close], light: nil, size: size, scale: 2))
        #expect(try alpha(joined, x: 75, y: 40) > 40)
        #expect(try alpha(joined, x: 109, y: 40) > 60)
        let cached = try #require(renderer.render([left, close], light: nil, size: size, scale: 2))
        #expect(cached === joined)
    }

    private func alpha(_ image: CGImage, x: Int, y: Int) throws -> UInt8 {
        let bytes = try #require(image.dataProvider?.data)
        let address = try #require(CFDataGetBytePtr(bytes))
        return withExtendedLifetime(bytes) { address[y * 2 * image.bytesPerRow + x * 2 * 4 + 3] }
    }
}
