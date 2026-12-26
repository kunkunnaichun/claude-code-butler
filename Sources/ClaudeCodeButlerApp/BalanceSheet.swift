import SwiftUI
import ButlerCore
import ButlerDesignSystem

struct BalanceSheet: View {
    let owner: ButlerViewModel
    let route: RouteEntry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.panelAppearance) private var style
    @Environment(\.colorScheme) private var scheme
    @State private var draft: BalanceConfig
    @State private var task: Task<Void, Never>?
    @State private var issue: BalanceIssue?
    @State private var pendingInterval: Int?

    init(owner: ButlerViewModel, route: RouteEntry) {
        self.owner = owner
        self.route = route
        _draft = State(initialValue: owner.preferences.balanceConfigs[route.id] ?? .suggested(route.baseURL))
    }

    private func check(_ config: BalanceConfig) {
        guard task == nil, !owner.balanceBusy.contains(route.id) else { return }
        issue = nil
        pendingInterval = config.interval
        task = Task {
            defer { task = nil; pendingInterval = nil }
            do {
                try await owner.queryBalance(route, config: config)
                draft = owner.preferences.balanceConfigs[route.id] ?? config
            } catch {
                if !Task.isCancelled { issue = error as? BalanceIssue ?? .network }
            }
        }
    }

    var body: some View {
        let busy = task != nil || owner.balanceBusy.contains(route.id)
        let colors = DetailPalette(style, scheme)
        let controlScheme: ColorScheme = style == .classic ? .dark : colors.scheme
        let preset = BalanceConfig.suggested(route.baseURL)
        let last = owner.balances[route.id]
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(route.name).font(.headline).lineLimit(1)
                    Text(route.host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Menu {
                    Picker(L("查询方式", "Method"), selection: $draft.provider) {
                        Text(preset.provider.title).tag(preset.provider)
                        Text(L("自定义", "Custom")).tag(BalanceConfig.Provider.custom)
                    }
                    if owner.preferences.balanceConfigs[route.id] != nil {
                        Divider()
                        Button(L("清除查询设置与提醒", "Clear settings and alert"), role: .destructive) {
                            do { try owner.clearBalance(route.id); draft = preset; issue = nil }
                            catch { issue = .save }
                        }
                    }
                } label: {
                    Text(draft.provider == .gateway ? draft.gateway?.rawValue ?? preset.provider.title : draft.provider.title)
                }
                .fixedSize().controlSize(.small).disabled(busy)
                .help(L("查询方式与设置", "Balance method and settings"))
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(last?.label ?? "—")
                    .font(FontPalette.serif(size: 32, display: true, medium: true))
                    .monospacedDigit().minimumScaleFactor(0.7)
                    .accessibilityLabel(L("线路余额", "Route balance") + " " + (last?.label ?? "—"))
                Spacer(minLength: 0)
                if busy {
                    ProgressView().controlSize(.small)
                } else if let last {
                    Text(last.checked.formatted(.dateTimeStyle(date: Calendar.current.isDateInToday(last.checked) ? .omitted : .abbreviated, time: .shortened)))
                        .font(.caption).foregroundStyle(.secondary).fixedSize()
                        .help(last.summary)
                }
            }
            Divider()
            Group {
                if draft.provider == .custom {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        GridRow {
                            Text(L("接口路径", "Endpoint"))
                            TextField("/api/balance", text: $draft.path)
                        }
                        GridRow {
                            Text(L("余额字段", "JSON field"))
                            TextField("data.balance", text: $draft.field)
                        }
                        GridRow {
                            Text(L("单位", "Unit"))
                            Picker("", selection: $draft.currency) {
                                ForEach(["USD","CNY","EUR","credits"], id: \.self) { Text($0 == "credits" ? L("点数", "Credits") : $0).tag($0) }
                            }.labelsHidden()
                        }
                        GridRow {
                            Text(L("认证方式", "Authentication"))
                            Picker("", selection: $draft.auth) {
                                Text("Bearer").tag(BalanceConfig.Auth.bearer)
                                Text("x-api-key").tag(BalanceConfig.Auth.apiKey)
                            }.labelsHidden()
                        }
                    }.textFieldStyle(.roundedBorder)
                }
            }.disabled(busy)
            HStack {
                Label(L("自动刷新", "Auto-refresh"), systemImage: "arrow.clockwise")
                Spacer()
                Picker(L("自动查询", "Auto-check"), selection: Binding(get: {
                    pendingInterval ?? owner.preferences.balanceConfigs[route.id]?.interval ?? 0
                }, set: { minutes in
                    if minutes == 0 {
                        do {
                            try owner.disableAutoBalance(route.id)
                            draft.refreshMinutes = nil
                            draft.refreshOrigin = nil
                            issue = nil
                        } catch { issue = .save }
                    } else {
                        var updated = draft
                        updated.refreshMinutes = minutes
                        check(updated)
                    }
                })) {
                    Text(L("关闭", "Off")).tag(0)
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Text(L("\(minutes) 分钟", "\(minutes) min")).tag(minutes)
                    }
                }.labelsHidden().pickerStyle(.menu).fixedSize().controlSize(.small).disabled(task != nil || !owner.dashboardReady || (busy && draft.interval == 0))
                    .help(L("立即查询，成功后按此间隔刷新", "Check now and repeat after success"))
            }
            if owner.balances[route.id] != nil || owner.preferences.balanceAlerts[route.id] != nil {
                BalanceAlertRow(owner: owner, route: route, amounts: owner.balances[route.id]?.amounts ?? [])
                    .disabled(busy)
            }
            if let issue = issue ?? owner.balanceFailures[route.id] {
                Text(issue.errorDescription ?? "").foregroundStyle(controlScheme == .dark ? Color.orange : colors.danger).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(L("关闭", "Close")) { task?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button(last == nil ? L("查询余额", "Check balance") : L("刷新", "Refresh")) {
                    check(draft)
                }.keyboardShortcut(.defaultAction).disabled(busy || !owner.dashboardReady)
            }
        }
        .onChange(of: draft) { issue = nil }
        .onAppear {
            if owner.dashboardReady, draft.provider != .custom, owner.balances[route.id] == nil,
               !owner.manualBannedIDs.contains(route.id) { check(draft) }
        }
        .onDisappear { task?.cancel() }
        .padding(22).frame(width: 420).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(colors.ink).tint(colors.accent).background(colors.canvas)
        .environment(\.colorScheme, controlScheme)
    }
}
