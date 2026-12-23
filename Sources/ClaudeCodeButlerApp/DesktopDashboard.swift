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
        guard let path else { throw DesktopIssue("请先安装 Claude Desktop") }
        _ = try await NSWorkspace.shared.openApplication(at: path, configuration: .init())
    }

    static func apply(_ action: DesktopAction) async throws {
        let restore: Bool
        if case .restore = action { restore = true } else { restore = false }
        guard path != nil || restore else { throw DesktopIssue("请先安装 Claude Desktop") }
        for key in ["deploymentMode", "inferenceProvider", "inferenceGatewayBaseUrl", "enterpriseConfig"] {
            if CFPreferencesAppValueIsForced(key as CFString, id as CFString) {
                throw DesktopIssue("配置由组织管理，请联系管理员")
            }
        }
        let running = instances
        for app in running where !app.terminate() { throw DesktopIssue("Claude 未退出，未修改配置") }
        for _ in 0..<100 {
            if instances.isEmpty { break }
            try await Task.sleep(for: .milliseconds(150))
        }
        guard instances.isEmpty else { throw DesktopIssue("请完成 Claude 中的任务并退出，再重试") }
        do {
            try DesktopProfiles().apply(action)
        } catch {
            if !running.isEmpty && !(error.localizedDescription.contains("回滚未完成")) { try? await open() }
            throw error
        }
        if path != nil {
            do { try await open() }
            catch { throw DesktopIssue("已写入配置，未能打开 Claude，请手动启动或恢复原配置") }
        }
    }
}

private struct DesktopChoice: Identifiable, Equatable {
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
    @State private var morphBridged = false
    @State private var morphTask: Task<Void, Never>?
    @Namespace private var dockGlassNS

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = ThemePalette.default
    private let peachTint = Color(red: 0.64, green: 0.44, blue: 0.31)
    private let lowerCardTint = Color(red: 0.31, green: 0.19, blue: 0.13).opacity(0.64)

    private func triggerMorphBridge() {
        morphTask?.cancel()
        guard !reduceMotion else {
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
            showNotice("读取配置失败：" + error.localizedDescription, isError: true)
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
        guard !viewModel.manualBannedIDs.contains(route.id) else { throw DesktopIssue("线路已暂停") }
        guard let resolved = viewModel.resolvedRoutesByID[route.id] else { throw DesktopIssue("请重新校验") }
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
        let usableCount = viewModel.routes.filter { (try? connection($0, chosen)) != nil }.count
        let banMap = viewModel.activeBanMap()
        let activeInfo = notice ?? viewModel.desktopMessage
        let activeIsError = notice != nil
            ? noticeIsError
            : (viewModel.desktopMessage?.contains("失败") == true
                || viewModel.desktopMessage?.contains("未能") == true
                || viewModel.desktopMessage?.contains("无法") == true)
        let installed = desktopURL != nil
        let needsRepair = status?.needsRepair == true

        VStack(alignment: .leading, spacing: 9) {
            // 1. Top Routes card — exact 1:1 layout and muscle memory with Terminal mode (`RoutesToolbar` + 2-column grid)
            VStack(alignment: .leading, spacing: 8) {
                RoutesToolbar(viewModel: viewModel, isImporting: $importing) {
                    Menu {
                        Button { selectedModel = nil } label: {
                            if chosen == nil { Label("跟随线路", systemImage: "checkmark") }
                            else { Text("跟随线路") }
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
                            Text(chosen.map { ModelCatalog.formatDisplayName($0) } ?? "跟随线路")
                                .font(FontPalette.serif(size: 12.5, display: false, medium: true))
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                            Spacer(minLength: 3)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3.5)
                        .frame(width: 152)
                    }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(.glass(.clear)).buttonBorderShape(.capsule).elasticPull()
                    .help("选择桌面默认模型")
                } check: {
                    RouteCheckButton(viewModel: viewModel, usableCount: usableCount)
                        .rightClickAction {
                            onOpenSafeguards(SafeguardsPayload(
                                routes: viewModel.routes,
                                removed: viewModel.removed,
                                activeBans: banMap,
                                selectedModelLabel: chosen.map { ModelCatalog.formatDisplayName($0) } ?? "跟随线路",
                                enable1M: false
                            ))
                        }
                        .help("左键刷新校验 · 右键展开风控报告")
                }

                if viewModel.routes.isEmpty {
                    if !importing {
                        HStack(spacing: 8) {
                            if !viewModel.fetchedRoutes || viewModel.verifyingRoutes {
                                ProgressView().controlSize(.small)
                                Text("正在校验线路…").foregroundStyle(theme.secondaryText)
                            } else {
                                Text("点击 ＋ 导入线路，或在下方使用官方登录。")
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(minimum: 100), spacing: 8), GridItem(.flexible(minimum: 100), spacing: 8)], spacing: 7) {
                        ForEach(viewModel.routes) { route in
                            tile(route, chosen: chosen)
                        }
                    }

                    if usableCount == 0 {
                        Text("当前全部线路不可直连桌面端，请点击右上角「校验」刷新，或切换模型。")
                            .font(FontPalette.sans(size: 11.5, medium: true))
                            .foregroundStyle(theme.terracotta)
                    }
                }

                if let error = viewModel.routeError {
                    Text(error).font(FontPalette.sans(size: 11.5)).foregroundStyle(theme.terracotta)
                }
            }
            .butlerCrystalCard(theme)

            // 2. Lower Claude Desktop Card — warm crystal glass card + GIF-style in-place metaball morphing dock
            VStack(alignment: .leading, spacing: 10) {
                desktopCardHeader(installed: installed, needsRepair: needsRepair)

                desktopMorphDock(installed: installed)

                if needsRepair {
                    feedbackGlassPill(icon: "exclamationmark.triangle.fill", tint: .orange, text: "配置需重新应用", dismissible: false)
                }
                if viewModel.switchingDesktop {
                    feedbackGlassPill(icon: "arrow.triangle.2.circlepath", tint: theme.terracotta, text: "正在重启 Claude Desktop…", dismissible: false, spinning: true)
                } else if let info = activeInfo {
                    feedbackGlassPill(
                        icon: activeIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
                        tint: activeIsError ? theme.terracotta : .mint,
                        text: info,
                        dismissible: notice != nil
                    )
                }
            }
            .butlerCrystalCard(theme, tint: lowerCardTint)
        }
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
                .foregroundStyle(theme.primaryText)

            if installed, let title = status?.title {
                Text(title)
                    .font(FontPalette.sans(size: 11, medium: true))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)), in: .capsule)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(0.11), lineWidth: 0.6)
                            .allowsHitTesting(false)
                    }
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
                        Text("打开 Claude")
                            .font(FontPalette.sans(size: 11.5, medium: true))
                    }
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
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
                        Text("下载 Claude")
                            .font(FontPalette.sans(size: 11.5, medium: true))
                    }
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                }
                .buttonStyle(ButlerGlassActionStyle(highlight: true))
                .elasticPull()
            }
        }
        .frame(minHeight: 28)
    }

    private func desktopMorphDock(installed: Bool) -> some View {
        GlassEffectContainer(spacing: morphBridged ? 26 : 8) {
            HStack(spacing: 8) {
                if let choice = pendingChoice {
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
                    .padding(.horizontal, 11)
                    .frame(height: 31)
                    .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)), in: .capsule)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(0.11), lineWidth: 0.6)
                            .allowsHitTesting(false)
                    }
                    .glassEffectID("dock-primary", in: dockGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .help(choice.host ?? choice.title)

                    Button {
                        let action = choice.action
                        dismissChoice()
                        notice = nil
                        viewModel.applyDesktop(action)
                    } label: {
                        HStack(spacing: 4.5) {
                            Image(systemName: choice.isDestructive ? "arrow.uturn.backward" : "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text(choice.isDestructive ? "确认恢复" : "应用并重启")
                                .font(FontPalette.sans(size: 12, medium: true))
                        }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 12)
                        .frame(height: 31)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        .clear.tint((choice.isDestructive ? Color.orange : theme.terracotta).opacity(0.32)).interactive(),
                        in: .capsule
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(0.16), lineWidth: 0.65)
                            .allowsHitTesting(false)
                    }
                    .glassEffectID("dock-secondary", in: dockGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()

                    Button {
                        dismissChoice()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .frame(width: 31, height: 31)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)).interactive(), in: .circle)
                    .glassControlRim(intensity: 0.65)
                    .glassEffectID("dock-orb", in: dockGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                } else {
                    if installed {
                        Button {
                            stageChoice(DesktopChoice(
                                icon: "person.crop.circle",
                                title: "官方登录",
                                detail: "退出并重启 Claude",
                                host: nil,
                                routeID: nil,
                                isDestructive: false,
                                action: .official
                            ))
                        } label: {
                            HStack(spacing: 5.5) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 11.5, weight: .medium))
                                Text("官方登录")
                                    .font(FontPalette.sans(size: 12, medium: true))
                            }
                            .foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 12)
                            .frame(height: 31)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)).interactive(), in: .capsule)
                        .glassControlRim(intensity: 0.55)
                        .glassEffectID("dock-primary", in: dockGlassNS)
                        .glassEffectTransition(.matchedGeometry)
                        .elasticPull()
                        .disabled(status == nil)
                        .opacity(status == nil ? 0.45 : 1)
                    }

                    if status?.canRestore == true {
                        Button {
                            stageChoice(DesktopChoice(
                                icon: "arrow.uturn.backward",
                                title: "恢复原配置",
                                detail: "移除管家凭据并重启",
                                host: nil,
                                routeID: nil,
                                isDestructive: true,
                                action: .restore
                            ))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("恢复原配置")
                                    .font(FontPalette.sans(size: 12, medium: true))
                            }
                            .foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 12)
                            .frame(height: 31)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)).interactive(), in: .capsule)
                        .glassControlRim(intensity: 0.55)
                        .glassEffectID("dock-secondary", in: dockGlassNS)
                        .glassEffectTransition(.matchedGeometry)
                        .elasticPull()
                    }

                    Spacer(minLength: 4)

                    Button {
                        notice = nil
                        refresh(animated: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .rotationEffect(.degrees(refreshSpin))
                            .frame(width: 31, height: 31)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)).interactive(), in: .circle)
                    .glassControlRim(intensity: 0.65)
                    .glassEffectID("dock-orb", in: dockGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .help("刷新 Claude Desktop 状态")
                }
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
        .glassEffect(.clear.tint(theme.tileGlassTint(hovering: false)), in: .capsule)
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(tint.opacity(0.32), lineWidth: 0.65)
                .allowsHitTesting(false)
        }
    }

    private func connection(_ route: RouteEntry, _ chosen: String?) throws -> DesktopGateway {
        let base = try gateway(route)
        guard let chosen else { return base }
        guard base.models.contains(chosen), let resolved = viewModel.resolvedRoutesByID[route.id] else {
            throw DesktopIssue("不支持所选模型")
        }
        return try DesktopGateway(resolved.credentials, models: [chosen] + base.models.filter { $0 != chosen })
    }

    private func tile(_ route: RouteEntry, chosen: String?) -> some View {
        let result = Result { try connection(route, chosen) }
        let current = status?.routeID == route.id
        let staged = pendingChoice?.routeID == route.id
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
            HStack(spacing: 5) {
                if current || staged {
                    Circle()
                        .fill(staged ? Color.white : peachTint)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(route.name)
                    .font(FontPalette.sans(size: 13, medium: true))
                    .foregroundStyle(gateway == nil ? theme.warmInk.opacity(0.84) : theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let gateway {
                    Text(ModelCatalog.formatDisplayName(gateway.models[0]))
                        .font(FontPalette.serif(size: 12.5, display: false))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                    Image(systemName: current ? "checkmark" : "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(current ? peachTint : theme.tertiaryText)
                } else {
                    Text(paused ? "已暂停" : "不兼容")
                        .font(FontPalette.sans(size: 11, medium: true))
                        .foregroundStyle(Color(red: 0.72, green: 0.29, blue: 0.18))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 35)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(ButlerGlassActionStyle(routeTile: true, paused: gateway == nil ? 1 : 0, highlight: current || staged))
        .elasticPull(limit: 10)
        .disabled(viewModel.verifyingRoutes || (gateway != nil && (desktopURL == nil || status == nil)))
        .contextMenu {
            if let gateway {
                Button("应用并切换到「\(route.name)」") {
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
            Button(paused ? "恢复使用" : "暂停此线路") {
                viewModel.toggleManualBan(for: route)
            }
            if route.source == .managed {
                Divider()
                Button("删除自建线路", role: .destructive) {
                    Task { await viewModel.deleteManagedRoute(id: route.id) }
                }
            }
        }
        .help(route.host)
    }
}
