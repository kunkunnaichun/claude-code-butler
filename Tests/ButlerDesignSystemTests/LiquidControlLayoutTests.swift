import ButlerDesignSystem
import CoreGraphics
import Testing

@Suite("Liquid control geometry")
struct LiquidControlLayoutTests {
    typealias Layout = LiquidControlLayout

    @Test("A single refresh action has no expansion control")
    func oneAction() throws {
        let drops = Layout.drops(count: 1, spread: 1, emphasis: [], pressure: 0)
        #expect(drops.count == 1)
        let frame = try #require(drops.first?.frame)
        #expect(frame.midX == Layout.width / 2)
        #expect(frame.midY == Layout.compactHeight / 2)
        #expect(frame.height == frame.width)
        #expect(frame.height >= 44)
    }

    @Test("Only the expander is visible after collapse", arguments: [2, 3])
    func collapse(count: Int) throws {
        let drops = Layout.drops(count: count, spread: 0, emphasis: [0, 0, 1, 1], pressure: 1)
        #expect(drops.count == count + 1)
        #expect(drops.dropLast().allSatisfy { $0.frame.isEmpty })
        let button = try #require(drops.last?.frame)
        #expect(button.height >= 44)
        #expect(button.midX == Layout.width / 2)
        #expect(button.minY >= 0 && button.maxY <= Layout.compactHeight)
    }

    @Test("Hover can expand every label without losing the original pointer", arguments: [1, 2, 3])
    func hitTargets(count: Int) {
        let rest = Layout.drops(count: count, spread: 1, emphasis: [], pressure: 0)
        for index in rest.indices {
            let weights: [CGFloat] = rest.indices.map { $0 == index ? 1 : 0 }
            let drops = Layout.drops(count: count, spread: 1, emphasis: weights, pressure: 1)
            let original = rest[index].frame
            #expect(drops[index].frame.contains(original))
            for i in drops.indices {
                for j in drops.indices where j > i {
                    #expect(!drops[i].frame.intersects(drops[j].frame))
                }
            }
        }
    }

    @Test("Spring overshoot and rapid direction changes cannot clip the glass")
    func bounds() {
        let layer = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        for count in 1...3 {
            for step in -10...110 {
                let phase = CGFloat(step) / 100
                let drops = Layout.drops(count: count, spread: phase,
                                         emphasis: [phase, 1.1 - phase, phase, phase], pressure: 1.1)
                #expect(drops.allSatisfy { layer.contains($0.frame) && $0.frame.width >= $0.frame.height })
            }
        }
    }
}
