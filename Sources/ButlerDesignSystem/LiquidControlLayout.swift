import CoreGraphics

/// Shared geometry for the glass, labels and hit targets of a collapsible row.
/// The last drop is the expander, omitted for a single, always-visible action.
public enum LiquidControlLayout {
    public static let width: CGFloat = 344
    public static let height: CGFloat = 136
    public static let compactHeight: CGFloat = 66

    public static func drops(
        count: Int, spread: CGFloat, emphasis: [CGFloat], pressure: CGFloat
    ) -> [LiquidCluster.Drop] {
        guard (1...3).contains(count) else { return [] }
        let progress = min(1.06, max(0, spread))
        let down = min(1, max(0, pressure))
        let midpoint = width / 2
        let lifts = (0...count).map { i in
            emphasis.indices.contains(i) ? min(1.06, max(0, emphasis[i])) : 0
        }
        // Retargeting a spring mid-flight can briefly raise two orbs at once.
        // Limit the total growth so the controls stay inside the layer.
        let total = lifts.prefix(count).reduce(0, +)
        let expansion = max(1, total / 1.06)
        let gap = 16 - 7 * min(1, total)
        let widths = lifts.prefix(count).map { 58 + 74 * $0 / expansion }
        let span = widths.reduce(0, +) + gap * CGFloat(count - 1)
        let horizontal = max(0, (progress - 0.18) / 0.82)
        let reach = min(1, progress * 1.34)
        var x = -span / 2
        var result = [LiquidCluster.Drop]()
        for index in 0..<count {
            let lift = lifts[index] / expansion
            let w = widths[index]
            let cx = midpoint + (x + w / 2) * horizontal
            x += w + gap
            let size = CGSize(width: (w + 3 * down * lift) * reach,
                              height: (58 + 4 * lift + 3 * down * lift) * reach)
            let frame = CGRect(x: cx - size.width / 2, y: compactHeight / 2 - size.height / 2,
                               width: size.width, height: size.height)
            result.append(.init(frame: frame, warmth: lift * (0.86 + down * 0.28), lift: lift))
        }
        if count > 1 {
            let lift = lifts[count]
            let radius = 26 + (2.4 + down * 3.5) * lift + 3.4 * sin(min(1, progress) * .pi)
            let centerY = min(height - radius - 1, compactHeight / 2 + progress * 70)
            let frame = CGRect(x: midpoint - radius, y: centerY - radius, width: radius * 2, height: radius * 2)
            result.append(.init(frame: frame, warmth: lift * (0.72 + down * 0.28), lift: lift))
        }
        return result
    }
}
