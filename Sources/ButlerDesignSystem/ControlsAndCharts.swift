import ButlerCore
import Charts
import SwiftUI

public struct ElasticPullModifier: ViewModifier {
    @Environment(\.panelAppearance) private var appearance
    public let limit: CGFloat
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.48, bounce: 0.39)))
    private var pull: CGSize = .zero

    public init(limit: CGFloat = 7) {
        self.limit = limit
    }

    public func body(content: Content) -> some View {
        if appearance.usesMacControls {
            content
        } else {
            elastic(content)
        }
    }

    private func elastic(_ content: Content) -> some View {
        let dx = pull.width, dy = pull.height
        let stretch = (abs(dx) - abs(dy)) / limit
        let tension: CGFloat = limit >= 10 ? 0.044 : 0.026
        return content
            .liquidLift(limit >= 10 ? 0.018 : 0.045)
            .scaleEffect(x: 1 + stretch * tension, y: 1 - stretch * tension)
            .offset(x: dx, y: dy)
            .highPriorityGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .updating($pull) { value, state, transaction in
                        let delta = value.translation
                        let length = hypot(delta.width, delta.height)
                        let ratio = limit / (length + limit * 2.2)
                        state = CGSize(width: delta.width * ratio, height: delta.height * ratio)
                        transaction.animation = .interactiveSpring(response: 0.13, dampingFraction: 0.86)
                    },
                isEnabled: enabled && !reduceMotion
            )
    }
}

public extension View {
    func elasticPull(limit: CGFloat = 7) -> some View {
        modifier(ElasticPullModifier(limit: limit))
    }
}

public struct DiagonalCautionStripes: View {
    public let color: Color
    public init(color: Color) { self.color = color }

    public var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 9
            var x: CGFloat = -size.height
            var path = Path()
            while x < size.width + size.height {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += step
            }
            ctx.stroke(path, with: .color(color), lineWidth: 2.2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public struct ButlerGlassActionStyle: ButtonStyle {
    public var routeTile: Bool
    public var paused: CGFloat
    public var highlight: Bool
    @State private var pointer: CGPoint?
    private var hovering: Bool { pointer != nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.panelAppearance) private var appearance
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceTransparency) private var opaque

    public init(routeTile: Bool = false, paused: CGFloat = 0, highlight: Bool = false) {
        self.routeTile = routeTile
        self.paused = paused
        self.highlight = highlight
    }

    public func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed && !reduceMotion
        let liquidRoute = appearance == .liquid && routeTile
        Group {
            if appearance.usesMacControls {
                configuration.label
                    .background {
                        if paused > 0.01 {
                            pausedBackground(RoundedRectangle(cornerRadius: 7))
                        } else {
                            MacControlFace(selected: highlight, pressed: configuration.isPressed)
                        }
                    }
                    .contentShape(Rectangle())
            } else if appearance == .classic {
                classic(configuration)
            } else if routeTile {
                routeLens(configuration)
            } else {
                action(configuration)
            }
        }
        .scaleEffect(down ? (liquidRoute ? 0.976 : (routeTile ? 0.987 : 0.975)) : 1)
        .opacity(enabled ? 1 : 0.64)
        .animation(reduceMotion ? nil : LiquidMotion.press, value: configuration.isPressed)
        .onContinuousHover { phase in
            guard enabled, !reduceMotion else { return }
            switch phase {
            case .active(let point): pointer = point
            case .ended: pointer = nil
            }
        }
        .onChange(of: enabled) { _, _ in pointer = nil }
    }

    private func routeLens(_ configuration: Configuration) -> some View {
        let unavailable = paused > 0.01
        let orange = Color(red: 1, green: 0.43, blue: 0.085)
        return configuration.label
            .shadow(color: unavailable ? .clear : .black.opacity(0.70), radius: 1.4, y: 0.6)
            .shadow(color: unavailable ? .clear : .black.opacity(0.30), radius: 4, y: 1)
            .background {
                if unavailable {
                    pausedBackground(Capsule())
                } else {
                    GeometryReader { geo in
                        LiquidLens(tint: highlight ? orange : nil,
                                   amount: highlight ? 0.38 : 0.44,
                                   focus: enabled && !reduceMotion ? pointer.map {
                                       UnitPoint(x: $0.x / max(1, geo.size.width), y: $0.y / max(1, geo.size.height))
                                   } : nil, pressed: configuration.isPressed)
                    }
                }
            }
            .contentShape(Capsule())
    }

    private func action(_ configuration: Configuration) -> some View {
        let peach = Color(red: 1, green: 0.64, blue: 0.38)
        let glass: Glass = .clear.tint(.black.opacity(hovering ? 0.10 : 0.18))
        return configuration.label
            .environment(\.colorScheme, .dark)
            .shadow(color: .black.opacity(0.42), radius: 1.4, y: 0.5)
            .contentShape(Capsule())
            .background {
                if highlight { Capsule().fill(peach.opacity(hovering ? 0.31 : 0.22)) }
            }
            .clearLensEdge(active: highlight)
            .glassEffect(highlight ? .identity : glass.interactive(), in: .capsule)
            .environment(\.colorScheme, .dark)
            .overlay {
                if highlight {
                    Capsule().strokeBorder(LinearGradient(colors: [peach.opacity(0.52),
                        peach.opacity(0.08), peach.opacity(0.30)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
            }
    }

    private func pausedBackground<S: Shape>(_ shape: S) -> some View {
        ZStack {
            shape.fill(Color.black.opacity(0.22))
            ZStack {
                shape.fill(Color(red: 0.935, green: 0.916, blue: 0.875).opacity(0.92))
                DiagonalCautionStripes(color: Color.black.opacity(0.032)).clipShape(shape)
            }
            .mask(alignment: .leading) {
                Rectangle().scaleEffect(x: max(0.001, paused), y: 1, anchor: .leading)
            }
        }
        .allowsHitTesting(false)
    }

    private func classic(_ configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: routeTile ? (pressed && !reduceMotion ? 17 : 13) : 10, style: .continuous)
        let theme = ThemePalette.default
        let isPaused = paused > 0.01
        let tint = highlight
            ? theme.terracotta.opacity(0.24)
            : (isPaused ? Color.clear : (routeTile ? theme.tileGlassTint(hovering: hovering) : Color.black.opacity(hovering ? 0.14 : 0.22)))
        return configuration.label
            .contentShape(Rectangle())
            .background {
                if opaque && !isPaused { shape.fill(highlight ? theme.restricted : theme.warmInk) }
                if routeTile && paused > 0 {
                    pausedBackground(shape)
                }
            }
            .glassEffect(isPaused || opaque ? .identity : .clear.tint(tint).interactive(), in: shape)
            .overlay {
                if routeTile && isPaused {
                    shape.strokeBorder(Color.black.opacity(0.14 * Double(paused)), lineWidth: 0.65)
                        .allowsHitTesting(false).accessibilityHidden(true)
                } else {
                    shape.strokeBorder(.white.opacity(hovering ? 0.20 : (routeTile ? 0.09 : 0.14)), lineWidth: 0.6)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay {
                if routeTile, !isPaused, !reduceMotion, let pointer {
                    GeometryReader { proxy in
                        let reflection = UnitPoint(
                            x: min(1, max(0, pointer.x / max(1, proxy.size.width))),
                            y: min(1, max(0, pointer.y / max(1, proxy.size.height)))
                        )
                        shape.strokeBorder(
                            RadialGradient(colors: [.white.opacity(pressed ? 0.85 : 0.62), .clear],
                                           center: reflection, startRadius: 0, endRadius: 58),
                            lineWidth: 1.25
                        )
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
    }
}

public struct SketchPadlock: View, @MainActor Animatable {
    public let color: Color
    public var size: CGFloat
    public var drawProgress: CGFloat
    public var shackleClosed: CGFloat

    public init(color: Color, size: CGFloat = 13, drawProgress: CGFloat = 1.0, shackleClosed: CGFloat = 1.0) {
        self.color = color
        self.size = size
        self.drawProgress = drawProgress
        self.shackleClosed = shackleClosed
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(drawProgress, shackleClosed) }
        set { drawProgress = newValue.first; shackleClosed = newValue.second }
    }

    public var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width, h = canvasSize.height
            let stroke = StrokeStyle(lineWidth: max(1.15, w * 0.08), lineCap: .round, lineJoin: .round)
            let p = max(0, min(1, drawProgress))
            let dropOffset = (1 - max(0, min(1, shackleClosed))) * (-h * 0.14)

            var shackle = Path()
            shackle.move(to: CGPoint(x: w * 0.30, y: h * 0.44 + dropOffset))
            shackle.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.11 + dropOffset),
                             control1: CGPoint(x: w * 0.29, y: h * 0.22 + dropOffset),
                             control2: CGPoint(x: w * 0.37, y: h * 0.11 + dropOffset))
            shackle.addCurve(to: CGPoint(x: w * 0.71, y: h * 0.43 + dropOffset),
                             control1: CGPoint(x: w * 0.64, y: h * 0.11 + dropOffset),
                             control2: CGPoint(x: w * 0.72, y: h * 0.22 + dropOffset))
            ctx.stroke(shackle.trimmedPath(from: 0, to: min(1, p * 1.35)), with: .color(color), style: stroke)

            var body = Path()
            body.move(to: CGPoint(x: w * 0.19, y: h * 0.46))
            body.addQuadCurve(to: CGPoint(x: w * 0.81, y: h * 0.45), control: CGPoint(x: w * 0.50, y: h * 0.43))
            body.addQuadCurve(to: CGPoint(x: w * 0.83, y: h * 0.88), control: CGPoint(x: w * 0.85, y: h * 0.68))
            body.addQuadCurve(to: CGPoint(x: w * 0.18, y: h * 0.89), control: CGPoint(x: w * 0.50, y: h * 0.92))
            body.addQuadCurve(to: CGPoint(x: w * 0.19, y: h * 0.46), control: CGPoint(x: w * 0.16, y: h * 0.68))
            ctx.stroke(body.trimmedPath(from: 0, to: max(0, min(1, (p - 0.12) / 0.75))), with: .color(color), style: stroke)

            var keyhole = Path()
            keyhole.addArc(center: CGPoint(x: w * 0.50, y: h * 0.62), radius: w * 0.085, startAngle: .degrees(125), endAngle: .degrees(55), clockwise: false)
            keyhole.addLine(to: CGPoint(x: w * 0.56, y: h * 0.77))
            keyhole.addLine(to: CGPoint(x: w * 0.44, y: h * 0.77))
            keyhole.closeSubpath()
            ctx.stroke(keyhole.trimmedPath(from: 0, to: max(0, min(1, (p - 0.48) / 0.52))),
                       with: .color(color),
                       style: StrokeStyle(lineWidth: max(1.0, w * 0.068), lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

public struct KraftToggle: View {
    @Binding public var isOn: Bool
    public let activeColor: Color

    public init(isOn: Binding<Bool>, activeColor: Color) {
        self._isOn = isOn
        self.activeColor = activeColor
    }

    public var body: some View {
        Button {
            withAnimation(.spring(duration: 0.24, bounce: 0.18)) { isOn.toggle() }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? activeColor : Color.black.opacity(0.16))
                    .frame(width: 42, height: 24)
                Circle()
                    .fill(Color(red: 0.988, green: 0.984, blue: 0.973))
                    .frame(width: 20, height: 20)
                    .shadow(color: Color.black.opacity(0.16), radius: 1.5, y: 0.8)
                    .padding(2)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? L("已开启", "On") : L("已关闭", "Off"))
    }
}

public struct RouteLiquidEdge: View {
    public let direction: Double
    public init(direction: Double) { self.direction = direction }

    public var body: some View {
        ZStack {
            Circle().strokeBorder(
                AngularGradient(
                    colors: [.white.opacity(0.86), .clear, .black.opacity(0.16),
                             .white.opacity(0.92), .clear, .black.opacity(0.12), .white.opacity(0.86)],
                    center: .center
                ),
                lineWidth: 0.85
            )
            Circle().inset(by: 1.1).strokeBorder(
                AngularGradient(
                    colors: [.black.opacity(0.21), .clear, .white.opacity(0.10),
                             .white.opacity(0.39), .clear, .black.opacity(0.06), .black.opacity(0.21)],
                    center: .center
                ),
                lineWidth: 1.15
            )
            .blur(radius: 0.55)
        }
        .rotationEffect(.radians(direction))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public struct DailyUsageChart: View {
    public struct Day: Identifiable, Sendable {
        public let date: Date
        public let value: Double?
        public let label: String
        public var id: Date { date }

        public init(date: Date, value: Double?, label: String) {
            self.date = date
            self.value = value
            self.label = label
        }
    }

    public struct VisualStyle: Sendable {
        public let axisFont: Font
        public let labelColor: Color
        public let gridColor: Color
        public let ruleColor: Color

        public init(axisFont: Font, labelColor: Color, gridColor: Color, ruleColor: Color) {
            self.axisFont = axisFont
            self.labelColor = labelColor
            self.gridColor = gridColor
            self.ruleColor = ruleColor
        }
    }

    public let title: String
    public let days: [Day]
    public let emptyMessage: String
    public let wholeNumbers: Bool
    public let plotHeight: CGFloat
    public var barColor: Color
    public var visualStyle: VisualStyle?
    public var onSelectDetail: ((String?) -> Void)?
    public let axisLabel: (Double) -> String
    @State private var selectedIndex: Double?
    @Environment(\.timeZone) private var timeZone

    public init(
        title: String,
        days: [Day],
        emptyMessage: String,
        wholeNumbers: Bool,
        plotHeight: CGFloat,
        barColor: Color = ThemePalette.default.terracotta,
        visualStyle: VisualStyle? = nil,
        onSelectDetail: ((String?) -> Void)? = nil,
        axisLabel: @escaping (Double) -> String
    ) {
        self.title = title
        self.days = days
        self.emptyMessage = emptyMessage
        self.wholeNumbers = wholeNumbers
        self.plotHeight = plotHeight
        self.barColor = barColor
        self.visualStyle = visualStyle
        self.onSelectDetail = onSelectDetail
        self.axisLabel = axisLabel
    }

    private var selectedDay: Int? {
        guard let selectedIndex else { return nil }
        let idx = Int(selectedIndex.rounded())
        return days.indices.contains(idx) ? idx : nil
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if days.contains(where: { $0.value != nil }) {
                chart
                if onSelectDetail == nil, let selectedDay {
                    let day = days[selectedDay]
                    Text("\(dateLabel(day.date)) · \(day.label)")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                }
            } else {
                Text(emptyMessage)
                    .font(FontPalette.sans(size: 12))
                    .foregroundStyle(visualStyle?.labelColor ?? .secondary)
                    .frame(minHeight: min(80, plotHeight), alignment: .center)
            }
        }
        .onChange(of: days.map(\.id)) { _, _ in
            selectedIndex = nil
            onSelectDetail?(nil)
        }
        .onChange(of: selectedDay) { _, idx in
            guard let onSelectDetail else { return }
            if let idx, days.indices.contains(idx) {
                let day = days[idx]
                onSelectDetail("\(dateLabel(day.date)) · \(day.label)")
            } else {
                onSelectDetail(nil)
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                if let value = day.value {
                    BarMark(
                        x: .value(L("日期", "Date"), Double(index)),
                        y: .value(title, value),
                        width: .fixed(days.count <= 7 ? 26 : 9)
                    )
                    .foregroundStyle(barColor.opacity(selectedDay == nil || selectedDay == index ? 1 : 0.42))
                    .cornerRadius(3, style: .continuous)
                    .accessibilityLabel(dateLabel(day.date))
                    .accessibilityValue(day.label)
                }
            }
            if let selectedDay {
                RuleMark(x: .value(L("所选日期", "Selected date"), Double(selectedDay)))
                    .foregroundStyle(visualStyle?.ruleColor ?? .white.opacity(0.48))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: -0.5...(Double(days.count) - 0.5))
        .chartXSelection(value: $selectedIndex)
        .chartXAxis {
            AxisMarks(values: Array(Set([0, days.count / 2, days.count - 1])).sorted().map(Double.init)) { tick in
                if let index = tick.as(Double.self), days.indices.contains(Int(index)) {
                    AxisValueLabel(anchor: index == Double(days.count - 1) ? .topTrailing : .top) {
                        let label = Text(dateLabel(days[Int(index)].date, compact: true))
                            .foregroundStyle(visualStyle?.labelColor ?? .white.opacity(0.85))
                            .fixedSize()
                        if let font = visualStyle?.axisFont { label.font(font) } else { label }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { tick in
                if let value = tick.as(Double.self), !wholeNumbers || value.rounded() == value {
                    AxisGridLine().foregroundStyle(visualStyle?.gridColor ?? .white.opacity(0.16))
                    AxisValueLabel {
                        let label = Text(axisLabel(value)).foregroundStyle(visualStyle?.labelColor ?? .white.opacity(0.85))
                        if let font = visualStyle?.axisFont { label.font(font) } else { label }
                    }
                }
            }
        }
        .frame(height: plotHeight)
        .accessibilityLabel(title)
    }

    private func dateLabel(_ date: Date, compact: Bool = false) -> String {
        var style = Date.FormatStyle.dateTime.month(compact ? .twoDigits : .defaultDigits).day()
            .locale(Locale(identifier: compact || AppLanguage.shared.english ? "en_US" : "zh_CN"))
        style.timeZone = timeZone
        return date.formatted(style)
    }
}

public struct RightClickMonitorModifier: ViewModifier {
    public let action: () -> Void
    @State private var hovering = false
    @State private var monitor: Any?

    public init(action: @escaping () -> Void) { self.action = action }

    public func body(content: Content) -> some View {
        content
            .onHover { isInside in
                hovering = isInside
                if isInside && monitor == nil {
                    monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
                        guard hovering, NSApp.isActive, let win = event.window, win.isVisible else { return event }
                        DispatchQueue.main.async { action() }
                        return nil
                    }
                } else if !isInside, let existing = monitor {
                    NSEvent.removeMonitor(existing)
                    monitor = nil
                }
            }
            .onDisappear {
                if let existing = monitor {
                    NSEvent.removeMonitor(existing)
                    monitor = nil
                }
            }
    }
}

public extension View {
    func rightClickAction(_ action: @escaping () -> Void) -> some View {
        modifier(RightClickMonitorModifier(action: action))
    }
}
