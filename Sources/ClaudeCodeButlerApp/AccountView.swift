import SwiftUI
import ButlerCore
import ButlerDesignSystem

struct AccountView: View {
    let owner: ButlerViewModel
    let navigation: WorkspaceNavigation
    private var account: AccountState { owner.account }
    @Environment(\.previewDesktopHome) private var previewHome
    @Environment(\.colorScheme) private var systemScheme
    @State private var preview = false
    @State private var rates = false

    var body: some View {
        Group {
            LocalActivity(usage: owner.claudeUsage, loaded: owner.usageReadFinished, pricing: owner.preferences.pricing) {
                rates = true
            }
            .sheet(isPresented: $rates) { UsagePricingSheet(owner: owner) }
            if let snapshot = account.snapshot {
                Section(L("账户", "Accounts")) {
                    accountRow("terminal", "Claude Code", defaultDescription(snapshot)) {
                        Button(L("选择线路", "Select route")) { navigation.page = .session }
                    }
                    accountRow("person.crop.circle", L("Claude 官方", "Claude account"), officialDescription(snapshot.official)) {
                        Button(L("订阅预览", "Preview plan")) { preview = true }
                        OfficialAction(owner: owner)
                    }
                    accountRow("macwindow", "Claude Desktop", snapshot.desktop) {
                        if let url = ClaudeDesktop.path {
                            Button(L("打开桌面端", "Open Desktop")) { NSWorkspace.shared.open(url) }
                        }
                    }
                }
                if let message = account.message { Text(message).foregroundStyle(.secondary) }
                HStack {
                    if let updated = account.updated {
                        Text(L("更新于 ", "Updated ") + updated.formatted(.dateTimeStyle(date: .omitted, time: .shortened)))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link(L("管理官方账户 ↗", "Manage account ↗"), destination: URL(string: "https://claude.ai/settings/account")!)
                }.font(.callout)
            } else {
                HStack {
                    ProgressView(L("正在读取认证状态…", "Checking sign-in…")).controlSize(.small)
                    Spacer()
                    Button(L("订阅预览", "Preview plan")) { preview = true }
                }
            }
        }
        .sheet(isPresented: $preview) {
            SubscriptionPreview(mode: owner.preferences.quotaDisplay)
                .panelTheme(owner.preferences.panelAppearance, system: systemScheme)
        }
        .task { if previewHome == nil { await owner.refreshAccountPage() } }
    }

    private func defaultDescription(_ snapshot: AccountSnapshot) -> String {
        guard let host = snapshot.gatewayHost else { return L("默认配置 · ", "Default · ") + snapshot.configured.title }
        let matches = owner.routes.filter { $0.host.lowercased() == host }
        return L("第三方网关 · ", "Gateway · ") + (matches.count == 1 ? matches[0].name : host) + " · " + snapshot.configured.title
    }

    private func officialDescription(_ identity: CLIIdentity) -> String {
        if case let .subscription(plan?, email?) = identity { return "Claude " + plan + " · " + email }
        return identity.title
    }

    private func accountRow<Content: View>(_ symbol: String, _ title: String, _ detail: String,
                                           @ViewBuilder actions: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                .frame(width: 22).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).font(.callout)
                    .lineLimit(2).truncationMode(.middle).help(detail)
            }
            Spacer(minLength: 2)
            HStack(spacing: 8) { actions() }.fixedSize()
        }
    }
}

extension ButlerViewModel {
    func refreshAccountPage() async {
        guard !account.busy else { return }
        async let activity: Void = refreshUsage()
        await account.refresh()
        await activity
    }
}

private struct LocalActivity: View {
    let usage: ClaudeUsageSnapshot?
    let loaded: Bool
    let pricing: UsagePricing
    let edit: () -> Void
    @State private var hoveredDay: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let days = Array((usage?.days ?? []).suffix(14))
        let peak = days.map { $0.totals.calls }.max() ?? 0
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("今日用量 · 全部线路", "Today · All routes")).font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 24) {
                    metric(L("调用", "Calls"), loaded ? (usage?.today.calls ?? 0).formatted() : "—")
                    metric(L("Token", "Tokens"), loaded ? compactCount(usage?.today.tokens ?? 0) : "—")
                    Button(action: edit) {
                        let today = Array(days.suffix(1))
                        metric(L("预估费用 ↗", "Est. cost ↗"), pricing.estimate(today).map(pricing.money) ?? "—")
                    }.buttonStyle(.plain).help(L("价格管理", "Pricing"))
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 12) {
                if let day = days.first(where: { $0.date == hoveredDay }) {
                    Text(day.date.formatted(.dateTimeStyle(date: .abbreviated, time: .omitted)) + L(" · \(day.totals.calls) 次", " · \(day.totals.calls) calls"))
                        .monospacedDigit().font(.callout)
                } else {
                    Text(L("近 14 天调用", "Calls · 14 days")).font(.callout).foregroundStyle(.secondary)
                }
                if peak > 0 {
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(days) { day in
                            let selected = (hoveredDay ?? days.last?.date) == day.date
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(selected ? Color.accentColor : Color.primary.opacity(day.totals.calls > 0 ? 0.46 : 0.12))
                                .frame(width: 8, height: max(2, 46 * CGFloat(day.totals.calls) / CGFloat(peak)))
                                .frame(width: 13)
                                .accessibilityLabel(day.date.formatted(.dateTimeStyle(date: .abbreviated, time: .omitted)) + L(" · \(day.totals.calls) 次", " · \(day.totals.calls) calls"))
                        }
                    }
                    .frame(height: 46, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point):
                            let index = min(days.count - 1, max(0, Int(point.x / 13)))
                            if hoveredDay != days[index].date { hoveredDay = days[index].date }
                        case .ended: hoveredDay = nil
                        }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hoveredDay)
                } else {
                    Text(loaded ? L("暂无记录", "No history") : L("正在读取…", "Loading…"))
                        .foregroundStyle(.secondary).frame(height: 46)
                }
            }.frame(width: 182, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4).padding(.vertical, 9)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(FontPalette.serif(size: 26, display: true, medium: true))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct OfficialAction: View {
    let owner: ButlerViewModel
    @State private var confirming = false
    private var account: AccountState { owner.account }
    private var login: Bool { account.snapshot?.official == .signedOut }

    var body: some View {
        if login || account.snapshot?.official.canStart == true {
            Button(login ? L("登录…", "Sign in…") : L("启动会话…", "Start session…")) { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(account.busy || owner.isOpeningRoute)
                .alert(login ? L("在终端登录 Claude？", "Sign in via Terminal?") : L("启动独立官方会话？", "Start a separate official session?"), isPresented: $confirming) {
                    Button(L("取消", "Cancel"), role: .cancel) {}
                    Button(login ? L("继续登录", "Continue") : L("启动会话", "Start session")) {
                        let action: OfficialCLI.Action = login ? .login : .session
                        Task { await account.start(action, adapter: owner.terminalAdapter) }
                    }
                } message: {
                    Text(login ? L("终端会引导你进行官方授权。登录会更新默认 Claude Code 账户，第三方线路配置保持不变。", "Terminal will guide you through authorization. This updates the default Claude Code account and keeps your third-party routes.") :
                        L("仅新终端使用官方账户和默认模型，跳过用户、项目和本地设置。当前终端和桌面端均不会重启。", "Only the new terminal uses the official account and default model. User, project and local settings are skipped. Existing sessions and Desktop stay open."))
                }
        }
    }
}
