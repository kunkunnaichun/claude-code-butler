import SwiftUI
import ButlerCore
import ButlerDesignSystem

/// Percentile bands keep one exceptionally busy day from washing out the rest.
struct ActivityScale {
    private let thresholds: [Int]

    init(tokens: [Int]) {
        let values = tokens.filter { $0 > 0 }.sorted()
        thresholds = values.isEmpty ? [] : [0.5, 0.75, 0.9].map { values[Int(Double(values.count) * $0)] }
    }

    func level(_ tokens: Int) -> Int {
        tokens > 0 ? 1 + thresholds.filter { tokens >= $0 }.count : 0
    }
}

/// Drawing and hit testing use the same local coordinates. Gutters and
/// unpopulated future dates leave the last valid day selected.
struct ActivityGrid {
    static let rows = 7
    static let columns = 8
    static let cellHeight: CGFloat = 14
    static let rowGap: CGFloat = 3
    static let columnGap: CGFloat = 4
    static let height = CGFloat(rows) * (cellHeight + rowGap) - rowGap
    let width: CGFloat
    var cellWidth: CGFloat { max(0, (width + Self.columnGap) / CGFloat(Self.columns) - Self.columnGap) }

    func frame(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index / Self.rows) * (cellWidth + Self.columnGap),
               y: CGFloat(index % Self.rows) * (Self.cellHeight + Self.rowGap),
               width: cellWidth, height: Self.cellHeight)
    }

    func hit(_ point: CGPoint, count: Int) -> Int? {
        guard point.x >= 0, point.x < width, point.y >= 0, point.y < Self.height else { return nil }
        let column = Int(point.x / (cellWidth + Self.columnGap))
        let row = Int(point.y / (Self.cellHeight + Self.rowGap))
        let index = column * Self.rows + row
        guard index < count, frame(index).contains(point) else { return nil }
        return index
    }
}

struct ActivityHeatmap<Control: View>: View {
    let days: [ClaudeUsageSnapshot.Day]
    @ViewBuilder var control: () -> Control
    @Environment(\.panelPalette) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Date?
    @State private var pinned: Date?

    private func shade(_ level: Int) -> Color {
        level == 0 ? theme.primaryText.opacity(0.08) : theme.terracotta.opacity([0, 0.26, 0.5, 0.76, 1][level])
    }

    private func dateLabel(_ day: ClaudeUsageSnapshot.Day) -> String {
        day.date.formatted(.dateTime.month(.abbreviated).day().weekday(.abbreviated)
            .locale(Locale(identifier: L("zh_CN", "en_US"))))
    }

    var body: some View {
        let scale = ActivityScale(tokens: days.map { $0.totals.tokens })
        let selected = days.first { $0.date == (hovered ?? pinned) }
        HStack(alignment: .top, spacing: 17) {
            HStack(spacing: ActivityGrid.columnGap) {
                VStack(spacing: ActivityGrid.rowGap) {
                    Color.clear.frame(height: 16)
                    ForEach(0..<ActivityGrid.rows, id: \.self) { row in
                        Text(L(["周一","周二","周三","周四","周五","周六","周日"][row],
                               ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"][row]))
                            .font(.system(size: 11, weight: .medium)).frame(height: ActivityGrid.cellHeight)
                    }
                }.frame(width: 36).foregroundStyle(theme.secondaryText)
                VStack(spacing: ActivityGrid.rowGap) {
                    HStack(spacing: ActivityGrid.columnGap) {
                        ForEach(0..<ActivityGrid.columns, id: \.self) { week in
                            Color.clear.frame(height: 16).overlay(alignment: .leading) {
                                Text(monthLabel(week)).font(.system(size: 11, weight: .semibold))
                                    .fixedSize().foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                    grid(scale: scale, selected: selected?.date)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(L("活跃日历", "Activity")).font(.headline)
                    Spacer()
                    control()
                }
                Spacer(minLength: 4)
                if let selected {
                    Text(dateLabel(selected)).font(.callout.weight(.medium))
                    Spacer(minLength: 3)
                    detail(L("调用", "Calls"), selected.totals.calls.formatted())
                    detail(L("总 Token", "Total tokens"), compactCount(selected.totals.tokens))
                    detail(L("缓存读取", "Cache read"), compactCount(selected.totals.cacheRead))
                } else {
                    HStack(spacing: 4) {
                        Text(L("少", "Less"))
                        ForEach(0..<5, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 3).fill(shade(i)).frame(width: 12, height: 12)
                        }
                        Text(L("多", "More"))
                    }.font(.callout).foregroundStyle(theme.secondaryText)
                    .help(L("按每日总 Token 分档", "Intensity by daily token count"))
                    Spacer(minLength: 4)
                    Text(L("悬停查看每日用量", "Hover for daily usage"))
                    Text(L("点按固定日期", "Click to pin a day"))
                }
                Spacer(minLength: 2)
            }
            .font(.callout).lineLimit(1).minimumScaleFactor(0.85)
            .frame(width: 161, height: ActivityGrid.height + 16 + ActivityGrid.rowGap)
        }.foregroundStyle(theme.primaryText)
    }

    private func detail(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(theme.secondaryText)
            Spacer(minLength: 2)
            Text(value).monospacedDigit()
        }.frame(height: 20)
    }

    private func monthLabel(_ week: Int) -> String {
        let index = week * 7
        guard days.indices.contains(index) else { return "" }
        let date = days[index].date
        let calendar = Calendar.current
        guard index == 0 || !calendar.isDate(days[index - 7].date, equalTo: date, toGranularity: .month) else { return "" }
        return date.formatted(.dateTime.month(AppLanguage.shared.english ? .abbreviated : .wide)
            .locale(Locale(identifier: L("zh_CN", "en_US"))))
    }

    private func grid(scale: ActivityScale, selected: Date?) -> some View {
        GeometryReader { proxy in
            let layout = ActivityGrid(width: proxy.size.width)
            let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
            ZStack(alignment: .topLeading) {
                ForEach(days.indices, id: \.self) { index in
                    let day = days[index]
                    let rect = layout.frame(index)
                    Button {
                        pinned = pinned == day.date ? nil : day.date
                    } label: {
                        shape.fill(shade(scale.level(day.totals.tokens)))
                            .frame(width: rect.width, height: rect.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dateLabel(day))
                    .accessibilityValue(L("\(day.totals.calls) 次调用", "\(day.totals.calls) calls") + " · \(day.totals.tokens) tokens")
                    .accessibilityAddTraits(pinned == day.date ? .isSelected : [])
                    .position(x: rect.midX, y: rect.midY)
                }
                if let index = days.firstIndex(where: { $0.date == selected }) {
                    let rect = layout.frame(index)
                    shape.strokeBorder(theme.primaryText, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.13), value: index)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: proxy.size.width, height: ActivityGrid.height)
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    guard let index = layout.hit(point, count: days.count),
                          hovered != days[index].date else { return }
                    hovered = days[index].date
                case .ended:
                    hovered = nil
                }
            }
        }.frame(height: ActivityGrid.height)
    }
}
