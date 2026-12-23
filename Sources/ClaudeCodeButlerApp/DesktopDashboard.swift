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

private enum DockItem: Identifiable, Equatable {
    case official
    case route(RouteEntry)

    var id: String {
        switch self {
        case .official: return "dock-official"
        case .route(let r): return "dock-route-\(r.id)"
        }
    }

    var title: String {
        switch self {
        case .official: return "官方登录"
        case .route(let r): return r.name
        }
    }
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
    @State private var importSeparated = false
    @State private var actionsExpanded = false
    @State private var actionsSeparated = false
    @State private var showAllRoutes = false
    @State private var selectedModel: String?
    @State private var refreshSpin = 0.0
    @State private var pulseRunning = false

    @Namespace private var toolbarGlassNS
    @Namespace private var importGlassNS
    @Namespace private var dockGlassNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let theme = ThemePalette.default
    // Muted warm peach-amber Liquid Glass tint inspired by the user's reference (`淡橙玻璃`)
    private let peachTint = Color(red: 0.64, green: 0.44, blue: 0.31)
    private let routeIcons = ["sunrise.fill", "cloud.fill", "globe", "server.rack"]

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
        withAnimation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.16)) {
            pendingChoice = next
            actionsExpanded = false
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

    /// Top curated dock routes: puts the currently active desktop route first, followed by top compatible routes.
    private func curatedDockRoutes(chosen: String?) -> [RouteEntry] {
        let compatible = viewModel.routes.filter { (try? connection($0, chosen)) != nil }
        let pool = compatible.isEmpty ? viewModel.routes : compatible
        var prioritized: [RouteEntry] = []
        if let activeID = status?.routeID, let activeRoute = pool.first(where: { $0.id == activeID }) {
            prioritized.append(activeRoute)
        }
        for route in pool where !prioritized.contains(where: { $0.id == route.id }) {
            prioritized.append(route)
            if prioritized.count >= 3 { break }
        }
        return prioritized
    }

    var body: some View {
        let available = orderedModels(from: viewModel.routes.flatMap { (try? gateway($0).models) ?? [] })
        let chosen = selectedModel.flatMap { available.contains($0) ? $0 : nil }
        let usableRoutes = viewModel.routes.filter { (try? connection($0, chosen)) != nil }
        let dockRoutes = curatedDockRoutes(chosen: chosen)
        let activeInfo = notice ?? viewModel.desktopMessage
        let activeIsError = notice != nil
            ? noticeIsError
            : (viewModel.desktopMessage?.contains("失败") == true
                || viewModel.desktopMessage?.contains("未能") == true
                || viewModel.desktopMessage?.contains("无法") == true)

        VStack(alignment: .leading, spacing: 10) {
            // Primary Liquid Glass Control Center Card modeled on the forest Liquid Glass prototypes
            controlCenterCard(
                available: available,
                chosen: chosen,
                usableCount: usableRoutes.count,
                dockRoutes: dockRoutes,
                activeInfo: activeInfo,
                activeIsError: activeIsError
            )

            // Expandable full route grid (when user taps ⊞ on the dock or has empty routes onboarding)
            if showAllRoutes || (viewModel.routes.isEmpty && !importing) {
                fullRoutesDrawer(chosen: chosen, usableCount: usableRoutes.count)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top))
                    )
            }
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
        .onChange(of: selectedModel) { _, _ in notice = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: viewModel.switchingDesktop) { _, busy in if !busy { refresh() } }
        .task(id: actionsExpanded) {
            guard actionsExpanded else { actionsSeparated = false; return }
            guard !reduceMotion else { actionsSeparated = true; return }
            try? await Task.sleep(for: .milliseconds(95))
            guard !Task.isCancelled, actionsExpanded else { return }
            withAnimation(.spring(duration: 0.48, bounce: 0.34)) { actionsSeparated = true }
        }
        .task(id: importing) {
            guard importing else { importSeparated = false; return }
            guard !reduceMotion else { importSeparated = true; return }
            try? await Task.sleep(for: .milliseconds(205))
            guard !Task.isCancelled, importing else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.46)) { importSeparated = true }
        }
    }

    private func controlCenterCard(
        available: [String],
        chosen: String?,
        usableCount: Int,
        dockRoutes: [RouteEntry],
        activeInfo: String?,
        activeIsError: Bool
    ) -> some View {
        let installed = desktopURL != nil
        let needsRepair = status?.needsRepair == true
        let accentColor: Color = !installed ? .gray : (needsRepair ? .orange : (isRunning ? .mint : peachTint))

        return VStack(alignment: .leading, spacing: 14) {
            // 1. Top Row: Real Claude icon + Title + Warm Peach Primary Action Pill (`• 打开 Claude`)
            HStack(alignment: .center, spacing: 11) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let icon = desktopIcon {
                            Image(nsImage: icon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .padding(2.5)
                        } else {
                            Image(systemName: installed ? "macwindow" : "arrow.down.app")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                    }
                    .frame(width: 38, height: 38)
                    .glassEffect(.clear.tint(accentColor.opacity(0.16)), in: .rect(cornerRadius: 11))

                    if installed {
                        Circle()
                            .fill(needsRepair ? Color.orange : (isRunning ? Color.mint : Color.white.opacity(0.45)))
                            .frame(width: 8.5, height: 8.5)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1.2))
                            .shadow(color: isRunning ? Color.mint.opacity(pulseRunning ? 0.9 : 0.4) : .clear, radius: 4)
                            .offset(x: 2, y: 2)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude Desktop")
                        .font(FontPalette.serif(size: 17, display: true, medium: true))
                        .foregroundStyle(.white.opacity(0.97))

                    HStack(spacing: 5) {
                        Text(installed ? (isRunning ? "运行中" : "未运行") : "未安装")
                            .foregroundStyle(isRunning ? Color.mint.opacity(0.92) : theme.secondaryText)
                        Text("·")
                            .foregroundStyle(theme.tertiaryText)
                        Text(installed ? (status?.title ?? "未能读取配置") : "安装后即可直连")
                            .foregroundStyle(isThirdPartyActive && !needsRepair ? .white.opacity(0.90) : theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(FontPalette.sans(size: 11.5))
                }

                Spacer(minLength: 8)

                if installed {
                    Button {
                        Task {
                            do { try await ClaudeDesktop.open() }
                            catch { showNotice(error.localizedDescription, isError: true) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isRunning ? Color.mint : .white.opacity(0.88))
                                .frame(width: 6, height: 6)
                                .shadow(color: isRunning ? Color.mint.opacity(0.8) : .clear, radius: 3)
                            Text("打开 Claude")
                                .font(FontPalette.sans(size: 12, medium: true))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 31)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(peachTint.opacity(0.68)).interactive(), in: .capsule)
                    .elasticPull()
                } else {
                    Button {
                        if let url = URL(string: "https://claude.ai/download") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 5.5) {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("下载 Claude")
                                .font(FontPalette.sans(size: 12, medium: true))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 31)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(peachTint.opacity(0.68)).interactive(), in: .capsule)
                    .elasticPull()
                }
            }

            // 2. Middle Liquid Glass Morphing Action Bar (`slider` <-> `...` orbital fan-out like the reference GIF!)
            if importing {
                GlassEffectContainer(spacing: 8) {
                    RouteImportGlassBar(viewModel: viewModel, glassNS: importGlassNS, separated: importSeparated) {
                        importing = false
                    }
                }
                .controlSize(.small)
                .animation(reduceMotion ? nil : .spring(duration: 0.49, bounce: 0.24), value: importing)
            } else {
                middleOrbitalActionBar(
                    available: available,
                    chosen: chosen,
                    usableCount: usableCount,
                    installed: installed
                )
            }

            if let choice = pendingChoice {
                inlineConfirmDrawer(choice)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top))
                    )
            } else {
                // 3. Signature Liquid Glass Pill Dock (`slider_0` + `peach_0`: expanding peach pill + icon orbs)
                liquidRouteDock(dockRoutes: dockRoutes, chosen: chosen, installed: installed)
            }

            if needsRepair && pendingChoice == nil {
                feedbackRow(
                    icon: "exclamationmark.triangle.fill",
                    tint: .orange,
                    text: "管家位置或配置已变化，请点击线路重新应用。",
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
                    tint: activeIsError ? peachTint : .mint,
                    text: info,
                    dismissible: notice != nil
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            RadialGradient(
                colors: [peachTint.opacity(0.18), Color.black.opacity(0.12)],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 280
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .allowsHitTesting(false)
        }
        .glassEffect(.clear.tint(Color(red: 0.14, green: 0.12, blue: 0.11).opacity(0.56)), in: .rect(cornerRadius: 20))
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
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.16), value: pendingChoice != nil)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: activeInfo)
    }

    private func middleOrbitalActionBar(
        available: [String],
        chosen: String?,
        usableCount: Int,
        installed: Bool
    ) -> some View {
        let apart = actionsSeparated || reduceMotion
        return GlassEffectContainer(spacing: apart ? 10 : 28) {
            HStack(spacing: apart ? 8 : 2) {
                if !actionsExpanded {
                    // Collapsed state: Model selector + Route probe + Import `+` on left; `···` orb on right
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
                                .font(FontPalette.sans(size: 12, medium: true))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .foregroundStyle(.white.opacity(0.94))
                        .padding(.horizontal, 12)
                        .frame(height: 31)
                        .contentShape(Capsule())
                    }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(Color.black.opacity(0.24)).interactive(), in: .capsule)
                    .glassEffectID("desktop-model-pill", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .help("选择桌面默认模型")

                    Button { Task { await viewModel.reloadRoutes(force: true) } } label: {
                        let hasExclusions = usableCount < viewModel.routes.count + viewModel.removed.count
                        let total = viewModel.routes.count + viewModel.removed.count
                        HStack(spacing: 5) {
                            Image(systemName: viewModel.verifyingRoutes ? "arrow.trianglehead.2.clockwise" : "checkmark.shield")
                                .font(.system(size: 11, weight: .semibold))
                            Text(viewModel.verifyingRoutes ? "校验中…" : (viewModel.isOffline ? "离线" : (hasExclusions ? "可用 · \(usableCount)/\(total)" : "校验线路")))
                                .font(FontPalette.sans(size: 12, medium: true))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .foregroundStyle(.white.opacity(0.94))
                        .padding(.horizontal, 12)
                        .frame(height: 31)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(Color.black.opacity(0.24)).interactive(), in: .capsule)
                    .glassEffectID("desktop-probe-pill", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .disabled(viewModel.verifyingRoutes)
                    .help("重新探测所有共享线路")

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.22)) {
                            importing = true
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 31, height: 31)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(Color.black.opacity(0.20)).interactive(), in: .circle)
                    .glassEffectID("desktop-add-orb", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .help("粘贴导入新线路")

                    Spacer(minLength: 4)
                } else {
                    // Expanded state: Liquid metaball fan-out matching `Claude Desktop 淡橙玻璃.gif` & `液态玻璃动效参考.gif`
                    Spacer(minLength: 4)

                    Button {
                        notice = nil
                        refresh(animated: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                                .rotationEffect(.degrees(refreshSpin))
                            if apart {
                                Text("刷新状态")
                                    .font(FontPalette.sans(size: 11.5, medium: true))
                            }
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.horizontal, apart ? 12 : 0)
                        .frame(minWidth: 33)
                        .frame(height: 33)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(Color.white.opacity(0.08)).interactive(), in: .capsule)
                    .glassEffectID("desktop-act-refresh", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .help("刷新 Claude Desktop 配置与运行状态")

                    if installed {
                        Button {
                            stageChoice(DesktopChoice(
                                title: "切换到官方登录",
                                subtitle: "使用 Claude 官方账户",
                                modelBadge: nil,
                                explanation: "保留其他供应商配置。管家会请求退出 Claude 并重新打开。",
                                isDestructive: false,
                                action: .official
                            ))
                        } label: {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.95))
                                .frame(width: 33, height: 33)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(Color.white.opacity(0.08)).interactive(), in: .circle)
                        .glassEffectID("desktop-act-official", in: toolbarGlassNS)
                        .glassEffectTransition(.matchedGeometry)
                        .elasticPull()
                        .disabled(status == nil)
                        .opacity(status == nil ? 0.45 : 1)
                        .help("官方登录")
                    }

                    if status?.canRestore == true {
                        Button {
                            stageChoice(DesktopChoice(
                                title: "恢复原配置",
                                subtitle: "还原首次接入前的桌面状态",
                                modelBadge: nil,
                                explanation: "移除管家创建的桌面凭据，不会删除终端线路。切换前请先保存工作。",
                                isDestructive: true,
                                action: .restore
                            ))
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.95))
                                .frame(width: 33, height: 33)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(Color.white.opacity(0.08)).interactive(), in: .circle)
                        .glassEffectID("desktop-act-restore", in: toolbarGlassNS)
                        .glassEffectTransition(.matchedGeometry)
                        .elasticPull()
                        .help("恢复原配置")
                    }
                }

                // Persistent morphing `···` <-> `×` orb
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.28)) {
                        actionsExpanded.toggle()
                    }
                } label: {
                    Image(systemName: actionsExpanded ? "xmark" : "ellipsis")
                        .font(.system(size: actionsExpanded ? 11 : 12.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 33, height: 33)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .clear.tint(actionsExpanded ? peachTint.opacity(0.55) : Color.black.opacity(0.24)).interactive(),
                    in: .circle
                )
                .glassEffectID("desktop-more-orb", in: toolbarGlassNS)
                .glassEffectTransition(.matchedGeometry)
                .elasticPull()
                .help(actionsExpanded ? "收起快捷操作" : "展开桌面操作（刷新 / 官方登录 / 恢复）")
            }
            .frame(height: 36)
        }
    }

    private func liquidRouteDock(dockRoutes: [RouteEntry], chosen: String?, installed: Bool) -> some View {
        let dockItems: [DockItem] = dockRoutes.map { .route($0) } + (installed ? [.official] : [])
        let activeItemID: String = {
            if let activeID = status?.routeID, dockRoutes.contains(where: { $0.id == activeID }) {
                return "dock-route-\(activeID)"
            }
            return "dock-official"
        }()

        return GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(Array(dockItems.enumerated()), id: \.element.id) { idx, item in
                    dockItemButton(
                        item: item,
                        iconName: item == .official ? "person.crop.circle" : routeIcons[idx % routeIcons.count],
                        isActive: item.id == activeItemID,
                        chosen: chosen,
                        installed: installed
                    )
                }

                Spacer(minLength: 4)

                if !viewModel.routes.isEmpty {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.16)) {
                            showAllRoutes.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: showAllRoutes ? "chevron.up" : "square.grid.2x2.fill")
                                .font(.system(size: showAllRoutes ? 10.5 : 12, weight: .semibold))
                            if viewModel.routes.count > 3 || showAllRoutes {
                                Text(showAllRoutes ? "收起" : "全部 \(viewModel.routes.count)")
                                    .font(FontPalette.sans(size: 11.5, medium: true))
                                    .monospacedDigit()
                            }
                        }
                        .foregroundStyle(.white.opacity(0.90))
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        .clear.tint(showAllRoutes ? peachTint.opacity(0.45) : Color.white.opacity(0.08)).interactive(),
                        in: .capsule
                    )
                    .glassEffectID("dock-all-routes", in: dockGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .help(showAllRoutes ? "收起全部线路网格" : "展开全部 \(viewModel.routes.count) 条共享线路")
                }
            }
            .padding(6)
            .background(Color.black.opacity(0.32), in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(.white.opacity(0.10), lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.28), value: activeItemID)
        .animation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.28), value: showAllRoutes)
    }

    private func dockItemButton(
        item: DockItem,
        iconName: String,
        isActive: Bool,
        chosen: String?,
        installed: Bool
    ) -> some View {
        Button {
            switch item {
            case .official:
                stageChoice(DesktopChoice(
                    title: "切换到官方登录",
                    subtitle: "使用 Claude 官方账户",
                    modelBadge: nil,
                    explanation: "保留其他供应商配置。管家会请求退出 Claude 并重新打开。",
                    isDestructive: false,
                    action: .official
                ))
            case .route(let route):
                handleRouteTap(route, chosen: chosen)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .font(.system(size: isActive ? 13 : 14, weight: .semibold))
                if isActive {
                    Text(item.title)
                        .font(FontPalette.sans(size: 12.5, medium: true))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white.opacity(isActive ? 0.98 : 0.84))
            .padding(.horizontal, isActive ? 15 : 0)
            .frame(minWidth: 38)
            .frame(height: 38)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(
            .clear.tint(isActive ? peachTint.opacity(0.68) : Color.white.opacity(0.06)).interactive(),
            in: .capsule
        )
        .glassEffectID(item.id, in: dockGlassNS)
        .glassEffectTransition(.matchedGeometry)
        .elasticPull()
        .disabled(isDockItemDisabled(item, installed: installed))
        .help(dockHelp(item, chosen: chosen))
    }

    private func fullRoutesDrawer(chosen: String?, usableCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(peachTint)
                Text("全部共享线路")
                    .font(FontPalette.serif(size: 14, display: false, medium: true))
                Spacer()
                if !viewModel.routes.isEmpty {
                    Text("\(usableCount)/\(viewModel.routes.count) 可用")
                        .font(FontPalette.mono(size: 11))
                        .foregroundStyle(theme.secondaryText)
                }
            }

            if viewModel.routes.isEmpty {
                if !viewModel.fetchedRoutes || viewModel.verifyingRoutes {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在检查共享线路…").foregroundStyle(theme.secondaryText)
                    }
                    .padding(.vertical, 4)
                } else {
                    Text("点击上方 ＋ 导入线路，或在上方一键切回官方登录。")
                        .foregroundStyle(theme.secondaryText)
                        .padding(.vertical, 4)
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 100), spacing: 8), count: 2), spacing: 7) {
                    ForEach(viewModel.routes) { route in
                        tile(route, chosen)
                    }
                }
                if usableCount == 0 {
                    Text("当前全部线路不可直连桌面端，请点击上方「校验线路」刷新，或切换模型。")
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
    }

    private func inlineConfirmDrawer(_ choice: DesktopChoice) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider().overlay(.white.opacity(0.12))

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(choice.title)
                    .font(FontPalette.sans(size: 13.5, medium: true))
                    .foregroundStyle(.white.opacity(0.98))
                if let badge = choice.modelBadge {
                    Text(badge)
                        .font(FontPalette.mono(size: 10.5, medium: true))
                        .foregroundStyle(.white.opacity(0.90))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 4)
            }

            if let subtitle = choice.subtitle {
                Text(subtitle)
                    .font(FontPalette.mono(size: 11))
                    .foregroundStyle(.white.opacity(0.80))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Text(choice.explanation)
                .font(FontPalette.sans(size: 11.5))
                .foregroundStyle(theme.secondaryText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) {
                            pendingChoice = nil
                        }
                    } label: {
                        Text("取消")
                            .font(FontPalette.sans(size: 12, medium: true))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 14)
                            .frame(height: 30)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(Color.black.opacity(0.24)).interactive(), in: .capsule)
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
                        .frame(height: 30)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        .clear.tint((choice.isDestructive ? Color.orange : peachTint).opacity(0.68)).interactive(),
                        in: .capsule
                    )
                    .elasticPull()
                }
            }
        }
    }

    private func isDockItemDisabled(_ item: DockItem, installed: Bool) -> Bool {
        if viewModel.verifyingRoutes { return true }
        switch item {
        case .official: return !installed || status == nil
        case .route: return !installed || status == nil
        }
    }

    private func dockHelp(_ item: DockItem, chosen: String?) -> String {
        switch item {
        case .official:
            return "切换到 Claude 官方账户登录"
        case .route(let route):
            if let gw = try? connection(route, chosen) {
                return "\(route.name) · \(ModelCatalog.formatDisplayName(gw.models[0])) · 点击应用直连"
            }
            return route.host
        }
    }

    private func handleRouteTap(_ route: RouteEntry, chosen: String?) {
        switch Result(catching: { try connection(route, chosen) }) {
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
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
            handleRouteTap(route, chosen: chosen)
        } label: {
            HStack(spacing: 5) {
                if current {
                    Circle()
                        .fill(peachTint)
                        .frame(width: 6, height: 6)
                        .shadow(color: peachTint.opacity(0.85), radius: 3)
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
                    Image(systemName: current ? "checkmark" : "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(current ? peachTint : theme.tertiaryText)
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
        .help(route.host + (current ? " · 当前桌面线路，点击重新应用" : ""))
    }
}
