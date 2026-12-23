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

private struct DesktopChoice: Identifiable {
    let id = UUID()
    let title: String
    let explanation: String
    let action: DesktopAction
}

struct DesktopDashboard: View {
    let viewModel: ButlerViewModel
    @State private var status: DesktopStatus?
    @State private var desktopURL: URL?
    @State private var isRunning = false
    @State private var notice: String?
    @State private var noticeIsError = false
    @State private var choice: DesktopChoice?
    @State private var importing = false
    @State private var selectedModel: String?
    @State private var refreshSpin = 0.0
    @Namespace private var actionGlassNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = ThemePalette.default

    private var isThirdPartyActive: Bool {
        status?.routeID != nil || (status?.title != nil && status?.title != "官方登录")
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
            showNotice("无法读取桌面配置：" + error.localizedDescription, isError: true)
        }
    }

    private func showNotice(_ message: String, isError: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            notice = message
            noticeIsError = isError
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

        VStack(alignment: .leading, spacing: 9) {
            // Shared routes card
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
                        Text("点击 ＋ 导入线路，或在下方使用官方登录。")
                            .foregroundStyle(theme.secondaryText)
                            .padding(.vertical, 4)
                    }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 100), spacing: 8), count: 2), spacing: 7) {
                        ForEach(viewModel.routes) { route in
                            tile(route, chosen)
                        }
                    }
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
            .butlerCrystalCard(theme)

            // Liquid Glass Claude Desktop Control Center card
            desktopControlCard(
                usableCount: usableCount,
                totalCount: viewModel.routes.count,
                activeInfo: activeInfo,
                activeIsError: activeIsError
            )
        }
        .font(FontPalette.sans(size: 12))
        .foregroundStyle(theme.primaryText)
        .disabled(viewModel.switchingDesktop)
        .onAppear { refresh() }
        .onChange(of: selectedModel) { _, _ in notice = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: viewModel.switchingDesktop) { _, busy in if !busy { refresh() } }
        .alert(item: $choice) { item in
            Alert(
                title: Text(item.title),
                message: Text(item.explanation + "\n请先保存工作。管家会请求退出 Claude，应用配置后重新打开。"),
                primaryButton: .default(Text("应用配置")) {
                    notice = nil
                    viewModel.applyDesktop(item.action)
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
    }

    private func desktopControlCard(
        usableCount: Int,
        totalCount: Int,
        activeInfo: String?,
        activeIsError: Bool
    ) -> some View {
        let installed = desktopURL != nil
        let needsRepair = status?.needsRepair == true
        let accentColor: Color = !installed ? .gray : (needsRepair ? .orange : (isRunning ? .mint : theme.terracotta))
        let modeText: String = {
            guard installed else { return "未安装" }
            if status == nil { return "读取失败" }
            return isThirdPartyActive ? "第三方网关" : "官方直连"
        }()

        return VStack(alignment: .leading, spacing: 14) {
            // 1. Ambient Hero Header with floating icon badge, live status capsule & refresh orb
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [accentColor.opacity(0.32), Color.black.opacity(0.18)],
                                center: .topLeading,
                                startRadius: 2,
                                endRadius: 34
                            )
                        )
                    Image(systemName: installed ? "macwindow" : "arrow.down.app")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(installed ? .white.opacity(0.96) : theme.secondaryText)
                        .shadow(color: accentColor.opacity(0.55), radius: 5)
                }
                .frame(width: 40, height: 40)
                .glassEffect(.clear.tint(accentColor.opacity(0.18)), in: .rect(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.32), .clear, accentColor.opacity(0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.7
                        )
                        .allowsHitTesting(false)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text("Claude Desktop")
                            .font(FontPalette.serif(size: 15, display: true, medium: true))
                            .foregroundStyle(theme.primaryText)

                        statusPill(installed: installed, needsRepair: needsRepair)
                    }

                    Text(installed ? (status?.title ?? "未能读取当前配置") : "安装后即可共享路线并一键切换网关")
                        .font(FontPalette.sans(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                Button {
                    notice = nil
                    refresh(animated: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .rotationEffect(.degrees(refreshSpin))
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.tint(Color.black.opacity(0.22)).interactive(), in: .circle)
                .elasticPull()
                .help("重新读取桌面配置与运行状态")
                .accessibilityLabel("刷新 Claude Desktop 状态")
            }

            // 2. Clean borderless metric strip directly on the glass surface (zero nested boxes)
            HStack(spacing: 0) {
                metricCell(
                    label: "连接模式",
                    value: modeText,
                    highlight: isThirdPartyActive && !needsRepair ? theme.terracotta : nil
                )
                metricDivider
                metricCell(
                    label: "可直连线路",
                    value: "\(usableCount) / \(totalCount)",
                    monospaced: true
                )
                metricDivider
                metricCell(
                    label: "原配置备份",
                    value: status?.canRestore == true ? "已保留" : "未介入",
                    highlight: status?.canRestore == true ? .mint : nil
                )
            }
            .padding(.vertical, 2)

            // 3. HIG-compliant floating Liquid Glass control strip (shared GlassEffectContainer)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if installed {
                        Button {
                            Task {
                                do { try await ClaudeDesktop.open() }
                                catch { showNotice(error.localizedDescription, isError: true) }
                            }
                        } label: {
                            HStack(spacing: 5.5) {
                                Image(systemName: "arrow.up.forward.app")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("打开桌面端")
                                    .font(FontPalette.sans(size: 12, medium: true))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 30)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(theme.terracotta.opacity(0.42)).interactive(), in: .capsule)
                        .glassEffectID("desktop-primary", in: actionGlassNS)
                        .elasticPull()

                        Button {
                            choice = DesktopChoice(
                                title: "切换到官方登录？",
                                explanation: "使用 Claude 自带的登录方式。保留其他供应商的配置。",
                                action: .official
                            )
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 11, weight: .medium))
                                Text("官方登录")
                                    .font(FontPalette.sans(size: 12, medium: true))
                            }
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 13)
                            .frame(height: 30)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(Color.black.opacity(0.20)).interactive(), in: .capsule)
                        .glassEffectID("desktop-official", in: actionGlassNS)
                        .elasticPull()
                        .disabled(status == nil)
                        .opacity(status == nil ? 0.5 : 1)
                    } else {
                        Button {
                            if let url = URL(string: "https://claude.ai/download") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 5.5) {
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text("下载 Claude Desktop")
                                    .font(FontPalette.sans(size: 12, medium: true))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 30)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(theme.terracotta.opacity(0.42)).interactive(), in: .capsule)
                        .glassEffectID("desktop-primary", in: actionGlassNS)
                        .elasticPull()
                    }

                    Spacer(minLength: 4)

                    if status?.canRestore == true {
                        Button {
                            choice = DesktopChoice(
                                title: "恢复接入管家前的配置？",
                                explanation: "恢复原来的登录模式和选中项，移除管家创建的桌面凭据。终端线路不会删除。",
                                action: .restore
                            )
                        } label: {
                            HStack(spacing: 4.5) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("恢复原配置")
                                    .font(FontPalette.sans(size: 11.5, medium: true))
                            }
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(Color.white.opacity(0.08)).interactive(), in: .capsule)
                        .glassEffectID("desktop-restore", in: actionGlassNS)
                        .glassEffectTransition(.matchedGeometry)
                        .elasticPull()
                    }
                }
            }

            // 4. Contextual feedback only when active (repair / switching / notice)
            if needsRepair {
                feedbackRow(
                    icon: "exclamationmark.triangle.fill",
                    tint: .orange,
                    text: "管家位置或配置已变化，请重新点击上方线路应用。",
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
            } else if let info = activeInfo {
                feedbackRow(
                    icon: activeIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
                    tint: activeIsError ? theme.terracotta : .mint,
                    text: info,
                    dismissible: notice != nil
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [theme.trendTint.opacity(0.30), theme.modelsTint.opacity(0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [accentColor.opacity(0.14), .clear],
                    center: .topLeading,
                    startRadius: 8,
                    endRadius: 210
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .allowsHitTesting(false)
        }
        .glassEffect(.clear.tint(theme.trendTint), in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.24), location: 0.0),
                            .init(color: .clear, location: 0.22),
                            .init(color: .clear, location: 0.80),
                            .init(color: .white.opacity(0.08), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.65
                )
                .shadow(color: theme.trendTint.opacity(0.45), radius: 4, y: 1.5)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: status?.canRestore == true)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: activeInfo)
    }

    private func statusPill(installed: Bool, needsRepair: Bool) -> some View {
        let dot: Color = !installed ? theme.tertiaryText : (needsRepair ? .orange : (isRunning ? .mint : theme.tertiaryText.opacity(0.7)))
        let label = !installed ? "未安装" : (needsRepair ? "需修复" : (isRunning ? "运行中" : "未运行"))
        return HStack(spacing: 4.5) {
            Circle()
                .fill(dot)
                .frame(width: 5.5, height: 5.5)
                .shadow(color: dot.opacity(isRunning || needsRepair ? 0.75 : 0), radius: 3)
            Text(label)
                .font(FontPalette.sans(size: 10.5, medium: true))
                .foregroundStyle(.white.opacity(0.86))
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 2.5)
        .background(Color.black.opacity(0.22), in: Capsule())
    }

    private func metricCell(label: String, value: String, monospaced: Bool = false, highlight: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(FontPalette.sans(size: 10.5))
                .foregroundStyle(theme.tertiaryText)
            Text(value)
                .font(monospaced ? FontPalette.mono(size: 13, medium: true) : FontPalette.sans(size: 13, medium: true))
                .foregroundStyle(highlight?.opacity(0.95) ?? theme.primaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.10))
            .frame(width: 0.65, height: 26)
            .padding(.horizontal, 12)
    }

    private func feedbackRow(icon: String, tint: Color, text: String, dismissible: Bool) -> some View {
        HStack(alignment: .top, spacing: 6.5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1.5)
            Text(text)
                .font(FontPalette.sans(size: 11.5))
                .foregroundStyle(theme.primaryText.opacity(0.90))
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
        let paused = viewModel.manualBannedIDs.contains(route.id)
        let gateway = try? result.get()
        return Button {
            switch result {
            case .failure(let error):
                showNotice(route.name + " · " + error.localizedDescription, isError: true)
            case .success(let gateway):
                choice = DesktopChoice(
                    title: "使用「\(route.name)」直连？",
                    explanation: "\(gateway.url)\n默认模型：\(gateway.models[0])\n聊天及代码请求将发往此网关，可能产生费用。凭据保存在钥匙串。云端环境和远程控制可能不可用。",
                    action: .route(gateway, id: route.id, name: route.name)
                )
            }
        } label: {
            HStack(spacing: 5) {
                if current {
                    Circle()
                        .fill(theme.terracotta)
                        .frame(width: 6, height: 6)
                        .shadow(color: theme.terracotta.opacity(0.75), radius: 3)
                }
                Text(route.name)
                    .font(FontPalette.sans(size: 13, medium: true))
                    .foregroundStyle(gateway == nil ? theme.warmInk.opacity(0.84) : theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let gateway {
                    Text(ModelCatalog.formatDisplayName(gateway.models[0]))
                        .font(FontPalette.serif(size: 12, display: false))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.tertiaryText)
                } else {
                    Text(paused ? "已暂停" : "不兼容")
                        .font(FontPalette.sans(size: 11, medium: true))
                        .foregroundStyle(Color(red: 0.72, green: 0.29, blue: 0.18))
                        .lineLimit(1)
                    Image(systemName: "info.circle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.72, green: 0.29, blue: 0.18).opacity(0.82))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(ButlerGlassActionStyle(routeTile: true, paused: gateway == nil ? 1 : 0, highlight: current))
        .elasticPull(limit: 10)
        .disabled(viewModel.verifyingRoutes || (gateway != nil && (desktopURL == nil || status == nil)))
        .help(route.host + (current ? " · 当前线路，点击重新应用" : ""))
    }
}
