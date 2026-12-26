import Foundation
import Testing
@testable import ClaudeCodeButlerApp

struct ActivityScaleTests {
    @Test func bandsIgnoreIdleDaysAndHandleOutliers() {
        let scale = ActivityScale(tokens: [0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 1_000_000])
        #expect([0, 1, 6, 8, 1_000_000].map(scale.level) == [0, 1, 2, 3, 4])
        #expect(ActivityScale(tokens: []).level(0) == 0)
        #expect(ActivityScale(tokens: [1, 1]).level(1) == 4)
    }
}

extension ActivityScaleTests {
    @Test func gapsDoNotSelectAnotherDate() {
        let grid = ActivityGrid(width: 451)
        let first = grid.frame(0)
        let count = 52
        for index in 0..<count {
            let rect = grid.frame(index)
            #expect(grid.hit(CGPoint(x: rect.midX, y: rect.midY), count: count) == index)
        }
        for step in 0..<Int(ActivityGrid.columnGap) {
            #expect(grid.hit(CGPoint(x: first.maxX + CGFloat(step), y: first.midY), count: count) == nil)
        }
        #expect(grid.hit(CGPoint(x: first.midX, y: first.maxY + 2), count: count) == nil)
        #expect(grid.hit(CGPoint(x: first.maxX + 2, y: first.maxY + 2), count: count) == nil)
        #expect(grid.hit(CGPoint(x: grid.frame(52).midX, y: grid.frame(52).midY), count: count) == nil)
        #expect(grid.hit(CGPoint(x: -1, y: 0), count: count) == nil)
    }
}
