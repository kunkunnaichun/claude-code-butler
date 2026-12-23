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
    @State private var isRunning = false
    @State private var notice: String?
    @State private var noticeIsError = false
    @State private var pendingChoice: DesktopChoice?
    @State private var importing = false
    @State private var importSeparated = false
    @State private var actionsExpanded = false
    @State private var actionsBridging = false
    @State private var showAllRoutes = false
    @State private var selectedModel: String?
    @State private var refreshSpin = 0.0
    @State private var pulseRunning = false

    @Namespace private var toolbarGlassNS
    @Namespace private var importGlassNS
    @Namespace private var dockGlassNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let theme = ThemePalette.default
    // Muted warm peach-amber Liquid Glass tint + smoked glass base so white labels stay razor sharp over light wallpapers
    private let peachTint = Color(red: 0.64, green: 0.44, blue: 0.31)
    private let smokedGlass = Color.black.opacity(0.36)
    private let routeIcons = ["sunrise.fill", "cloud.fill", "globe", "server.rack"]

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
        withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.16)) {
            pendingChoice = next
            actionsExpanded = false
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
        let installed = desktopURL != nil
        let needsRepair = status?.needsRepair == true

        VStack(alignment: .leading, spacing: 14) {
            // 1. Clean title + single primary Liquid Glass launch pill (zero app logo, zero outer box)
            heroHeaderRow(installed: installed, needsRepair: needsRepair)

            // 2. Morphing Liquid Glass action bar (`[Model v] [校验] [+] ...` <-> `[↻ 刷新] [👤 官方] [↩ 恢复] [×]`)
            if importing {
                GlassEffectContainer(spacing: 8) {
                    RouteImportGlassBar(viewModel: viewModel, glassNS: importGlassNS, separated: importSeparated) {
                        importing = false
                    }
                }
                .controlSize(.small)
                .animation(reduceMotion ? nil : .spring(duration: 0.49, bounce: 0.24), value: importing)
            } else {
                orbitalActionBar(
                    available: available,
                    chosen: chosen,
                    usableCount: usableRoutes.count,
                    installed: installed
                )
            }

            // 3. Faded-peach sliding Liquid Glass dock (`[🌅 Aurora] [☁️] [🌐] [👤]  |  [⊞ 全部 19]`)
            liquidRouteDock(dockRoutes: dockRoutes, chosen: chosen, installed: installed)

            // 4. Compact Liquid Glass confirmation strip (no modals, no prose paragraphs)
            if let choice = pendingChoice {
                inlineConfirmStrip(choice)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top))
                    )
            }

            // 5. Minimal single-line glass status pills only when needed
            if needsRepair {
                feedbackGlassPill(icon: "exclamationmark.triangle.fill", tint: .orange, text: "配置需重新应用", dismissible: false)
            }
            if viewModel.switchingDesktop {
                feedbackGlassPill(icon: "arrow.triangle.2.circlepath", tint: peachTint, text: "正在重启 Claude Desktop…", dismissible: false, spinning: true)
            } else if let info = activeInfo {
                feedbackGlassPill(icon: activeIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill", tint: activeIsError ? peachTint : .mint, text: info, dismissible: notice != nil)
            }

            // 6. Optional pure-glass route grid (unboxed, icon + name + model side-by-side)
            if showAllRoutes || (viewModel.routes.isEmpty && !importing) {
                glassRoutesGrid(chosen: chosen)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top))
                    )
            }
        }
        .padding(.top, 2)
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
        .onChange(of: actionsExpanded) { _, _ in
            guard !reduceMotion else { actionsBridging = false; return }
            Task { @MainActor in
                withAnimation(.spring(duration: 0.22, bounce: 0.14)) { actionsBridging = true }
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.42, bounce: 0.30)) { actionsBridging = false }
            }
        }
        .task(id: importing) {
            guard importing else { importSeparated = false; return }
            guard !reduceMotion else { importSeparated = true; return }
            try? await Task.sleep(for: .milliseconds(205))
            guard !Task.isCancelled, importing else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.46)) { importSeparated = true }
        }
    }

    private func heroHeaderRow(installed: Bool, needsRepair: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text("Claude Desktop")
                .font(FontPalette.serif(size: 20, display: true, medium: true))
                .foregroundStyle(.white.opacity(0.97))
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)

            if installed, let title = status?.title {
                Text(title)
                    .font(FontPalette.sans(size: 11.5, medium: true))
                    .foregroundStyle(.white.opacity(0.90))
                    .shadow(color: .black.opacity(0.35), radius: 1)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .glassEffect(.clear.tint(smokedGlass), in: .capsule)
                    .glassControlRim(intensity: 0.85)
            }

            Spacer(minLength: 6)

            if installed {
                Button {
                    Task {
                        do { try await ClaudeDesktop.open() }
                        catch { showNotice(error.localizedDescription, isError: true) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(needsRepair ? Color.orange : (isRunning ? Color.mint : .white.opacity(0.92)))
                            .frame(width: 6, height: 6)
                            .shadow(color: isRunning ? Color.mint.opacity(pulseRunning ? 0.9 : 0.4) : .clear, radius: 4)
                        Text("打开 Claude")
                            .font(FontPalette.sans(size: 12.5, medium: true))
                            .shadow(color: .black.opacity(0.35), radius: 1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 32)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.tint(peachTint.opacity(0.76)).interactive(), in: .capsule)
                .glassControlRim(intensity: 1.0)
                .elasticPull()
            } else {
                Button {
                    if let url = URL(string: "https://claude.ai/download") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 5.5) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 12, weight: .semibold))
                        Text("下载 Claude")
                            .font(FontPalette.sans(size: 12.5, medium: true))
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1)
                    .padding(.horizontal, 15)
                    .frame(height: 32)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.tint(peachTint.opacity(0.76)).interactive(), in: .capsule)
                .glassControlRim(intensity: 1.0)
                .elasticPull()
            }
        }
    }

    private func orbitalActionBar(
        available: [String],
        chosen: String?,
        usableCount: Int,
        installed: Bool
    ) -> some View {
        let bridging = actionsBridging && !reduceMotion
        return GlassEffectContainer(spacing: bridging ? 24 : 5) {
            HStack(spacing: bridging ? 3 : 8) {
                if !actionsExpanded {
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
                                .foregroundStyle(.white.opacity(0.78))
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .shadow(color: .black.opacity(0.38), radius: 1)
                        .padding(.horizontal, 13)
                        .frame(height: 32)
                        .contentShape(Capsule())
                    }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(smokedGlass).interactive(), in: .capsule)
                    .glassControlRim(intensity: 0.9)
                    .glassEffectID("desktop-model-pill", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()

                    Button { Task { await viewModel.reloadRoutes(force: true) } } label: {
                        let hasExclusions = usableCount < viewModel.routes.count + viewModel.removed.count
                        let total = viewModel.routes.count + viewModel.removed.count
                        HStack(spacing: 5) {
                            Image(systemName: viewModel.verifyingRoutes ? "arrow.trianglehead.2.clockwise" : "checkmark.shield")
                                .font(.system(size: 11, weight: .semibold))
                            Text(viewModel.verifyingRoutes ? "校验中" : (viewModel.isOffline ? "离线" : (hasExclusions ? "\(usableCount)/\(total)" : "校验线路")))
                                .font(FontPalette.sans(size: 12, medium: true))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .shadow(color: .black.opacity(0.38), radius: 1)
                        .padding(.horizontal, 13)
                        .frame(height: 32)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(smokedGlass).interactive(), in: .capsule)
                    .glassControlRim(intensity: 0.9)
                    .glassEffectID("desktop-probe-pill", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .disabled(viewModel.verifyingRoutes)

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.22)) {
                            importing = true
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .shadow(color: .black.opacity(0.38), radius: 1)
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(smokedGlass).interactive(), in: .circle)
                    .glassControlRim(intensity: 0.9)
                    .glassEffectID("desktop-add-orb", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()

                    Spacer(minLength: 4)
                } else {
                    Spacer(minLength: 4)

                    Button {
                        notice = nil
                        refresh(animated: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                                .rotationEffect(.degrees(refreshSpin))
                            Text("刷新状态")
                                .font(FontPalette.sans(size: 11.5, medium: true))
                        }
                        .foregroundStyle(.white.opacity(0.96))
                        .shadow(color: .black.opacity(0.38), radius: 1)
                        .padding(.horizontal, 13)
                        .frame(height: 33)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.tint(smokedGlass).interactive(), in: .capsule)
                    .glassControlRim(intensity: 0.95)
                    .glassEffectID("desktop-act-refresh", in: toolbarGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()

                    if installed {
                        Button {
                            stageChoice(DesktopChoice(
                                icon: "person.crop.circle",
                                title: "官方登录",
                                detail: "退出并重启 Claude",
                                host: nil,
                                isDestructive: false,
                                action: .official
                            ))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 12, weight: .medium))
                                Text("官方登录")
                                    .font(FontPalette.sans(size: 11.5, medium: true))
                            }
                            .foregroundStyle(.white.opacity(0.96))
                            .shadow(color: .black.opacity(0.38), radius: 1)
                            .padding(.horizontal, 13)
                            .frame(height: 33)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(smokedGlass).interactive(), in: .capsule)
                        .glassControlRim(intensity: 0.95)
                        .glassEffectID("desktop-act-official", in: toolbarGlassNS)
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
                                isDestructive: true,
                                action: .restore
                            ))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 11.5, weight: .medium))
                                Text("恢复原配置")
                                    .font(FontPalette.sans(size: 11.5, medium: true))
                            }
                            .foregroundStyle(.white.opacity(0.96))
                            .shadow(color: .black.opacity(0.38), radius: 1)
                            .padding(.horizontal, 13)
                            .frame(height: 33)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.clear.tint(smokedGlass).interactive(), in: .capsule)
                        .glassControlRim(intensity: 0.95)
                        .glassEffectID("desktop-act-restore", in: toolbarGlassNS)
                        .glassEffectTransition(.matchedGeometry)
                        .elasticPull()
                    }
                }

                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.28)) {
                        actionsExpanded.toggle()
                    }
                } label: {
                    Image(systemName: actionsExpanded ? "xmark" : "ellipsis")
                        .font(.system(size: actionsExpanded ? 11 : 12.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.96))
                        .shadow(color: .black.opacity(0.38), radius: 1)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 33, height: 33)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .clear.tint(actionsExpanded ? peachTint.opacity(0.72) : smokedGlass).interactive(),
                    in: .circle
                )
                .glassControlRim(intensity: 0.95)
                .glassEffectID("desktop-more-orb", in: toolbarGlassNS)
                .glassEffectTransition(.matchedGeometry)
                .elasticPull()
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
                            Text(showAllRoutes ? "收起" : "\(viewModel.routes.count)")
                                .font(FontPalette.sans(size: 12, medium: true))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 13)
                        .frame(height: 38)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        .clear.tint(showAllRoutes ? peachTint.opacity(0.70) : smokedGlass).interactive(),
                        in: .capsule
                    )
                    .glassControlRim(intensity: 0.9)
                    .glassEffectID("dock-all-routes", in: dockGlassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                }
            }
            .padding(5)
            .background(Color.black.opacity(0.28), in: Capsule())
            .glassControlRim(intensity: 0.75)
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
                    icon: "person.crop.circle",
                    title: "官方登录",
                    detail: "退出并重启 Claude",
                    host: nil,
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
            .foregroundStyle(.white.opacity(isActive ? 0.98 : 0.90))
            .shadow(color: .black.opacity(0.35), radius: 1)
            .padding(.horizontal, isActive ? 15 : 0)
            .frame(minWidth: 38)
            .frame(height: 38)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(
            .clear.tint(isActive ? peachTint.opacity(0.76) : smokedGlass).interactive(),
            in: .capsule
        )
        .glassControlRim(intensity: isActive ? 1.0 : 0.8)
        .glassEffectID(item.id, in: dockGlassNS)
        .glassEffectTransition(.matchedGeometry)
        .elasticPull()
        .disabled(isDockItemDisabled(installed: installed))
    }

    private func inlineConfirmStrip(_ choice: DesktopChoice) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: choice.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(choice.isDestructive ? Color.orange : peachTint)
                    Text(choice.title)
                        .font(FontPalette.sans(size: 12.5, medium: true))
                        .foregroundStyle(.white.opacity(0.96))
                        .lineLimit(1)
                    if let detail = choice.detail {
                        Text(detail)
                            .font(FontPalette.mono(size: 11))
                            .foregroundStyle(.white.opacity(0.70))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                }
                .padding(.horizontal, 13)
                .frame(height: 34)
                .glassEffect(.clear.tint(smokedGlass), in: .capsule)
                .glassControlRim(intensity: 0.9)
                .help(choice.host ?? choice.title)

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
                    .shadow(color: .black.opacity(0.35), radius: 1)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .clear.tint((choice.isDestructive ? Color.orange : peachTint).opacity(0.76)).interactive(),
                    in: .capsule
                )
                .glassControlRim(intensity: 1.0)
                .elasticPull()

                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.12)) {
                        pendingChoice = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.94))
                        .shadow(color: .black.opacity(0.35), radius: 1)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.tint(smokedGlass).interactive(), in: .circle)
                .glassControlRim(intensity: 0.9)
                .elasticPull()
            }
        }
    }

    private func glassRoutesGrid(chosen: String?) -> some View {
        Group {
            if viewModel.routes.isEmpty {
                feedbackGlassPill(
                    icon: !viewModel.fetchedRoutes || viewModel.verifyingRoutes ? "arrow.triangle.2.circlepath" : "plus.circle",
                    tint: peachTint,
                    text: !viewModel.fetchedRoutes || viewModel.verifyingRoutes ? "正在校验共享线路…" : "点击上方 ＋ 导入线路",
                    dismissible: false,
                    spinning: !viewModel.fetchedRoutes || viewModel.verifyingRoutes
                )
            } else {
                GlassEffectContainer(spacing: 8) {
                    LazyVGrid(columns: [GridItem(.flexible(minimum: 100), spacing: 8), GridItem(.flexible(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(viewModel.routes) { route in
                            tile(route, chosen)
                        }
                    }
                }
            }
        }
    }

    private func isDockItemDisabled(installed: Bool) -> Bool {
        viewModel.verifyingRoutes || !installed || status == nil
    }

    private func handleRouteTap(_ route: RouteEntry, chosen: String?) {
        switch Result(catching: { try connection(route, chosen) }) {
        case .failure(let error):
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { pendingChoice = nil }
            showNotice(route.name + " · " + error.localizedDescription, isError: true)
        case .success(let gateway):
            stageChoice(DesktopChoice(
                icon: "bolt.horizontal.fill",
                title: route.name,
                detail: ModelCatalog.formatDisplayName(gateway.models[0]),
                host: gateway.url,
                isDestructive: false,
                action: .route(gateway, id: route.id, name: route.name)
            ))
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
                .foregroundStyle(.white.opacity(0.92))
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
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .glassEffect(.clear.tint(Color.black.opacity(0.38)), in: .capsule)
        .glassControlRim(color: tint, intensity: 0.7)
    }

    private func connection(_ route: RouteEntry, _ chosen: String?) throws -> DesktopGateway {
        let base = try gateway(route)
        guard let chosen else { return base }
        guard base.models.contains(chosen), let resolved = viewModel.resolvedRoutesByID[route.id] else {
            throw DesktopIssue("不支持所选模型")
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
            HStack(spacing: 6) {
                if current {
                    Circle()
                        .fill(peachTint)
                        .frame(width: 6, height: 6)
                }
                Text(route.name)
                    .font(FontPalette.sans(size: 12.5, medium: true))
                    .foregroundStyle(gateway == nil ? theme.warmInk.opacity(0.84) : .white.opacity(0.95))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let gateway {
                    Text(ModelCatalog.formatDisplayName(gateway.models[0]))
                        .font(FontPalette.serif(size: 12, display: false))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                } else {
                    Text(paused ? "已暂停" : "不兼容")
                        .font(FontPalette.sans(size: 11, medium: true))
                        .foregroundStyle(Color(red: 0.72, green: 0.29, blue: 0.18))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background {
            if gateway == nil {
                Capsule().fill(Color(red: 0.935, green: 0.916, blue: 0.875).opacity(0.92))
            }
        }
        .glassEffect(
            gateway == nil
                ? .identity
                : .clear.tint(current ? peachTint.opacity(0.72) : smokedGlass).interactive(),
            in: .capsule
        )
        .overlay {
            Capsule()
                .strokeBorder(gateway == nil ? Color.black.opacity(0.12) : .white.opacity(0.18), lineWidth: 0.65)
                .allowsHitTesting(false)
        }
        .elasticPull(limit: 8)
        .disabled(viewModel.verifyingRoutes || (gateway != nil && (desktopURL == nil || status == nil)))
        .help(route.host)
    }
}
