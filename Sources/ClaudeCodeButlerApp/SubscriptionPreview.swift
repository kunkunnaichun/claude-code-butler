import ButlerDesignSystem
import ButlerCore
import SwiftUI

/// A standalone illustration. No account, credential, or launch dependencies.
struct SubscriptionPreview: View {
    enum Plan: String, CaseIterable {
        case pro = "Pro", max = "Max", team = "Team", enterprise = "Enterprise", unknown = "未知"
    }

    enum Scenario: String, CaseIterable {
        case normal = "正常使用", near = "接近上限", full = "窗口已用完"
        var percentages: (Int, Int) {
            switch self {
            case .normal: (36, 52)
            case .near: (84, 93)
            case .full: (100, 72)
            }
        }
    }
    var mode: QuotaDisplay = .remaining
    @State var scenario: Scenario = .normal
    @Environment(\.dismiss) private var dismiss
    @State var plan: Plan = .pro
    @Environment(\.panelAppearance) private var style
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = DetailPalette(style, systemScheme)
        let scheme: ColorScheme = style == .classic ? .dark : palette.scheme
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Text(L("订阅预览", "Subscription preview")).font(.title3.weight(.semibold))
                Text(L("模拟数据", "Sample data")).font(.callout).foregroundStyle(.secondary)
                    .help(L("预览不会更改账户或消耗额度", "Previewing does not change your account or use quota"))
                Spacer()
                Button(L("完成", "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker(L("示例套餐", "Sample plan"), selection: $plan) {
                ForEach(Plan.allCases, id: \.self) { item in Text(localizedTitle(item.rawValue)).tag(item) }
            }.labelsHidden().pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(plan == .unknown ? L("未知套餐", "Unknown plan") : "Claude " + plan.rawValue)
                        .font(FontPalette.serif(size: 23, display: true, medium: true))
                    Spacer()
                    if plan != .unknown {
                        Picker(L("用量示例", "Usage example"), selection: $scenario) {
                            ForEach(Scenario.allCases, id: \.self) { item in Text(localizedTitle(item.rawValue)).tag(item) }
                        }.labelsHidden().pickerStyle(.menu).fixedSize().controlSize(.small)
                    }
                }
                Divider()
                ZStack {
                    VStack(spacing: 18) {
                        meter(L("5 小时窗口", "5-hour window"), percent: scenario.percentages.0, reset: L("2 小时 18 分钟后重置", "Resets in 2h 18m"))
                        meter(L("本周全部模型", "Weekly · All models"), percent: scenario.percentages.1, reset: L("周五 09:00 重置", "Resets Fri 09:00"))
                    }.opacity(plan == .unknown ? 0 : 1).accessibilityHidden(plan == .unknown)
                    if plan == .unknown {
                        Text(L("暂无额度信息", "Quota unavailable")).foregroundStyle(.secondary)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: scenario)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: plan)
            }
            .padding(18)
            .background(palette.card, in: RoundedRectangle(cornerRadius: palette.radius))
        }
        .padding(22).frame(width: 490).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(palette.ink).tint(palette.accent)
        .background(palette.canvas).presentationBackground(palette.canvas)
        .environment(\.colorScheme, scheme)
        .preferredColorScheme(scheme)
    }

    private func meter(_ name: String, percent: Int, reset: String) -> some View {
        QuotaMeter(name: name, used: percent, reset: reset, mode: mode)
    }
}
