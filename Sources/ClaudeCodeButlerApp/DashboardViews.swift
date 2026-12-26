import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI

struct MainDashboardView: View {
    let viewModel: ButlerViewModel
    let collapse: () -> Void
    let onToggleWide: (Bool) -> Void
    var onAppearanceChange: () -> Void = {}
    var onDashboardHeight: (CGFloat?) -> Void = { _ in }
    @State private var desktopHeight: CGFloat = 0
    @State private var terminalHeight: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var viewportHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var theme: ThemePalette {
        let pack = viewModel.dashboardTheme
        let finish = viewModel.activeSafeguards == nil && pack?.layout?.native != true ? pack?.finish(system: systemScheme) : nil
        return ThemePalette(appearance: appearance, finish: finish)
    }
    @Environment(\.colorScheme) private var systemScheme
    private var appearance: PanelAppearance { viewModel.preferences.panelAppearance }

    private var contentHeight: CGFloat? {
        // Observe geometry even during initial discovery. The last session refresh
        // may change only the label, leaving the measured height unchanged.
        let height = viewModel.desktopSelected ? desktopHeight : terminalHeight
        guard height > 0,
              viewModel.activeSafeguards == nil else { return nil }
        return height
    }

    private var panelBackdrop: some View {
        let liquid = appearance == .liquid
        return LinearGradient(stops: [
            .init(color: liquid ? Color(red: 0.16, green: 0.10, blue: 0.07).opacity(0.64) : .black.opacity(0.52), location: 0),
            .init(color: .black.opacity(liquid ? 0.31 : 0.23), location: 0.26),
            .init(color: .black.opacity(liquid ? 0.24 : 0.23), location: 0.77),
            .init(color: liquid ? Color(red: 0.15, green: 0.09, blue: 0.055).opacity(0.67) : .black.opacity(0.50), location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .background(reduceTransparency ? theme.espresso : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .allowsHitTesting(false)
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ZStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L(viewModel.config.displayName, "Claude Code Butler"))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(appearance.usesMacControls && appearance != .paper ? Color.primary : .white.opacity(0.96))
                            .shadow(color: .black.opacity(appearance.usesMacControls ? 0 : 0.45), radius: 2, y: 0.5)
                        Spacer()
                        if let release = viewModel.availableUpdate {
                            updateBadge(release: release)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(height: 24)
                                .transition(.opacity)
                        }
                        Button(action: collapse) {
                            Image(systemName: viewModel.panelEdge.collapseSymbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(appearance.usesMacControls ? Color.primary : .white.opacity(0.94))
                                .shadow(color: .black.opacity(appearance.usesMacControls ? 0 : 0.55), radius: 1)
                                .frame(width: 36, height: 24)
                        }
                        .modifier(PanelIconButton())
                        .accessibilityLabel(L("收起", "Collapse"))
                        .keyboardShortcut(.escape, modifiers: [])
                    }

                    ScrollView {
                        Group {
                            if let payload = viewModel.activeSafeguards {
                                SafeguardsReportView(payload: payload) {
                                    withAnimation(.spring(duration: 0.28, bounce: 0.12)) {
                                        viewModel.activeSafeguards = nil
                                    }
                                    onToggleWide(false)
                                }
                                .id("safeguards-top")
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                                    removal: .opacity
                                ))
                            } else if viewModel.desktopSelected {
                                DesktopDashboard(
                                    viewModel: viewModel,
                                    onOpenSafeguards: { payload in
                                        withAnimation(.spring(duration: 0.30, bounce: 0.12)) {
                                            viewModel.activeSafeguards = payload
                                        }
                                        onToggleWide(true)
                                    },
                                    revealControls: {
                                        DispatchQueue.main.async {
                                            guard desktopHeight > viewportHeight + 1 else { return }
                                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                                scrollProxy.scrollTo("desktop-controls", anchor: .bottom)
                                            }
                                        }
                                    }
                                )
                                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { desktopHeight = $0 }
                                    .id("desktop-routes")
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.99, anchor: .top)),
                                        removal: .opacity
                                    ))
                            } else {
                                VStack(alignment: .leading, spacing: 9) {
                                    if let layout = viewModel.dashboardTheme?.layout,
                                       layout.terminal != DashboardLayout().terminal || !layout.paired || layout.gap != 9 {
                                        arrangedCards(layout)
                                    } else {
                                        terminalRoutes
                                        dashboardCards
                                    }
                                }
                                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { terminalHeight = $0 }
                                .transition(.asymmetric(
                                    insertion: .opacity,
                                    removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                                ))
                            }
                        }
                    }
                    .contentMargins(.horizontal, 1, for: .scrollContent)
                    .defaultScrollAnchor(.top, for: .initialOffset)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height.rounded()
                    } action: { height in
                        guard abs(viewportHeight - height) > 1 else { return }
                        viewportHeight = height
                    }

                    HStack(spacing: 8) {
                        if viewModel.activeSafeguards == nil {
                            clientSwitch
                        }
                        Spacer()
                        if viewModel.activeSafeguards == nil {
                            settingsButton
                        } else {
                            Color.clear.frame(width: 30, height: 30)
                        }
                        Button { NSApplication.shared.terminate(nil) } label: {
                            Image(systemName: "power")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(appearance.usesMacControls ? Color.primary : .white.opacity(0.94))
                                .shadow(color: .black.opacity(appearance.usesMacControls ? 0 : 0.55), radius: 1)
                                .frame(width: 30, height: 30)
                        }
                        .modifier(PanelIconButton())
                        .accessibilityLabel(L("退出 \(viewModel.config.displayName)", "Quit Claude Code Butler"))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background {
                    if viewModel.activeSafeguards == nil {
                        if appearance.usesMacControls {
                            MacPanelBackdrop().clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                        } else { panelBackdrop }
                        if let finish = theme.finish {
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .fill(finish.tint.opacity(finish.strength * 0.72))
                                .allowsHitTesting(false)
                        }
                    }
                }

            }
            .environment(\.panelAppearance, appearance)
            .environment(\.panelPalette, theme)
            .onChange(of: appearance) { _, _ in onAppearanceChange() }
            .environment(\.colorScheme, appearance.scheme(system: systemScheme))
            .onChange(of: viewModel.activeSafeguards != nil) { _, showingReport in
                guard showingReport else { return }
                DispatchQueue.main.async {
                    scrollProxy.scrollTo("safeguards-top", anchor: .top)
                }
            }
            .modifier(UpdatePresentation(model: viewModel, inWorkspace: false))
            .sheet(item: Binding(get: { viewModel.balanceRoute }, set: { viewModel.balanceRoute = $0 })) { route in
                BalanceSheet(owner: viewModel, route: route)
                    .panelTheme(appearance, system: systemScheme)
            }
            .task(id: viewModel.dashboardReady) {
                guard viewModel.dashboardReady else { return }
                Task { await viewModel.refreshModelCatalog() }
                await viewModel.reloadRoutes(force: false)
                while !Task.isCancelled {
                    await viewModel.refreshUsage()
                    guard !Task.isCancelled else { return }
                    await viewModel.refreshSessions()
                    do { try await Task.sleep(for: .seconds(15)) } catch { return }
                }
            }
        }
        .task(id: contentHeight) {
            let height = contentHeight
            if height != nil && !viewModel.desktopSelected {
                // Coalesce the route, chart and session updates into one resize.
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            onDashboardHeight(height)
        }
    }

    private var terminalRoutes: some View {
        RoutesDashboardCard(
            viewModel: viewModel,
            onOpenSafeguards: { payload in
                withAnimation(.spring(duration: 0.30, bounce: 0.12)) {
                    viewModel.activeSafeguards = payload
                }
                onToggleWide(true)
            }
        )
        .id("terminal-routes")
    }

    private func arrangedCards(_ layout: DashboardLayout) -> some View {
        VStack(alignment: .leading, spacing: CGFloat(layout.gap)) {
            ForEach(layout.rows(showQuota: viewModel.preferences.showQuota)) { row in
                if let second = row.second {
                    HStack(alignment: .top, spacing: CGFloat(layout.gap)) {
                        block(row.id).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        block(second).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }.fixedSize(horizontal: false, vertical: true)
                } else {
                    block(row.id).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private func block(_ item: PanelBlock) -> some View {
        switch item {
        case .routes: terminalRoutes
        case .quota: DashboardQuotaCard(model: viewModel)
        case .usage: UsageDashboardCard(viewModel: viewModel, contentOpacity: 1, fusing: false, borderOpacity: 1)
        case .models: ModelsDashboardCard(viewModel: viewModel, contentOpacity: 1, fusing: false, borderOpacity: 1)
        case .sessions: SessionsDashboardCard(viewModel: viewModel, contentOpacity: 1, fusing: false, borderOpacity: 1)
        case .controls: EmptyView()
        }
    }

    private var dashboardCards: some View {
        GlassEffectContainer(spacing: 7) {
            VStack(alignment: .leading, spacing: 9) {
                if viewModel.preferences.showQuota {
                    DashboardQuotaCard(model: viewModel)
                }
                UsageDashboardCard(viewModel: viewModel, contentOpacity: 1, fusing: false, borderOpacity: 1)
                HStack(alignment: .top, spacing: 9) {
                    ModelsDashboardCard(viewModel: viewModel, contentOpacity: 1, fusing: false, borderOpacity: 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    SessionsDashboardCard(viewModel: viewModel, contentOpacity: 1, fusing: false, borderOpacity: 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var clientSwitch: some View {
        let selection = Binding<Bool>(
            get: { viewModel.desktopSelected },
            set: { desktop in
                guard desktop != viewModel.desktopSelected else { return }
                viewModel.preferences.useDesktop = desktop
                viewModel.savePreferences()
            }
        )
        return SlidingGlassTrack(
            theme: theme,
            selection: selection,
            items: [(false, L("终端", "Terminal")), (true, L("桌面", "Desktop"))],
            useSystemFont: true
        )
        .background(.black.opacity(appearance.usesMacControls ? 0 : 0.24), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(.white.opacity(appearance.usesMacControls ? 0 : 0.16), lineWidth: 0.65)
                .allowsHitTesting(false)
        )
        .help(appearance.usesMacControls ? L("点按切换终端和桌面", "Switch between Terminal and Desktop") : L("滑动或点按切换 终端 / 桌面 模式", "Swipe or click to switch modes"))
        .disabled(viewModel.switchingDesktop)
        .opacity(viewModel.switchingDesktop ? 0.55 : 1)
    }

    private var settingsButton: some View {
        Button { viewModel.openSettings?() } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(appearance.usesMacControls ? Color.primary : .white.opacity(0.95))
                .shadow(color: .black.opacity(appearance.usesMacControls ? 0 : 0.45), radius: 1)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background {
            if appearance.usesMacControls { MacControlFace(pressed: false) }
        }
        .glassEffect(appearance.usesMacControls ? .identity : .clear.tint(Color.black.opacity(0.30)).interactive(), in: .circle)
        .elasticPull()
        .transformEnvironment(\.colorScheme) { if !appearance.usesMacControls { $0 = .dark } }
        .accessibilityLabel(L("打开 App 设置", "Open App Settings"))
        .help(L("打开 App 设置（⌘,）", "Open App Settings (⌘,)"))
    }

    private func updateBadge(release: UpdateRelease) -> some View {
        Button { viewModel.showUpdateSheet = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.mint)
                Text(L("已检测到新版本", "Update available"))
                    .font(FontPalette.sans(size: 11.5, medium: true))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .contentShape(Capsule())
        }
        .buttonStyle(GlassControlButtonStyle(tint: Color.mint.opacity(0.16)))
        .elasticPull(limit: 4)
        .help(L("查看更新：\(release.title)", "View update: \(release.title)"))
        .accessibilityLabel(L("查看新版 v\(release.version) 的更新说明", "Release notes for v\(release.version)"))
    }

}

struct RouteGrid<Content: View>: View {
    @Environment(\.panelAppearance) private var appearance
    @ViewBuilder let content: () -> Content

    var body: some View {
        let column = GridItem(.flexible(minimum: 100), spacing: appearance.columnGap)
        LazyVGrid(columns: [column, column], spacing: appearance.rowGap, content: content)
            .padding(appearance.routeInsets)
    }
}

struct RoutesToolbar<Model: View, Check: View>: View {
    let viewModel: ButlerViewModel
    @Binding var isImporting: Bool
    var showsTitle = true
    @ViewBuilder let model: () -> Model
    @ViewBuilder let check: () -> Check
    @Namespace private var routeGlassNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var importSeparated = false
    @Environment(\.panelPalette) private var theme

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            if isImporting {
                RouteImportGlassBar(viewModel: viewModel, glassNS: routeGlassNS, separated: importSeparated) {
                    isImporting = false
                }
            } else {
                HStack(spacing: 7) {
                    if showsTitle {
                        Image(systemName: "asterisk").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.terracotta)
                        Text("Routes").font(FontPalette.serif(size: 14, display: false, medium: true)).foregroundStyle(theme.primaryText)
                            .shadow(color: .black.opacity(theme.macControls ? 0 : 0.62), radius: 1.6, y: 0.7)
                            .contextMenu {
                                Button(L("Claude 官方 · 账户与订阅…", "Claude Account & Plan…")) { viewModel.openAccount?() }
                            }
                            .help(L("右键查看 Claude 官方账户与订阅", "Right-click for account and subscription"))
                    }

                    if viewModel.preferences.panelAppearance.usesMacControls {
                        Button { isImporting = true } label: {
                            Image(systemName: "plus").frame(width: 26, height: 24)
                        }
                        .modifier(RouteToolbarButton())
                        .accessibilityLabel(L("导入线路", "Import route"))
                    } else {
                        RouteAddButton(glassNS: routeGlassNS) { isImporting = true }
                    }
                    Spacer()

                    model()
                    check()
                }
            }
        }
        .frame(minHeight: 36, alignment: .top)
        .controlSize(.small)
        .animation(reduceMotion ? nil : .spring(duration: 0.49, bounce: 0.24), value: isImporting)
        .task(id: isImporting) {
            guard isImporting else { importSeparated = false; return }
            guard !reduceMotion else { importSeparated = true; return }
            try? await Task.sleep(for: .milliseconds(205))
            guard !Task.isCancelled, isImporting else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.46)) { importSeparated = true }
        }
    }
}

struct RouteCheckButton: View {
    let viewModel: ButlerViewModel
    let usableCount: Int
    @Environment(\.panelPalette) private var theme

    var body: some View {
        Button { Task { await viewModel.reloadRoutes(force: true) } } label: {
            let hasExclusions = usableCount < viewModel.routes.count + viewModel.removed.count
            let total = viewModel.routes.count + viewModel.removed.count
            HStack(spacing: 4) {
                Image(systemName: viewModel.verifyingRoutes ? "arrow.trianglehead.2.clockwise" : "checkmark.shield")
                    .font(.system(size: 10, weight: .semibold))
                Text(viewModel.verifyingRoutes ? L("校验中…", "Checking…") : (viewModel.isOffline ? L("离线", "Offline") : (hasExclusions ? L("可用 · \(usableCount)/\(total)", "Ready · \(usableCount)/\(total)") : L("校验", "Check"))))
                    .font(FontPalette.sans(size: 12)).monospacedDigit().contentTransition(.numericText())
            }
            .foregroundStyle(theme.primaryText)
            .shadow(color: .black.opacity(theme.macControls ? 0 : 0.40), radius: 1.4, y: 0.5)
            .padding(.horizontal, 9).padding(.vertical, 3.5)
        }
        .modifier(RouteToolbarButton())
        .elasticPull()
        .disabled(viewModel.verifyingRoutes)
    }
}

private struct RoutesDashboardCard: View {
    let viewModel: ButlerViewModel
    let onOpenSafeguards: (SafeguardsPayload) -> Void

    @State private var showModelPicker = false
    @State private var isImporting = false
    @State private var checkedCLI = false

    @Environment(\.panelPalette) private var theme

    private var discoveredModels: [String] {
        var set = Set<String>()
        for route in viewModel.routes {
            set.formUnion(route.supportedModels)
            set.formUnion(route.models)
        }
        return set.sorted()
    }

    private var modelRouteCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for route in viewModel.routes {
            var routeModels = Set<String>()
            for raw in route.supportedModels {
                let clean = ModelCatalog.strippingContextSuffix(raw)
                if !clean.isEmpty { routeModels.insert(clean) }
            }
            for modelID in routeModels {
                counts[modelID, default: 0] += 1
            }
        }
        return counts
    }

    var body: some View {
        let activeBanMap = viewModel.activeBanMap()
        let usableCount = viewModel.routes.count - activeBanMap.count

        VStack(alignment: .leading, spacing: 8) {
            RoutesToolbar(viewModel: viewModel, isImporting: $isImporting) {
                Button { showModelPicker.toggle() } label: {
                    HStack(spacing: 4.5) {
                        if viewModel.preferences.enable1M {
                            Circle().fill(theme.terracotta).frame(width: 5, height: 5)
                        }
                        Text(viewModel.currentModelTriggerLabel)
                            .font(FontPalette.serif(size: 12.5, display: false, medium: true))
                            .lineLimit(1).minimumScaleFactor(0.9)
                        if viewModel.preferences.enable1M {
                            Text("· 1M").font(FontPalette.mono(size: 10.5, medium: true))
                        }
                        Spacer(minLength: 3)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.secondaryText)
                    }
                    .foregroundStyle(theme.primaryText)
                    .shadow(color: .black.opacity(theme.macControls ? 0 : 0.40), radius: 1.4, y: 0.5)
                    .padding(.horizontal, 10).padding(.vertical, 3.5).frame(width: 152)
                }
                .modifier(RouteToolbarButton())
                .elasticPull()
                .popover(isPresented: $showModelPicker, arrowEdge: .bottom) {
                    ModelPickerPopover(
                        catalog: viewModel.modelCatalog,
                        discoveredModels: discoveredModels,
                        routeCounts: modelRouteCounts,
                        useModernStyle: viewModel.preferences.modelPickerStyle == "modern",
                        selectedFamily: Binding(get: { viewModel.preferences.selectedFamily }, set: { viewModel.preferences.selectedFamily = $0 }),
                        selectedModel: Binding(get: { viewModel.preferences.selectedModel }, set: { viewModel.preferences.selectedModel = $0 }),
                        enable1M: Binding(get: { viewModel.preferences.enable1M }, set: { viewModel.preferences.enable1M = $0 }),
                        onChanged: { viewModel.savePreferences() }
                    )
                }
                .help(L("选择 Claude 模型与 1M 上下文窗口", "Choose Claude model and 1M context"))
            } check: {
                RouteCheckButton(viewModel: viewModel, usableCount: usableCount)
                    .rightClickAction {
                        onOpenSafeguards(SafeguardsPayload(
                            routes: viewModel.routes,
                            removed: viewModel.removed,
                            activeBans: activeBanMap,
                            selectedModelLabel: viewModel.currentModelTriggerLabel,
                            enable1M: viewModel.preferences.enable1M
                        ))
                    }
                    .help(L("左键刷新校验 · 右键展开风控报告", "Click to check routes. Right-click for the safety report."))
            }

            if viewModel.routes.isEmpty {
                if !isImporting {
                    emptyOnboarding
                        .shadow(color: .black.opacity(theme.macControls ? 0 : 0.48), radius: 1.3, y: 0.5)
                }
            } else {
                RouteGrid {
                    ForEach(Array(viewModel.routes.enumerated()), id: \.element.id) { idx, route in
                        let shownModel = ModelCatalog.formatDisplayName(viewModel.activeModelOverride ?? route.model)
                        RouteTileButton(
                            owner: viewModel,
                            theme: theme,
                            route: route,
                            modelLabel: shownModel,
                            tileIndex: idx,
                            shows1M: viewModel.preferences.enable1M || (viewModel.activeModelOverride == nil && ModelCatalog.has1MSuffix(route.model)),
                            ban: activeBanMap[route.id],
                            disabled: viewModel.isOpeningRoute,
                            onLaunch: { viewModel.launch(route) },
                            onContinue: { viewModel.launch(route, continueSession: true) },
                            onChooseFolder: { viewModel.chooseFolderAndLaunch(route) },
                            onLaunchDirectory: { dir in
                                viewModel.recordRecentDirectory(dir)
                                viewModel.launch(route, directory: dir)
                            },
                            recentDirectories: viewModel.recentDirectories,
                            onToggleBan: { viewModel.toggleManualBan(for: route) },
                            onDeleteManaged: route.source == .managed ? {
                                Task { await viewModel.deleteManagedRoute(id: route.id) }
                            } : nil
                        )
                    }
                }
                if usableCount == 0 {
                    Text(L("当前全部线路已暂停，请点击右上角「校验」刷新，或切换模型 / 关闭 1M。", "All routes paused. Check routes, change models or disable 1M."))
                        .font(FontPalette.sans(size: 11.5, medium: true)).foregroundStyle(theme.terracotta)
                }
            }

            if let error = viewModel.routeError {
                Text(error).font(FontPalette.sans(size: 11.5)).foregroundStyle(theme.terracotta)
            }
        }
        .butlerCrystalCard(theme)
    }

    private var emptyOnboarding: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !viewModel.fetchedRoutes || viewModel.verifyingRoutes {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("正在逐一校验线路及模型兼容性…", "Checking routes and models…"))
                        .font(FontPalette.sans(size: 12.5)).foregroundStyle(theme.secondaryText)
                }
            } else {
                let missingCLI = viewModel.claudeExecutablePath == nil
                Text(missingCLI ? L("先安装 Claude Code，再接入线路", "Install Claude Code to start") : L("Claude Code 已就绪，导入第一条线路", "Claude Code is ready"))
                    .font(FontPalette.serif(size: 15, display: false, medium: true))
                    .foregroundStyle(theme.primaryText)
                if missingCLI {
                    Text(L("未找到 claude 命令。请按官方说明安装，完成后点击「重新检测」。", "Install the claude command, then click Check Again."))
                        .font(FontPalette.sans(size: 12))
                        .foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button {
                            if let url = URL(string: L("https://code.claude.com/docs/zh-CN/setup", "https://code.claude.com/docs/en/setup")) {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(L("查看官方安装指南", "Installation guide"), systemImage: "arrow.up.right.square")
                                .padding(.horizontal, 12).padding(.vertical, 6)
                        }
                        .buttonStyle(ButlerGlassActionStyle(highlight: true))
                        Button {
                            viewModel.claudeExecutablePath = ClaudeLauncher.findExecutable()
                            checkedCLI = true
                        } label: {
                            Label(L("重新检测", "Check Again"), systemImage: "arrow.clockwise")
                                .padding(.horizontal, 12).padding(.vertical, 6)
                        }
                        .buttonStyle(ButlerGlassActionStyle(highlight: false))
                    }
                    .font(FontPalette.sans(size: 12, medium: true))
                    .foregroundStyle(theme.primaryText)
                    if checkedCLI {
                        Text(L("仍未找到。请在终端运行 claude --version 确认安装，或先导入线路。", "Still missing. Run claude --version in Terminal or import a route."))
                            .font(.caption).foregroundStyle(theme.primaryText)
                    }
                    Divider()
                }
                Text(L("粘贴服务商提供的接口地址与 API Key，支持 JSON、export 或 curl。密钥存入本机钥匙串。", "Paste your endpoint and API key as JSON, export or curl. Keys stay in Keychain."))
                    .font(FontPalette.sans(size: 12))
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button { isImporting = true } label: {
                    Label(missingCLI ? L("先导入线路", "Import anyway") : L("导入第一条线路", "Import first route"), systemImage: "plus")
                        .font(FontPalette.sans(size: 12, medium: true))
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .buttonStyle(ButlerGlassActionStyle(highlight: !missingCLI))
                .elasticPull()
            }
        }
        .padding(.vertical, 4)
    }
}

private struct UsageDashboardCard: View {
    private enum Metric: String { case calls, tokens, cost }
    @State private var editingRates = false
    @State private var activitySaveFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let viewModel: ButlerViewModel
    let contentOpacity: Double
    let fusing: Bool
    let borderOpacity: Double
    @State private var metric: Metric = .calls
    @State private var daysShown = 30
    @State private var hoveredDetail: String?
    @Environment(\.panelPalette) private var theme

    var body: some View {
        let titleFont = FontPalette.sans(size: 12)
        let heroFont = theme.appearance == .graphite ? FontPalette.mono(size: 22) : FontPalette.serif(size: 23, display: true)
        let monoFont = FontPalette.mono(size: 11.5)

        Group {
            if let usage = viewModel.claudeUsage {
                let slice = Array(usage.days.suffix(daysShown))
                let pricing = viewModel.preferences.pricing
                let estimate = pricing.estimate(slice)
                let periodCalls = slice.reduce(0) { $0 + $1.totals.calls }
                let periodTokens = slice.reduce(0) { $0 + $1.totals.tokens }

                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top, spacing: 10) {
                        HStack(spacing: 24) {
                            metricButton(.calls, title: L("近 \(daysShown) 天调用", "Calls · \(daysShown) days"), value: periodCalls.formatted(), titleFont: titleFont, heroFont: heroFont)
                            metricButton(.tokens, title: L("Token 消耗", "Tokens"), value: compactCount(periodTokens), titleFont: titleFont, heroFont: heroFont)
                            metricButton(.cost, title: L("预估费用", "Est. cost"),
                                         value: estimate.map(pricing.money) ?? L("价格管理 ↗", "Pricing ↗"),
                                         titleFont: titleFont, heroFont: estimate == nil ? FontPalette.sans(size: 13, medium: true) : heroFont,
                                         needsRates: estimate == nil)
                                .help(L("全部线路 · 点击查看趋势，再次点击编辑单价", "All routes · Click for trend, click again to edit rates"))
                                .contextMenu {
                                    Button(L("价格管理…", "Manage pricing…")) { editingRates = true }
                                }
                        }
                        Spacer(minLength: 6)
                        HStack(spacing: 7) {
                            SlidingGlassTrack(theme: theme, selection: $daysShown, items: [(7, L("7天", "7d")), (30, L("30天", "30d"))])
                            activityToggle
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if let hoveredDetail {
                                Text(hoveredDetail).font(monoFont).foregroundStyle(theme.secondaryText)
                                    .monospacedDigit().fixedSize().offset(y: 17).allowsHitTesting(false)
                            }
                        }
                    }

                    DailyUsageChart(
                        title: metric == .cost ? L("每日预估费用", "Daily estimated cost") : metric == .calls ? L("每天调用次数", "Daily calls") : L("每天 Token 用量", "Daily tokens"),
                        days: slice.map { day in
                            if metric == .cost {
                                let value = pricing.estimate([day])
                                return .init(date: day.date, value: value, label: value.map(pricing.money) ?? "—")
                            }
                            if metric == .calls {
                                return .init(date: day.date, value: day.totals.calls == 0 ? nil : Double(day.totals.calls), label: L("\(day.totals.calls.formatted()) 次 · \(compactCount(day.totals.tokens))", "\(day.totals.calls.formatted()) calls · \(compactCount(day.totals.tokens))"))
                            }
                            return .init(date: day.date, value: day.totals.tokens == 0 ? nil : Double(day.totals.tokens), label: L("\(compactCount(day.totals.tokens)) · \(day.totals.calls.formatted()) 次", "\(compactCount(day.totals.tokens)) · \(day.totals.calls.formatted()) calls"))
                        },
                        emptyMessage: L("这段时间没有调用记录。", "No calls in this period."),
                        wholeNumbers: metric == .calls,
                        plotHeight: 82,
                        barColor: theme.terracotta,
                        visualStyle: .init(axisFont: monoFont, labelColor: theme.secondaryText, gridColor: theme.subtleRule, ruleColor: theme.terracotta.opacity(0.65)),
                        onSelectDetail: { hoveredDetail = $0 },
                        axisLabel: { value in metric == .cost ? pricing.money(value) : metric == .calls ? value.formatted(.number.precision(.fractionLength(0))) : compactCount(Int(value.rounded())) }
                    )
                    .id(metric)
                    .onChange(of: daysShown) {
                        hoveredDetail = nil
                        if metric == .cost && estimate == nil { metric = .calls }
                    }
                }
                // Only the trend determines the card's layout, including during a switch.
                .opacity(viewModel.preferences.showActivity ? 0 : 1)
                .allowsHitTesting(!viewModel.preferences.showActivity)
                .accessibilityHidden(viewModel.preferences.showActivity)
                .overlay(alignment: .top) {
                    if viewModel.preferences.showActivity {
                        ActivityHeatmap(days: usage.activity) { activityToggle }
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: viewModel.preferences.showActivity)
                .opacity(contentOpacity)
            } else {
                Label(viewModel.usageReadFinished ? L("未找到本机用量日志", "No local logs") : L("正在读取本机用量…", "Reading usage…"), systemImage: "chart.bar.xaxis")
                    .font(FontPalette.sans(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .opacity(contentOpacity)
            }
        }
        .shadow(color: .black.opacity(theme.macControls ? 0 : 0.50), radius: 1.3, y: 0.55)
        .butlerCrystalCard(theme, tint: theme.trendTint, fusing: fusing, borderOpacity: borderOpacity)
        .alert(L("未能保存图表选择", "Could not save chart selection"), isPresented: $activitySaveFailed) {
            Button(L("好", "OK"), role: .cancel) {}
        }
        .sheet(isPresented: $editingRates) { UsagePricingSheet(owner: viewModel) }
        .onChange(of: viewModel.preferences.pricing) {
            hoveredDetail = nil
            if let usage = viewModel.claudeUsage {
                metric = viewModel.preferences.pricing.estimate(Array(usage.days.suffix(daysShown))) == nil ? .calls : .cost
            }
        }
    }

    private var activityToggle: some View {
        let active = viewModel.preferences.showActivity
        let title = active ? L("返回趋势图", "Back to trends") : L("活跃日历 · 近 8 周", "Activity · 8 weeks")
        return Button {
            hoveredDetail = nil
            do { try viewModel.setActivity(!active) }
            catch { activitySaveFailed = true }
        } label: {
            Image(systemName: active ? "chart.bar.fill" : "calendar")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.primaryText)
                .frame(width: 28, height: 24).contentShape(Rectangle())
        }.buttonStyle(ButlerGlassActionStyle()).help(title).accessibilityLabel(title)
    }

    private func metricButton(_ target: Metric, title: String, value: String, titleFont: Font, heroFont: Font, needsRates: Bool = false) -> some View {
        let active = metric == target
        return Button {
            if target == .cost && (active || needsRates) { editingRates = true; return }
            hoveredDetail = nil
            withAnimation(.snappy(duration: 0.22)) { metric = target }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(titleFont).foregroundStyle(active ? theme.primaryText : theme.secondaryText)
                    if active { Circle().fill(theme.terracotta).frame(width: 4, height: 4) }
                }
                Text(value).font(heroFont).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit().contentTransition(.numericText())
                    .animation(.snappy(duration: 0.30), value: value).foregroundStyle(theme.primaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).elasticPull()
    }
}

private struct ModelsDashboardCard: View {
    let viewModel: ButlerViewModel
    let contentOpacity: Double
    let fusing: Bool
    let borderOpacity: Double
    @Environment(\.panelPalette) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Models").font(FontPalette.serif(size: 14, display: false, medium: true))
            if let usage = viewModel.claudeUsage, !usage.models.isEmpty {
                let rows = usage.models.sorted { $0.value.calls == $1.value.calls ? $0.key < $1.key : $0.value.calls > $1.value.calls }
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(rows.prefix(3), id: \.key) { row in
                        HStack {
                            Text(ModelCatalog.formatDisplayName(row.key))
                                .font(FontPalette.serif(size: 13, display: false, medium: false)).lineLimit(1)
                            Spacer()
                            Text(L("\(row.value.calls.formatted()) 次", "\(row.value.calls.formatted()) calls"))
                                .font(FontPalette.mono(size: 11.5)).foregroundStyle(theme.secondaryText).monospacedDigit()
                        }
                        .help("\(row.key) · \(compactCount(row.value.tokens)) Token")
                    }
                }
            } else {
                Text(viewModel.usageReadFinished ? L("暂无模型记录", "No model history") : L("正在统计…", "Counting…"))
                    .font(FontPalette.sans(size: 13)).foregroundStyle(theme.secondaryText)
            }
        }
        .opacity(contentOpacity)
        .shadow(color: .black.opacity(theme.macControls ? 0 : 0.50), radius: 1.3, y: 0.55)
        .butlerCrystalCard(theme, tint: theme.modelsTint, fillHeight: true, fusing: fusing, borderOpacity: borderOpacity)
    }
}

private struct SessionsDashboardCard: View {
    let viewModel: ButlerViewModel
    let contentOpacity: Double
    let fusing: Bool
    let borderOpacity: Double
    @State private var editing: TerminalSessionInfo?
    @State private var labelDraft = ""
    @State private var hoveredID: String?
    @State private var openingID: String?
    @Environment(\.panelPalette) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Sessions").font(FontPalette.serif(size: 14, display: false, medium: true))
                Spacer()
                if viewModel.sessionsLoading { ProgressView().controlSize(.small) }
            }
            if viewModel.sessions.isEmpty {
                Text(viewModel.sessionsLoading ? L("正在检查 Claude Code…", "Checking Claude Code…") : L("当前没有运行中的会话。", "No active sessions."))
                    .font(FontPalette.sans(size: 13)).foregroundStyle(theme.secondaryText)
            } else if viewModel.sessions.count > 3 {
                ScrollView { listView }.frame(maxHeight: 130).scrollIndicators(.hidden)
            } else {
                listView
            }
            if let message = viewModel.sessionsMessage {
                Text(message).font(FontPalette.sans(size: 11.5)).foregroundStyle(theme.terracotta)
            }
        }
        .opacity(contentOpacity)
        .shadow(color: .black.opacity(theme.macControls ? 0 : 0.50), radius: 1.3, y: 0.55)
        .butlerCrystalCard(theme, tint: theme.sessionsTint, fillHeight: true, fusing: fusing, borderOpacity: borderOpacity)
        .alert(L("给标签页起个名字", "Name this tab"), isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField(L("例如：论文、后端、调试", "e.g. Writing, Backend, Debug"), text: $labelDraft)
            Button(L("保存", "Save")) {
                if let editing { viewModel.setSessionLabel(labelDraft, for: editing.id) }
                editing = nil
            }
            Button(L("取消", "Cancel"), role: .cancel) { editing = nil }
        }
    }

    private var listView: some View {
        VStack(spacing: 0) {
            ForEach(viewModel.sessions) { session in
                let hovered = hoveredID == session.id
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(viewModel.preferences.sessionLabels[session.id] ?? session.toolTitle)
                            .font(FontPalette.sans(size: 13)).lineLimit(1)
                        Text(sessionDetails(session))
                            .font(FontPalette.mono(size: 11.5)).foregroundStyle(theme.secondaryText)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 5)
                    if hovered {
                        Button {
                            labelDraft = viewModel.preferences.sessionLabels[session.id] ?? ""
                            editing = session
                        } label: {
                            Image(systemName: "pencil").font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.secondaryText).frame(width: 22, height: 22)
                        }
                        .buttonStyle(ButlerGlassActionStyle()).elasticPull()
                    }
                    Button {
                        openingID = session.id
                        Task { await viewModel.focusSession(session); openingID = nil }
                    } label: {
                        Label(L("切换", "Switch"), systemImage: "arrow.up.forward").labelStyle(.titleAndIcon)
                            .font(FontPalette.sans(size: 12)).foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 10).padding(.vertical, 3.5)
                    }
                    .buttonStyle(ButlerGlassActionStyle()).elasticPull().disabled(openingID != nil)
                }
                .padding(.vertical, 3).contentShape(Rectangle())
                .onHover { inside in hoveredID = inside ? session.id : (hoveredID == session.id ? nil : hoveredID) }
                if session.id != viewModel.sessions.last?.id { Divider().overlay(theme.subtleRule) }
            }
        }
    }

    private func sessionDetails(_ session: TerminalSessionInfo) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dir = session.workingDirectory.map { path in
            path == home ? "~" : (path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path)
        }
        let ttyName = URL(fileURLWithPath: session.ttyDevice).lastPathComponent
        return [dir, ttyName].compactMap { $0 }.joined(separator: "  ·  ")
    }
}

// The inactive panel stays mounted behind the workspace. Only the visible
// host should present an update or respond to the sheet's dismissal.
struct UpdatePresentation: ViewModifier {
    let model: ButlerViewModel
    let inWorkspace: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(
            get: { model.workspaceVisible == inWorkspace && model.showUpdateSheet },
            set: { if model.workspaceVisible == inWorkspace { model.showUpdateSheet = $0 } }
        )) {
            if let release = model.availableUpdate {
                UpdateDetailsSheet(release: release, viewModel: model)
                    .panelTheme(model.preferences.panelAppearance, system: scheme)
                    .interactiveDismissDisabled(model.installProgress != nil)
            }
        }
    }
}

private struct UpdateDetailsSheet: View {
    let release: UpdateRelease
    let viewModel: ButlerViewModel
    @Environment(\.panelAppearance) private var detailStyle
    @Environment(\.colorScheme) private var detailScheme
    private var colors: DetailPalette { DetailPalette(detailStyle, detailScheme) }
    private var ink: Color { !detailStyle.usesMacControls ? Color(red: 0.078, green: 0.078, blue: 0.075) : colors.ink }
    private var canvas: Color { !detailStyle.usesMacControls ? Color(red: 0.961, green: 0.953, blue: 0.933) : colors.canvas }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(Color.green).frame(width: 8, height: 8)
                Text(L("发现新版本 v\(release.version)", "Version \(release.version) available"))
                    .font(FontPalette.serif(size: 18, display: true, medium: true)).foregroundStyle(ink)
                Spacer()
                Button(L("稍后", "Later")) { viewModel.showUpdateSheet = false }.buttonStyle(.plain).disabled(viewModel.installProgress != nil)
            }
            Text(L("当前版本 v\(viewModel.config.shortVersion) · 来源：GitHub Releases", "Installed v\(viewModel.config.shortVersion) · GitHub Releases"))
                .font(FontPalette.mono(size: 11)).foregroundStyle(ink.opacity(0.58))
            ScrollView {
                Text(release.releaseNotes.isEmpty ? L("此版本暂无更新说明。", "No release notes available.") : release.releaseNotes)
                    .font(FontPalette.sans(size: 12.5)).foregroundStyle(ink.opacity(0.86))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            .padding(10)
            .background(detailStyle.usesMacControls ? colors.card : Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            if let error = viewModel.installError {
                Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                Button(L("改用浏览器下载", "Download in browser")) { viewModel.openReleaseDownload() }
            }
            HStack {
                Button(L("跳过此版本", "Skip version")) { viewModel.skipAvailableUpdate() }
                    .font(FontPalette.sans(size: 12)).foregroundStyle(ink.opacity(0.66)).buttonStyle(.plain)
                Spacer()
                Button { Task { await viewModel.installUpdate(confirmed: release) } } label: {
                    Text(viewModel.installProgress ?? L("下载更新并重启管家", "Install and restart"))
                        .font(FontPalette.sans(size: 12, medium: true)).foregroundStyle(colors.inverse)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(ink, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .disabled(viewModel.installProgress != nil)
        }
        .padding(18).frame(width: 400).background(canvas).environment(\.colorScheme, colors.scheme)
    }
}

struct RouteToolbarButton: ViewModifier {
    @Environment(\.panelAppearance) private var appearance

    func body(content: Content) -> some View {
        if appearance.usesMacControls {
            content.buttonStyle(ButlerGlassActionStyle())
        } else {
            content.buttonStyle(.glass(.clear)).buttonBorderShape(.capsule)
                .environment(\.colorScheme, .dark)
        }
    }
}

private struct PanelIconButton: ViewModifier {
    @Environment(\.panelAppearance) private var appearance

    func body(content: Content) -> some View {
        if appearance.usesMacControls {
            content.buttonStyle(ButlerGlassActionStyle())
        } else {
            content.buttonStyle(GlassControlButtonStyle(tint: Color.black.opacity(0.30)))
                .elasticPull()
                .environment(\.colorScheme, .dark)
        }
    }
}
