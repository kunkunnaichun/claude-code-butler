import ButlerCore
import SwiftUI

enum LayoutPreset: CaseIterable {
    case standard, focus, overview

    var title: String {
        switch self {
        case .standard: L("默认", "Default")
        case .focus: L("专注", "Focus")
        case .overview: L("总览", "Overview")
        }
    }

    func items(desktop: Bool) -> [PanelBlock] {
        switch (self, desktop) {
        case (.standard, false): DashboardLayout().terminal
        case (.standard, true): DashboardLayout().desktop
        case (.focus, false): [.routes, .sessions]
        case (.focus, true): [.controls]
        case (.overview, false): [.usage, .quota, .models, .sessions, .routes]
        case (.overview, true): [.quota, .controls, .routes]
        }
    }
}

struct LayoutInspector: View {
    @Binding var layout: DashboardLayout
    let desktop: Bool
    let quotaEnabled: Bool
    @State private var target: PanelBlock?
    @State private var lastOrder: [PanelBlock] = []

    private var visible: [PanelBlock] { desktop ? layout.desktop : layout.terminal }
    // Keep a card under the pointer when its switch is flipped.
    private var order: [PanelBlock] {
        let all = LayoutPreset.standard.items(desktop: desktop)
        if Set(lastOrder) == Set(all) && lastOrder.filter(visible.contains) == visible { return lastOrder }
        return visible + all.filter { !visible.contains($0) }
    }

    private func update(_ blocks: [PanelBlock], preset: Bool = false) {
        var next = layout
        if desktop { next.desktop = blocks } else {
            next.terminal = blocks
            if preset { next.paired = true }
        }
        if (try? next.validate()) != nil { layout = next }
    }

    private func move(_ block: PanelBlock, to destination: Int) {
        var list = order
        guard let from = list.firstIndex(of: block), list.indices.contains(destination), from != destination else { return }
        list.remove(at: from)
        list.insert(block, at: destination)
        lastOrder = list
        update(list.filter(visible.contains))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(desktop ? L("桌面布局", "Desktop layout") : L("终端布局", "Terminal layout")).font(.headline)
            HStack(spacing: 6) {
                ForEach(LayoutPreset.allCases, id: \.self) { preset in
                    let blocks = preset.items(desktop: desktop)
                    let active = blocks == visible && (desktop || layout.paired || preset == .focus)
                    Button { update(blocks, preset: true) } label: {
                        VStack(spacing: 5) {
                            VStack(spacing: 3) {
                                ForEach(blocks, id: \.self) { block in
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Color.accentColor.opacity(block == .usage || block == .controls ? 0.83 : 0.32))
                                        .frame(height: block == .quota ? 2 : block == .routes ? 7 : 4)
                                }
                            }.frame(width: 35, height: 34)
                            Text(preset.title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? Color.accentColor : .clear, lineWidth: 1.5))
                    }.buttonStyle(.plain)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(L("卡片顺序", "Cards")).font(.headline)
                Spacer()
                Text(L("拖动排序", "Drag to reorder")).font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(order, id: \.self) { block in
                    if block != order.first { Divider().padding(.leading, 32) }
                    row(block)
                }
            }.background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            if !quotaEnabled && visible.contains(.quota) {
                Text(L("额度已在「通用」中关闭。", "Quota is turned off in General."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !desktop && visible.contains(.models) && visible.contains(.sessions) {
                Toggle(L("模型与会话并排", "Pair models & sessions"), isOn: Binding(
                    get: { layout.paired && layout.rows(showQuota: quotaEnabled).contains { $0.second != nil } },
                    set: { pair in
                        var next = layout
                        if pair {
                            next.terminal.removeAll { $0 == .sessions }
                            if let index = next.terminal.firstIndex(of: .models) { next.terminal.insert(.sessions, at: index + 1) }
                        }
                        next.paired = pair
                        layout = next
                    })).controlSize(.small)
            }
            HStack {
                Text(L("间距", "Spacing"))
                Slider(value: Binding(get: { Double(layout.gap) }, set: { layout.gap = Int($0.rounded()) }), in: 4...16)
                Text("\(layout.gap) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(L("间距同时影响终端和桌面。", "Spacing applies to both dashboards."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ block: PanelBlock) -> some View {
        let index = order.firstIndex(of: block) ?? 0
        let shown = visible.contains(block)
        let locked = block == .controls || (shown && !desktop && block != .quota && visible.filter { $0 != .quota }.count == 1)
        let muted = !shown || (block == .quota && !quotaEnabled)
        return HStack(spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "line.3.horizontal").font(.caption).foregroundStyle(.secondary)
                Text(block.title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .opacity(muted ? 0.58 : 1)
            .draggable("butler-card-" + block.rawValue)
            .focusable()
            .onMoveCommand { direction in
                if direction == .up { move(block, to: index - 1) }
                if direction == .down { move(block, to: index + 1) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: Text(L("上移", "Move up"))) { move(block, to: index - 1) }
            .accessibilityAction(named: Text(L("下移", "Move down"))) { move(block, to: index + 1) }
            .help(L("拖动或用上下键排序", "Drag or use the up and down keys to reorder"))
            if locked {
                Text(L("必选", "Required")).font(.caption).foregroundStyle(.secondary)
            } else {
                Toggle(block.title, isOn: Binding(get: { shown }, set: { on in
                    lastOrder = order
                    update(lastOrder.filter { $0 == block ? on : visible.contains($0) })
                }))
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
        }
        .font(.callout)
        .padding(.horizontal, 10).frame(height: 32)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(target == block ? Color.accentColor : .clear)
            .allowsHitTesting(false))
        .dropDestination(for: String.self) { values, _ in
            guard let source = order.first(where: { "butler-card-" + $0.rawValue == values.first }) else { return false }
            move(source, to: index)
            return true
        } isTargeted: { over in target = over ? block : nil }
    }
}
