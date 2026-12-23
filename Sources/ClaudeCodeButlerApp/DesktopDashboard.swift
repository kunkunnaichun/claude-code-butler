import Combine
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
    static func appIcon(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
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
    let title: String
    let subtitle: String?
    let modelBadge: String?
    let explanation: String
    let isDestructive: Bool
    let action: DesktopAction

    static func == (lhs: DesktopChoice, rhs: DesktopChoice) -> Bool { lhs.id == rhs.id }
}

struct DesktopDashboard: View {
    let viewModel: ButlerViewModel
    @State private var status: DesktopStatus?
    @State private var desktopURL: URL?
    @State private var desktopIcon: NSImage?
    @State private var isRunning = false
    @State private var notice: String?
    @State private var noticeIsError = false
    @State private var pendingChoice: DesktopChoice?
    @State private var importing = false
    @State private var selectedModel: String?
    @State private var refreshSpin = 0.0
    @Namespace private var routeGlassNS
    @State private var hoveredRoute: String?
    @State private var hoverOpen = false
    @Namespace private var actionGlassNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = ThemePalette.default

    private var isThirdPartyActive: Bool {
        status?.routeID != nil || (status?.title != nil && status?.title != "官方登录")
    }

    private func refresh(animated: Bool = false) {
        let foundURL = ClaudeDesktop.path
        desktopURL = foundURL
        desktopIcon = ClaudeDesktop.appIcon(at: foundURL)
        isRunning = !ClaudeDesktop.instances.isEmpty
        if animated && !reduceMotion {
            withAnimation(.spring(duration: 0.48, bounce: 0.22)) {
                refreshSpin += 360
            }
        }
        do { status = try DesktopProfiles().status() }
        catch {
            status = nil
            showNotice("无法读取桌面配置：" + error.localizedDescription, isError: true)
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
        withAnimation(reduceMotion ? nil : LiquidMotion.settle) {
            pendingChoice = next
        }
    }

    private func gateway(_ route: RouteEntry) throws -> DesktopGateway {
        guard !viewModel.manualBannedIDs.contains(route.id) else { throw DesktopIssue("线路已暂停") }
        guard let resolved = viewModel.resolvedRoutesByID[route.id] else { throw DesktopIssue("请重新校验线路") }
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
        let activeInfo = notice ?? viewModel.desktopMessage
        let activeIsError = notice != nil
            ? noticeIsError
            : (viewModel.desktopMessage?.contains("失败") == true
                || viewModel.desktopMessage?.contains("未能") == true
                || viewModel.desktopMessage?.contains("无法") == true)

        VStack(alignment: .leading, spacing: 18) {
            desktopControls(
                activeInfo: activeInfo,
                activeIsError: activeIsError
            )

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
                        HStack(spacing: 4) {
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
                        .padding(.horizontal, 10).padding(.vertical, 3.5).frame(width: 152)
                    }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(.glass(.clear)).buttonBorderShape(.capsule).elasticPull()
                    .help("选择桌面默认模型，点击线路后确认应用")
                } check: {
                    RouteCheckButton(viewModel: viewModel, usableCount: usableCount)
                        .help("重新校验共享线路")
                }

                if viewModel.routes.isEmpty && !importing {
                    if !viewModel.fetchedRoutes || viewModel.verifyingRoutes {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在检查共享线路…").foregroundStyle(theme.secondaryText)
                        }
                        .padding(.vertical, 4)
                    } else {
                        Text("点击 ＋ 导入线路，或在上方使用官方登录。")
                            .foregroundStyle(theme.secondaryText)
                            .padding(.vertical, 4)
                    }
                } else {
                    GlassEffectContainer(spacing: 6) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 100), spacing: 8), count: 2), spacing: 7) {
                            ForEach(viewModel.routes) { route in
                                tile(route, chosen)
                            }
                        }
                    }
                    .onChange(of: viewModel.routes.map(\.id)) { _, _ in hoveredRoute = nil }
                    if usableCount == 0 && !viewModel.routes.isEmpty {
                        Text("当前全部线路不可直连桌面端，请点击右上角「校验」刷新，或切换模型 / 跟随线路。")
                            .font(FontPalette.sans(size: 11.5, medium: true))
                            .foregroundStyle(theme.terracotta)
                    }
                }

                if let error = viewModel.routeError {
                    Text(error).font(FontPalette.sans(size: 11.5)).foregroundStyle(theme.terracotta)
                } else if !viewModel.removed.isEmpty {
                    Text("另有 \(viewModel.removed.count) 条未通过校验，详情见终端面板。")
                        .font(FontPalette.sans(size: 11))
                        .foregroundStyle(theme.tertiaryText)
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 7)
        .font(FontPalette.sans(size: 12))
        .foregroundStyle(theme.primaryText)
        .disabled(viewModel.switchingDesktop)
        .onAppear { refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification))) { event in
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == ClaudeDesktop.id else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                isRunning = !ClaudeDesktop.instances.isEmpty
            }
        }
        .onChange(of: selectedModel) { _, _ in notice = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: viewModel.switchingDesktop) { _, busy in if !busy { refresh() } }
    }

    private func desktopControls(
        activeInfo: String?,
        activeIsError: Bool
    ) -> some View {
        let installed = desktopURL != nil
        let needsRepair = status?.needsRepair == true
        let accentColor: Color = needsRepair ? .orange : theme.terracotta
        let profile = status?.title ?? "无法读取配置"
        let subtitle = isThirdPartyActive ? "第三方网关 · " + profile : profile

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Group {
                    if let icon = desktopIcon {
                        Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                    } else {
                        Image(systemName: "macwindow").font(.system(size: 23))
                    }
                }
                .frame(width: 46, height: 46)
                .background {
                    RadialGradient(colors: [accentColor.opacity(hoverOpen ? 0.70 : 0.35), .clear], center: .center, startRadius: 8, endRadius: 29)
                        .frame(width: 58, height: 58)
                        .allowsHitTesting(false)
                }
                .scaleEffect(hoverOpen && !reduceMotion ? 1.07 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.33), value: hoverOpen)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("Claude Desktop")
                            .font(FontPalette.serif(size: 17, display: true, medium: true))
                        statusPill(installed: installed, needsRepair: needsRepair)
                    }
                    Text(installed ? subtitle : "安装后即可使用共享线路")
                        .font(FontPalette.sans(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1).truncationMode(.middle)
                        .help(installed ? subtitle : "安装 Claude Desktop")
                }
                Spacer(minLength: 4)
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 9) {
                        Button {
                            notice = nil
                            refresh(animated: true)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .semibold))
                                .rotationEffect(.degrees(refreshSpin))
                                .frame(width: 31, height: 31).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear, in: .circle)
                        .liquidLift(0.12)
                        .accessibilityLabel("刷新 Claude Desktop 状态")
                        .help("重新读取配置和运行状态")

                        Button {
                            if installed {
                                Task {
                                    do { try await ClaudeDesktop.open() }
                                    catch { showNotice(error.localizedDescription, isError: true) }
                                }
                            } else if let url = URL(string: "https://claude.ai/download") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(installed ? "打开" : "下载", systemImage: installed ? "arrow.up.forward.app" : "arrow.down.circle")
                                .font(FontPalette.sans(size: 12, medium: true))
                                .padding(.horizontal, 15).frame(height: 31).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .background(theme.terracotta.opacity(hoverOpen ? 0.86 : 0.56), in: Capsule())
                        .glassEffect(.clear.tint(theme.terracotta.opacity(0.3)).interactive(), in: .capsule)
                        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.32), value: hoverOpen)
                        .onHover { hoverOpen = $0 }
                        .elasticPull()
                    }
                }
                .fixedSize()
            }

            GlassEffectContainer(spacing: 6) {
                if let choice = pendingChoice {
                    inlineConfirmDrawer(choice)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
                } else if (installed && isThirdPartyActive) || status?.canRestore == true {
                    HStack(spacing: 9) {
                        if status?.canRestore == true {
                            Label("原配置已保留", systemImage: "checkmark.shield")
                                .foregroundStyle(theme.secondaryText)
                        } else if status != nil {
                            Label("未接管配置", systemImage: "shield")
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer(minLength: 4)
                        if installed && isThirdPartyActive {
                            Button {
                                stageChoice(DesktopChoice(title: "切换到官方登录", subtitle: "使用 Claude 官方账户",
                                    modelBadge: nil, explanation: "会保留第三方配置。请先保存工作，确认后将重启 Claude。",
                                    isDestructive: false, action: .official))
                            } label: {
                                Label("官方登录", systemImage: "person.crop.circle")
                                    .padding(.horizontal, 12).frame(height: 29).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.clear.interactive(), in: .capsule)
                            .glassEffectID("secondary", in: actionGlassNS)
                            .liquidLift()
                        }
                        if status?.canRestore == true {
                            Button {
                                stageChoice(DesktopChoice(title: "恢复原配置", subtitle: "还原首次接入前的桌面状态",
                                    modelBadge: nil, explanation: "将移除管家创建的桌面凭据，保留终端线路。请先保存工作。",
                                    isDestructive: true, action: .restore))
                            } label: {
                                Label("恢复原配置", systemImage: "arrow.uturn.backward")
                                    .padding(.horizontal, 12).frame(height: 29).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.clear.interactive(), in: .capsule)
                            .glassEffectID("restore", in: actionGlassNS)
                            .liquidLift()
                            .help("原配置已保留，点击查看恢复详情")
                        }
                    }
                }
            }

            if needsRepair && pendingChoice == nil {
                feedbackRow(
                    icon: "exclamationmark.triangle.fill",
                    tint: .orange,
                    text: "管家位置或配置已变化，请点击下方线路重新应用。",
                    dismissible: false
                )
            }
            if viewModel.switchingDesktop {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini)
                    Text("正在等待 Claude 退出并切换配置…")
                        .font(FontPalette.sans(size: 11.5))
                        .foregroundStyle(theme.secondaryText)
                }
            } else if pendingChoice == nil, let info = activeInfo {
                feedbackRow(
                    icon: activeIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
                    tint: activeIsError ? theme.terracotta : .mint,
                    text: info,
                    dismissible: notice != nil
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: status?.canRestore == true)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: activeInfo)
    }

    private func inlineConfirmDrawer(_ choice: DesktopChoice) -> some View {
        VStack(alignment: .leading, spacing: 9) {

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(choice.title)
                    .font(FontPalette.sans(size: 13, medium: true))
                    .foregroundStyle(.white.opacity(0.98))
                if let badge = choice.modelBadge {
                    Text(badge)
                        .font(FontPalette.mono(size: 10.5, medium: true))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 4)
            }

            if let subtitle = choice.subtitle {
                Text(subtitle)
                    .font(FontPalette.mono(size: 11))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Text(choice.explanation)
                .font(FontPalette.sans(size: 11.5))
                .foregroundStyle(theme.secondaryText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) {
                        pendingChoice = nil
                    }
                } label: {
                    Text("取消")
                        .font(FontPalette.sans(size: 12, medium: true))
                        .foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 14)
                        .frame(height: 29)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.tint(Color.black.opacity(0.22)).interactive(), in: .capsule)
                .glassEffectID("secondary", in: actionGlassNS)
                .elasticPull()

                Button {
                    let action = choice.action
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.12)) {
                        pendingChoice = nil
                    }
                    notice = nil
                    viewModel.applyDesktop(action)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: choice.isDestructive ? "arrow.uturn.backward" : "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(choice.isDestructive ? "确认恢复" : "应用并重启")
                            .font(FontPalette.sans(size: 12, medium: true))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 29)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .clear.tint((choice.isDestructive ? Color.orange : theme.terracotta).opacity(0.46)).interactive(),
                    in: .capsule
                )
                .glassEffectID("restore", in: actionGlassNS)
                .elasticPull()
            }
        }
    }

    private func statusPill(installed: Bool, needsRepair: Bool) -> some View {
        let dot: Color = !installed ? theme.tertiaryText : (needsRepair ? .orange : (isRunning ? .mint : theme.tertiaryText.opacity(0.7)))
        let label = !installed ? "未安装" : (needsRepair ? "需修复" : (isRunning ? "运行中" : "未运行"))
        return HStack(spacing: 4.5) {
            Circle()
                .fill(dot)
                .frame(width: 5.5, height: 5.5)
                .shadow(color: dot.opacity(isRunning || needsRepair ? 0.85 : 0), radius: 2)
            Text(label)
                .font(FontPalette.sans(size: 10.5, medium: true))
                .foregroundStyle(.white.opacity(0.88))
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 2.5)
        .background(Color.black.opacity(0.24), in: Capsule())
    }

    private func feedbackRow(icon: String, tint: Color, text: String, dismissible: Bool) -> some View {
        HStack(alignment: .top, spacing: 6.5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1.5)
            Text(text)
                .font(FontPalette.sans(size: 11.5))
                .foregroundStyle(theme.primaryText.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 4)
            if dismissible {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { notice = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(theme.tertiaryText)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func connection(_ route: RouteEntry, _ chosen: String?) throws -> DesktopGateway {
        let base = try gateway(route)
        guard let chosen else { return base }
        guard base.models.contains(chosen), let resolved = viewModel.resolvedRoutesByID[route.id] else {
            throw DesktopIssue("此线路不支持所选模型，请选择其他模型或跟随线路")
        }
        return try DesktopGateway(resolved.credentials, models: [chosen] + base.models.filter { $0 != chosen })
    }

    private func tile(_ route: RouteEntry, _ chosen: String?) -> some View {
        let result = Result { try connection(route, chosen) }
        let current = status?.routeID == route.id
        let hovering = hoveredRoute == route.id
        let focused = (hoveredRoute ?? status?.routeID) == route.id
        let paused = viewModel.manualBannedIDs.contains(route.id)
        let gateway = try? result.get()
        return Button {
            switch result {
            case .failure(let error):
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { pendingChoice = nil }
                showNotice(route.name + " · " + error.localizedDescription, isError: true)
            case .success(let gateway):
                stageChoice(DesktopChoice(
                    title: "切换到「\(route.name)」",
                    subtitle: gateway.url,
                    modelBadge: ModelCatalog.formatDisplayName(gateway.models[0]),
                    explanation: "聊天与 Code 请求将发往此 HTTPS 网关并可能产生费用，凭据保存在钥匙串。云端环境与远程控制可能不可用，切换前请先保存工作。",
                    isDestructive: false,
                    action: .route(gateway, id: route.id, name: route.name)
                ))
            }
        } label: {
            HStack(spacing: 5) {
                if current {
                    Circle()
                        .fill(theme.terracotta)
                        .frame(width: 6, height: 6)
                        .shadow(color: theme.terracotta.opacity(0.85), radius: 3)
                }
                Text(route.name)
                    .font(FontPalette.sans(size: 13, medium: true))
                    .foregroundStyle(gateway == nil ? theme.secondaryText : theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let gateway {
                    Text(ModelCatalog.formatDisplayName(gateway.models[0]))
                        .font(FontPalette.serif(size: 12, display: false))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                    Image(systemName: current ? "checkmark" : "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(current ? theme.terracotta : theme.tertiaryText)
                } else {
                    Text(paused ? "已暂停" : "不兼容")
                        .font(FontPalette.sans(size: 11, medium: true))
                        .foregroundStyle(theme.terracotta)
                        .lineLimit(1)
                    Image(systemName: "info.circle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(theme.terracotta.opacity(0.82))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(focused ? theme.terracotta.opacity(0.16) : .white.opacity(0.055), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0 : 0.13), lineWidth: 0.7).allowsHitTesting(false))
        .glassEffect(focused ? .clear.tint(theme.terracotta.opacity(0.24)).interactive() : .identity, in: .capsule)
        .glassEffectID(focused ? "route-focus" : nil, in: routeGlassNS)
        .glassEffectTransition(.matchedGeometry)
        .contentShape(Capsule())
        .onHover { inside in
            withAnimation(reduceMotion ? nil : LiquidMotion.settle) {
                if inside { hoveredRoute = route.id }
                else if hovering { hoveredRoute = nil }
            }
        }
        .opacity(gateway == nil ? 0.82 : 1)
        .elasticPull(limit: 10)
        .disabled(viewModel.verifyingRoutes || (gateway != nil && (desktopURL == nil || status == nil)))
        .help(route.host + (current ? " · 当前桌面线路，点击重新应用" : ""))
    }
}
