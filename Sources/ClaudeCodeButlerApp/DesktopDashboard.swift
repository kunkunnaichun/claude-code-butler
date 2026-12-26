import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI

@MainActor
enum ClaudeDesktop {
    static let id = "com.anthropic.claudefordesktop"
    static var path: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    static var instances: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
    }
    static func open() async throws {
        guard let path else { throw DesktopIssue(L("请先安装 Claude Desktop", "Install Claude Desktop first")) }
        _ = try await NSWorkspace.shared.openApplication(at: path, configuration: .init())
    }

    static func apply(_ action: DesktopAction) async throws {
        let restore: Bool
        if case .restore = action { restore = true } else { restore = false }
        guard path != nil || restore else { throw DesktopIssue(L("请先安装 Claude Desktop", "Install Claude Desktop first")) }
        for key in ["deploymentMode", "inferenceProvider", "inferenceGatewayBaseUrl", "enterpriseConfig"] {
            if CFPreferencesAppValueIsForced(key as CFString, id as CFString) {
                throw DesktopIssue(L("配置由组织管理，请联系管理员", "Managed by your organization. Contact your administrator."))
            }
        }
        let running = instances
        for app in running where !app.terminate() { throw DesktopIssue(L("Claude 未退出，未修改配置", "Claude is still running. No changes made.")) }
        for _ in 0..<100 {
            if instances.isEmpty { break }
            try await Task.sleep(for: .milliseconds(150))
        }
        guard instances.isEmpty else { throw DesktopIssue(L("请完成 Claude 中的任务并退出，再重试", "Finish your work and quit Claude, then retry.")) }
        do {
            try DesktopProfiles().apply(action)
        } catch {
            if !running.isEmpty && (error as? DesktopIssue)?.rollbackIncomplete != true { try? await open() }
            throw error
        }
        if path != nil {
            do { try await open() }
            catch { throw DesktopIssue(L("已写入配置，未能打开 Claude，请手动启动或恢复原配置", "Configuration saved. Open Claude manually or restore the previous profile.")) }
        }
    }
}

struct DesktopChoice: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let title: String
    let detail: String?
    let host: String?
    let routeID: String?
    let isDestructive: Bool
    let action: DesktopAction

    static func == (lhs: DesktopChoice, rhs: DesktopChoice) -> Bool { lhs.id == rhs.id }
}

struct DesktopDashboard: View {
    let viewModel: ButlerViewModel
    let onOpenSafeguards: (SafeguardsPayload) -> Void
    var revealControls: () -> Void = {}

    @Environment(\.previewDesktopHome) private var previewHome
    @State private var status: DesktopStatus?
    @State private var desktopURL: URL?
    @State private var isRunning = false
    @State private var notice: String?
    @State private var noticeIsError = false
    @State private var pendingChoice: DesktopChoice?
    @State private var importing = false
    @State private var selectedModel: String?
    @State private var refreshSpin = 0.0
    @State private var pulseRunning = false
    @State private var hoveredAction: DesktopGlassTools.Tool?
    @State private var toolsOpen = true
    @State private var morphBridged = false
    @State private var morphTask: Task<Void, Never>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelPalette) private var theme
    private let peachTint = Color(red: 1, green: 0.72, blue: 0.49)
    @Environment(\.panelAppearance) private var appearance

    private func triggerMorphBridge() {
        morphTask?.cancel()
        guard !reduceMotion, !appearance.usesMacControls else {
            morphBridged = false
            return
        }
        withAnimation(.spring(duration: 0.24, bounce: 0.16)) {
            morphBridged = true
        }
        morphTask = Task {
            try? await Task.sleep(for: .milliseconds(190))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.42, bounce: 0.26)) {
                morphBridged = false
            }
        }
    }

    private func refresh(animated: Bool = false) {
        if let previewHome {
            desktopURL = previewHome.appendingPathComponent("Claude.app")
            status = try? DesktopProfiles(home: previewHome).status()
            return
        }
        desktopURL = ClaudeDesktop.path
        isRunning = !ClaudeDesktop.instances.isEmpty
        if animated && !reduceMotion {
            withAnimation(.spring(duration: 0.48, bounce: 0.22)) {
                refreshSpin += 360
            }
        }
        do { status = try DesktopProfiles().status() }
        catch {
            status = nil
            showNotice(L("读取配置失败：", "Cannot read configuration: ") + error.localizedDescription, isError: true)
        }
    }

    private func showNotice(_ message: String, isError: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            notice = message
            noticeIsError = isError
        }
    }

    private func stageChoice(_ next: DesktopChoice) {
        notice = nil
        triggerMorphBridge()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.24)) {
            hoveredAction = nil
            pendingChoice = next
        }
    }

    private func dismissChoice() {
        triggerMorphBridge()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.22)) {
            pendingChoice = nil
        }
    }

    private func gateway(_ route: RouteEntry) throws -> DesktopGateway {
        guard !viewModel.manualBannedIDs.contains(route.id) else { throw DesktopIssue(L("线路已暂停", "Route paused")) }
        guard let resolved = viewModel.resolvedRoutesByID[route.id] else { throw DesktopIssue(L("请重新校验", "Check again")) }
        let models = route.supportedModels.isEmpty ? [route.model] + route.models : route.supportedModels
        let preferred = route.model
        let ordered = models.filter { $0 == preferred } + models.filter { $0 != preferred }
        return try DesktopGateway(resolved.credentials, models: ordered.filter { route.modelErrors[$0] == nil })
    }

    private func orderedModels(from raw: [String]) -> [String] {
        let familyOrder: [String: Int] = ["opus": 0, "sonnet": 1, "fable": 2, "haiku": 3, "custom": 4]
        let bareAliases: Set<String> = ["opus", "sonnet", "fable", "haiku", "default", "auto"]
        let filtered = Set(raw.filter { !bareAliases.contains(ModelCatalog.strippingContextSuffix($0).lowercased()) })
        return filtered.sorted { lhs, rhs in
            let lf = familyOrder[ModelCatalog.inferredFamily(for: lhs)] ?? 9
            let rf = familyOrder[ModelCatalog.inferredFamily(for: rhs)] ?? 9
            if lf != rf { return lf < rf }
            return ModelCatalog.isNewerModel(lhs, than: rhs)
        }
    }

    var body: some View {
        let available = orderedModels(from: viewModel.routes.flatMap { (try? gateway($0).models) ?? [] })
        let chosen = selectedModel.flatMap { available.contains($0) ? $0 : nil }
        let following = viewModel.routes.first { $0.id == status?.routeID }
            .flatMap { try? gateway($0).models.first }
        let modelTitle = (chosen ?? following).map { ModelCatalog.formatDisplayName($0) } ?? L("跟随线路", "Route default")
        let usableCount = viewModel.routes.filter { (try? connection($0, chosen)) != nil }.count
        let banMap = viewModel.activeBanMap()
        let activeInfo = notice ?? viewModel.desktopMessage
        let activeIsError = notice != nil ? noticeIsError : viewModel.desktopFailed
        let installed = desktopURL != nil
        let needsRepair = status?.needsRepair == true

        let routesCard = VStack(alignment: .leading, spacing: 8) {
            RoutesToolbar(viewModel: viewModel, isImporting: $importing) {
                Menu {
                    Button { selectedModel = nil } label: {
                        if chosen == nil { Label(L("跟随线路", "Route default"), systemImage: "checkmark") }
                        else { Text(L("跟随线路", "Route default")) }
                    }
                    if !available.isEmpty {
                        Divider()
                        ForEach(available, id: \.self) { model in
                            Button { selectedModel = model } label: {
                                let label = ModelCatalog.formatDisplayName(model)
                                if model == chosen { Label(label, systemImage: "checkmark") }
                                else { Text(label) }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4.5) {
                        Text(modelTitle)
                            .font(FontPalette.serif(size: 12.5, display: false, medium: true))
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)
                        Spacer(minLength: 3)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .foregroundStyle(theme.primaryText)
                    .shadow(color: .black.opacity(theme.macControls ? 0 : 0.40), radius: 1.4, y: 0.5)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .frame(width: 152)
                }
                .menuStyle(.button).menuIndicator(.hidden)
                .modifier(RouteToolbarButton())
                .elasticPull()
                .help(chosen == nil ? L("跟随线路 · ", "Route default · ") + modelTitle : L("选择桌面默认模型", "Choose Desktop model"))
            } check: {
                RouteCheckButton(viewModel: viewModel, usableCount: usableCount)
                    .rightClickAction {
                        onOpenSafeguards(SafeguardsPayload(
                            routes: viewModel.routes,
                            removed: viewModel.removed,
                            activeBans: banMap,
                            selectedModelLabel: chosen.map { ModelCatalog.formatDisplayName($0) } ?? L("跟随线路", "Route default"),
                            enable1M: false
                        ))
                    }
                    .help(L("左键刷新校验 · 右键展开风控报告", "Click to check routes. Right-click for the safety report."))
            }
            if viewModel.routes.isEmpty {
                if !importing {
                    HStack(spacing: 8) {
                        if !viewModel.fetchedRoutes || viewModel.verifyingRoutes {
                            ProgressView().controlSize(.small)
                            Text(L("正在校验线路…", "Checking routes…")).foregroundStyle(theme.secondaryText)
                        } else {
                            Text(installed ? L("点击 ＋ 导入线路，或使用官方登录。", "Click + to import or sign in.") : L("点击 ＋ 导入线路，安装 Claude 后即可使用。", "Click + to import. Install Claude to use routes."))
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .shadow(color: .black.opacity(theme.macControls ? 0 : 0.55), radius: 1.4, y: 0.5)
                    .padding(.vertical, 4)
                }
            } else {
                RouteGrid {
                    ForEach(viewModel.routes) { route in
                        tile(route, chosen: chosen)
                    }
                }
                if usableCount == 0 {
                    feedbackGlassPill(
                        icon: "exclamationmark.circle.fill", tint: .orange,
                        text: L("当前线路均不可直连桌面端，请点「校验」刷新或切换模型。", "No compatible routes. Check routes or switch models."), dismissible: false
                    )
                }
            }
            if let error = viewModel.routeError {
                Text(error)
                    .font(FontPalette.sans(size: 11.5, medium: true))
                    .shadow(color: .black.opacity(theme.macControls ? 0 : 0.68), radius: 1.5, y: 0.6)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(.black.opacity(theme.macControls ? 0 : 0.23), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .butlerCrystalCard(theme)
        let controlsCard = VStack(alignment: .leading, spacing: 10) {
            desktopCardHeader(installed: installed, needsRepair: needsRepair)
            desktopMorphDock(installed: installed)
            if needsRepair {
                feedbackGlassPill(icon: "exclamationmark.triangle.fill", tint: .orange, text: L("配置需重新应用", "Reapply profile"), dismissible: false)
            }
            if viewModel.switchingDesktop {
                feedbackGlassPill(icon: "arrow.triangle.2.circlepath", tint: theme.terracotta, text: L("正在重启 Claude Desktop…", "Restarting Claude Desktop…"), dismissible: false, spinning: true)
            } else if let info = activeInfo {
                feedbackGlassPill(
                    icon: activeIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
                    tint: activeIsError ? theme.terracotta : .mint,
                    text: info,
                    dismissible: notice != nil
                )
            }
        }
        .butlerCrystalCard(theme, tint: theme.trendTint)
        .id("desktop-controls")

        let layout = viewModel.dashboardTheme?.arrangement ?? DashboardLayout()
        VStack(alignment: .leading, spacing: CGFloat(layout.gap)) {
            if layout.desktop == DashboardLayout().desktop {
                routesCard
                controlsCard
                if viewModel.preferences.showQuota { DashboardQuotaCard(model: viewModel) }
            } else {
                ForEach(layout.desktop, id: \.self) { block in
                    switch block {
                    case .routes: routesCard
                    case .controls: controlsCard
                    case .quota:
                        if viewModel.preferences.showQuota { DashboardQuotaCard(model: viewModel) }
                    default: EmptyView()
                    }
                }
            }
        }
        .onChange(of: pendingChoice?.id) { _, _ in revealControls() }
        .onChange(of: toolsOpen) { _, showing in if showing { revealControls() } }
        .font(FontPalette.sans(size: 12))
        .foregroundStyle(theme.primaryText)
        .disabled(viewModel.switchingDesktop)
        .onAppear {
            refresh()
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    pulseRunning = true
                }
            }
        }
        .onChange(of: selectedModel) { _, _ in
            notice = nil
            pendingChoice = nil
        }
        .onDisappear {
            morphTask?.cancel()
            morphTask = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: viewModel.switchingDesktop) { _, busy in if !busy { refresh() } }
    }

    private func desktopCardHeader(installed: Bool, needsRepair: Bool) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: "macwindow")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.terracotta)
            Text("Claude Desktop")
                .font(FontPalette.serif(size: 14, display: false, medium: true))
                .shadow(color: .black.opacity(theme.macControls ? 0 : 0.62), radius: 1.6, y: 0.7)
                .foregroundStyle(theme.primaryText)

            if installed, let title = status?.title {
                Text(title)
                    .font(FontPalette.sans(size: 11, medium: true))
                    .foregroundStyle(theme.primaryText)
                    .shadow(color: .black.opacity(theme.macControls ? 0 : 0.60), radius: 1.4, y: 0.5)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(.black.opacity(0.14), in: Capsule())
                    .clearLensEdge()
            }

            Spacer(minLength: 4)

            if installed {
                Button {
                    Task {
                        do { try await ClaudeDesktop.open() }
                        catch { showNotice(error.localizedDescription, isError: true) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(needsRepair ? Color.orange : (isRunning ? Color.mint : theme.primaryText))
                            .frame(width: 6, height: 6)
                            .shadow(color: isRunning ? Color.mint.opacity(pulseRunning ? 0.9 : 0.4) : .clear, radius: 4)
                        Text(L("打开 Claude", "Open Claude"))
                            .font(FontPalette.sans(size: 11.5, medium: true))
                    }
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(.black.opacity(appearance.usesMacControls ? 0 : 0.16), in: Capsule())
                }
                .buttonStyle(ButlerGlassActionStyle(highlight: true))
                .elasticPull()
            } else {
                Button {
                    if let url = URL(string: "https://claude.ai/download") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(L("下载 Claude", "Get Claude"))
                            .font(FontPalette.sans(size: 11.5, medium: true))
                    }
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(.black.opacity(appearance.usesMacControls ? 0 : 0.16), in: Capsule())
                }
                .buttonStyle(ButlerGlassActionStyle(highlight: true))
                .elasticPull()
            }
        }
        .frame(minHeight: 28)
    }

    private func desktopMorphDock(installed: Bool) -> some View {
        ZStack(alignment: .top) {
            DesktopGlassTools(installed: installed, readable: status != nil, canRestore: status?.canRestore == true,
                              refreshSpin: refreshSpin, confirming: pendingChoice != nil,
                              open: $toolsOpen, hovered: $hoveredAction) { tool in
                switch tool {
                case .account:
                    stageChoice(DesktopChoice(
                        icon: tool.icon, title: tool.title, detail: L("退出并重启 Claude", "Quit and restart Claude"),
                        host: nil, routeID: nil, isDestructive: false, action: .official
                    ))
                case .restore:
                    stageChoice(DesktopChoice(
                        icon: tool.icon, title: tool.title, detail: L("移除管家凭据并重启", "Remove Butler credentials and restart"),
                        host: nil, routeID: nil, isDestructive: true, action: .restore
                    ))
                case .refresh:
                    notice = nil
                    refresh(animated: true)
                case .more: break
                }
            }

            if let choice = pendingChoice {
                DesktopConfirmation(choice: choice, morphBridged: morphBridged, confirm: {
                    dismissChoice()
                    notice = nil
                    viewModel.applyDesktop(choice.action)
                }, dismissChoice: dismissChoice)
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.95))
                            .animation(.easeOut(duration: 0.17).delay(0.14)),
                        removal: .opacity.animation(.easeOut(duration: 0.09))
                    ))
            }
        }
    }

    private func feedbackGlassPill(
        icon: String,
        tint: Color,
        text: String,
        dismissible: Bool,
        spinning: Bool = false
    ) -> some View {
        HStack(spacing: 7) {
            if spinning {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(text)
                .font(FontPalette.sans(size: 11.5, medium: true))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(text)
            Spacer(minLength: 4)
            if dismissible {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { notice = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 28)
        .shadow(color: .black.opacity(theme.macControls ? 0 : 0.52), radius: 1.4, y: 0.5)
        .background(.black.opacity(theme.macControls ? 0 : 0.13), in: Capsule())
        .panelSurface(.clear.tint(tint.opacity(0.22)), in: .capsule)
    }

    private func connection(_ route: RouteEntry, _ chosen: String?) throws -> DesktopGateway {
        let base = try gateway(route)
        guard let chosen else { return base }
        guard base.models.contains(chosen), let resolved = viewModel.resolvedRoutesByID[route.id] else {
            throw DesktopIssue(L("不支持所选模型", "Unsupported model"))
        }
        return try DesktopGateway(resolved.credentials, models: [chosen] + base.models.filter { $0 != chosen })
    }

    private func tile(_ route: RouteEntry, chosen: String?) -> some View {
        let result = Result { try connection(route, chosen) }
        let current = status?.routeID == route.id
        let staged = pendingChoice?.routeID == route.id
        let highlighted = staged || (current && pendingChoice?.routeID == nil)
        let paused = viewModel.manualBannedIDs.contains(route.id)
        let gateway = try? result.get()
        return Button {
            switch result {
            case .failure(let error):
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { pendingChoice = nil }
                showNotice(route.name + " · " + error.localizedDescription, isError: true)
            case .success(let gateway):
                stageChoice(DesktopChoice(
                    icon: "bolt.horizontal.fill",
                    title: route.name,
                    detail: ModelCatalog.formatDisplayName(gateway.models[0]),
                    host: gateway.url,
                    routeID: route.id,
                    isDestructive: false,
                    action: .route(gateway, id: route.id, name: route.name)
                ))
            }
        } label: {
            HStack(spacing: 8) {
                if current {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(gateway == nil ? theme.warmInk : (appearance.usesMacControls ? theme.primaryText : peachTint))
                }
                Text(route.name)
                    .font(FontPalette.sans(size: appearance == .liquid ? 15 : 13, medium: true))
                    .foregroundStyle(gateway == nil ? theme.warmInk : (appearance == .aqua && highlighted ? .white : theme.primaryText))
                    .lineLimit(1).truncationMode(.middle)
                if gateway == nil {
                    Text(paused ? L("已暂停", "Paused") : L("不兼容", "Incompatible"))
                        .font(FontPalette.sans(size: 12, medium: true))
                        .foregroundStyle(theme.restricted).fixedSize()
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: appearance.routeHeight)
        }
        .buttonStyle(ButlerGlassActionStyle(
            routeTile: true, paused: gateway == nil ? 1 : 0,
            highlight: gateway != nil && highlighted
        ))
        .elasticPull(limit: 10)
        .disabled(viewModel.verifyingRoutes || (gateway != nil && (desktopURL == nil || status == nil)))
        .contextMenu {
            if let gateway {
                Button(L("应用并切换到「\(route.name)」", "Switch to “\(route.name)”")) {
                    stageChoice(DesktopChoice(
                        icon: "bolt.horizontal.fill",
                        title: route.name,
                        detail: ModelCatalog.formatDisplayName(gateway.models[0]),
                        host: gateway.url,
                        routeID: route.id,
                        isDestructive: false,
                        action: .route(gateway, id: route.id, name: route.name)
                    ))
                }
            }
            if let check = route.check {
                Text(check.datedStatus)
            }
            Button(L("查询余额…", "Check balance…")) { viewModel.balanceRoute = route }
            Button(paused ? L("恢复使用", "Resume") : L("暂停此线路", "Pause route")) {
                viewModel.toggleManualBan(for: route)
            }
            if route.source == .managed {
                Divider()
                Button(L("删除自建线路", "Delete route"), role: .destructive) {
                    Task { await viewModel.deleteManagedRoute(id: route.id) }
                }
            }
        }
        .accessibilityAddTraits(current ? .isSelected : [])
        .help([route.name, gateway.map { ModelCatalog.formatDisplayName($0.models[0]) }, route.host]
            .compactMap { $0 }.joined(separator: " · ") + "\n" + route.checkSummary + "\n"
            + viewModel.balanceHelp(route))
    }
}

private struct PreviewHomeKey: EnvironmentKey { static let defaultValue: URL? = nil }

extension EnvironmentValues {
    /// A temporary, empty profile for isolated, noninteractive panel previews.
    var previewDesktopHome: URL? {
        get { self[PreviewHomeKey.self] }
        set { self[PreviewHomeKey.self] = newValue }
    }
}

struct DesktopConfirmation: View {
    let choice: DesktopChoice
    let morphBridged: Bool
    let confirm: () -> Void
    let dismissChoice: () -> Void
    @Environment(\.panelPalette) private var theme
    @Namespace private var dockGlassNS
    private let peachTint = Color(red: 1, green: 0.72, blue: 0.49)

    var body: some View {
        GlassEffectContainer(spacing: 20) {
            HStack(spacing: morphBridged ? 1 : 13) {
                HStack(spacing: 7) {
                    Image(systemName: choice.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(choice.isDestructive ? Color.orange : theme.terracotta)
                    Text(choice.title)
                        .font(FontPalette.sans(size: 12, medium: true))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    if let detail = choice.detail {
                        Text(detail)
                            .font(FontPalette.mono(size: 10.5))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                }
                .shadow(color: .black.opacity(theme.macControls ? 0 : 0.60), radius: 1.4, y: 0.5)
                .padding(.horizontal, 11)
                .frame(height: 31)
                .background(.black.opacity(theme.macControls ? 0 : 0.15), in: Capsule())
                .panelSurface(.clear, in: .capsule)
                .glassEffectID("dock-primary", in: dockGlassNS)
                .glassEffectTransition(.matchedGeometry)
                .help(choice.host ?? choice.title)

                Button(action: confirm) {
                    HStack(spacing: 4.5) {
                        Image(systemName: choice.isDestructive ? "arrow.uturn.backward" : "checkmark")
                            .font(.system(size: 10, weight: .bold))
                        Text(choice.isDestructive ? L("确认恢复", "Restore") : L("应用并重启", "Apply & restart"))
                            .font(FontPalette.sans(size: 12, medium: true))
                    }
                    .foregroundStyle(theme.primaryText)
                    .shadow(color: .black.opacity(theme.macControls ? 0 : 0.60), radius: 1.5, y: 0.5)
                    .padding(.horizontal, 12)
                    .frame(height: 31)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background((choice.isDestructive ? Color.orange : peachTint).opacity(theme.macControls ? 0 : 0.22), in: Capsule())
                .panelSurface(
                    .clear.tint((choice.isDestructive ? Color.orange : peachTint).opacity(0.36)).interactive(),
                    in: .capsule, control: true
                )
                .glassEffectID("dock-secondary", in: dockGlassNS)
                .glassEffectTransition(.matchedGeometry)
                .elasticPull()

                Button {
                    dismissChoice()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .shadow(color: .black.opacity(theme.macControls ? 0 : 0.60), radius: 1.4, y: 0.5)
                        .frame(width: 31, height: 31)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .panelSurface(.clear.interactive(), in: .circle, control: true)
                .accessibilityLabel(L("取消操作", "Cancel"))
                .glassEffectID("dock-orb", in: dockGlassNS)
                .glassEffectTransition(.matchedGeometry)
                .elasticPull()
            }
            .frame(maxWidth: .infinity, minHeight: LiquidControlLayout.compactHeight)
        }
    }
}
