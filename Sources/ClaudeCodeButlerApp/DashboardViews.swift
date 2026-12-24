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

    @State private var lowerCardsFusing = false
    @State private var lowerContentVisible = true
    @State private var settingsSurfaceVisible = false
    @State private var settingsContentVisible = false
    @State private var showCloseGlyph = false
    @State private var orbOffsetY: CGFloat = 0
    @State private var orbScale: CGFloat = 1
    @State private var routesRecoilScaleY: CGFloat = 1
    @State private var scrollFrame: CGRect = .zero
    @State private var settingsPanelHeight: CGFloat = 0
    @State private var transitionTask: Task<Void, Never>?
    @Namespace private var lowerGlassNS
    @Namespace private var settingsDockNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = ThemePalette.default
    private var appearance: PanelAppearance { viewModel.preferences.panelAppearance }

    private var contentHeight: CGFloat? {
        // Observe geometry even during initial discovery. The last session refresh
        // may change only the label, leaving the measured height unchanged.
        let height = viewModel.desktopSelected ? desktopHeight : terminalHeight
        guard height > 0, !viewModel.showSettings, !settingsSurfaceVisible,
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
                        Text(viewModel.config.displayName)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.96))
                            .shadow(color: .black.opacity(0.45), radius: 2, y: 0.5)
                        Spacer()
                        if let release = viewModel.availableUpdate {
                            updateBadge(release: release)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(height: 24)
                                .transition(.opacity)
                        }
                        Button(action: collapse) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.94))
                                .shadow(color: .black.opacity(0.55), radius: 1)
                                .frame(width: 36, height: 24)
                        }
                        .buttonStyle(GlassControlButtonStyle(tint: Color.black.opacity(0.30)))
                        .elasticPull()
                        .environment(\.colorScheme, .dark)
                        .accessibilityLabel("收起")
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
                                        viewModel.showSettings = false
                                        withAnimation(.spring(duration: 0.30, bounce: 0.12)) {
                                            viewModel.activeSafeguards = payload
                                        }
                                        onToggleWide(true)
                                    },
                                    revealControls: {
                                        DispatchQueue.main.async {
                                            guard desktopHeight > scrollFrame.height + 1 else { return }
                                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                                scrollProxy.scrollTo("desktop-controls", anchor: .bottom)
                                            }
                                        }
                                    }
                                )
                                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { desktopHeight = $0 }
                                    .id("desktop-routes")
                                    .allowsHitTesting(!viewModel.showSettings)
                                    .accessibilityHidden(viewModel.showSettings)
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.99, anchor: .top)),
                                        removal: .opacity
                                    ))
                            } else {
                                VStack(alignment: .leading, spacing: 9) {
                                    RoutesDashboardCard(
                                        viewModel: viewModel,
                                        onOpenSafeguards: { payload in
                                            viewModel.showSettings = false
                                            withAnimation(.spring(duration: 0.30, bounce: 0.12)) {
                                                viewModel.activeSafeguards = payload
                                            }
                                            onToggleWide(true)
                                        }
                                    )
                                    .id("terminal-routes")
                                    .allowsHitTesting(!viewModel.showSettings)
                                    .accessibilityHidden(viewModel.showSettings)
                                    .scaleEffect(
                                        x: 1 + (1 - routesRecoilScaleY) * 0.28,
                                        y: routesRecoilScaleY,
                                        anchor: .bottom
                                    )
                                    lowerFusedStage
                                        .opacity(settingsSurfaceVisible ? 0 : 1)
                                        .frame(height: settingsSurfaceVisible ? 0 : nil, alignment: .top)
                                        .allowsHitTesting(!viewModel.showSettings)
                                        .accessibilityHidden(viewModel.showSettings)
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
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("dashboard-stage"))
                    } action: { frame in
                        scrollFrame = frame
                    }
                    .padding(.bottom, settingsSurfaceVisible ? settingsPanelHeight + 10 : 0)

                    // Reserve bottom bar height so ScrollView stops cleanly above the dock.
                    // Keep `终端 / 桌面` anchored on the leading edge, separate from the right-side
                    // Settings Liquid Glass container so their glass fields never bleed together.
                    HStack(spacing: 8) {
                        if viewModel.activeSafeguards == nil {
                            clientSwitch
                        }
                        Spacer()
                        Color.clear.frame(width: 30, height: 30)
                        Button { NSApplication.shared.terminate(nil) } label: {
                            Image(systemName: "power")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.94))
                                .shadow(color: .black.opacity(0.55), radius: 1)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(GlassControlButtonStyle(tint: Color.black.opacity(0.30)))
                        .elasticPull()
                        .environment(\.colorScheme, .dark)
                        .accessibilityLabel("退出 \(viewModel.config.displayName)")
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background {
                    if viewModel.activeSafeguards == nil { panelBackdrop }
                }

                // Shared native Liquid Glass dock: both the fused tinted Settings panel and the
                // circular settings/× button live as direct siblings inside one GlassEffectContainer,
                // letting macOS render genuine refractive liquid bridging, tear-apart, and bounce.
                if viewModel.activeSafeguards == nil {
                    settingsGlassDock
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                }
            }
            .coordinateSpace(name: "dashboard-stage")
            .environment(\.panelAppearance, appearance)
            .onChange(of: appearance) { _, _ in onAppearanceChange() }
            .environment(\.colorScheme, .dark)
            .onChange(of: viewModel.showSettings) { _, open in
                driveSettingsMorph(opening: open, scrollProxy: scrollProxy)
            }
            .onChange(of: viewModel.desktopSelected) { _, _ in
                if viewModel.showSettings { viewModel.showSettings = false }
            }
            .onChange(of: viewModel.activeSafeguards != nil) { _, showingReport in
                guard showingReport else { return }
                transitionTask?.cancel()
                lowerCardsFusing = false
                lowerContentVisible = true
                settingsSurfaceVisible = false
                settingsContentVisible = false
                showCloseGlyph = false
                orbOffsetY = 0
                orbScale = 1
                routesRecoilScaleY = 1
                DispatchQueue.main.async {
                    scrollProxy.scrollTo("safeguards-top", anchor: .top)
                }
            }
            .onDisappear {
                transitionTask?.cancel()
                transitionTask = nil
            }
            .sheet(isPresented: Binding(
                get: { viewModel.showUpdateSheet },
                set: { viewModel.showUpdateSheet = $0 }
            )) {
                if let release = viewModel.availableUpdate {
                    UpdateDetailsSheet(release: release, viewModel: viewModel)
                        .interactiveDismissDisabled(viewModel.installProgress != nil)
                }
            }
            .task(id: viewModel.dashboardReady) {
                guard viewModel.dashboardReady else { return }
                Task { await viewModel.refreshModelCatalog() }
                await viewModel.reloadRoutes(force: false)
                await viewModel.refreshUsage()
                while !Task.isCancelled {
                    await viewModel.refreshSessions()
                    try? await Task.sleep(for: .seconds(15))
                    await viewModel.refreshUsage()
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

    /// Lower stage where Usage, Models, and Sessions fade text and fuse smoothly into a unified
    /// warm plate using native GlassEffectContainer spacing & glassEffectUnion (no hard border lines during melt).
    private var lowerFusedStage: some View {
        GlassEffectContainer(spacing: lowerCardsFusing ? 28 : 7) {
            VStack(alignment: .leading, spacing: lowerCardsFusing ? 1 : 9) {
                UsageDashboardCard(
                    viewModel: viewModel,
                    contentOpacity: lowerContentVisible ? 1 : 0,
                    fusing: lowerCardsFusing,
                    borderOpacity: lowerContentVisible ? 1 : 0
                )
                .glassEffectUnion(id: lowerCardsFusing ? "lower-fusion" : nil, namespace: lowerGlassNS)
                .scaleEffect(lowerCardsFusing ? 0.992 : 1, anchor: .bottom)

                HStack(alignment: .top, spacing: lowerCardsFusing ? 1 : 9) {
                    ModelsDashboardCard(
                        viewModel: viewModel,
                        contentOpacity: lowerContentVisible ? 1 : 0,
                        fusing: lowerCardsFusing,
                        borderOpacity: lowerContentVisible ? 1 : 0
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .glassEffectUnion(id: lowerCardsFusing ? "lower-fusion" : nil, namespace: lowerGlassNS)

                    SessionsDashboardCard(
                        viewModel: viewModel,
                        contentOpacity: lowerContentVisible ? 1 : 0,
                        fusing: lowerCardsFusing,
                        borderOpacity: lowerContentVisible ? 1 : 0
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .glassEffectUnion(id: lowerCardsFusing ? "lower-fusion" : nil, namespace: lowerGlassNS)
                }
                .fixedSize(horizontal: false, vertical: true)
                .scaleEffect(lowerCardsFusing ? 0.992 : 1, anchor: .top)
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
            items: [(false, "终端"), (true, "桌面")],
            useSystemFont: true
        )
        .background(.black.opacity(0.24), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.65)
                .allowsHitTesting(false)
        )
        .help("滑动或点按切换 终端 / 桌面 模式")
        .disabled(viewModel.switchingDesktop || viewModel.showSettings)
        .opacity(viewModel.switchingDesktop || viewModel.showSettings ? 0.55 : 1)
    }

    /// Shared GlassEffectContainer holding the tinted merged Settings panel and the circular trigger/× button
    /// as direct siblings with zero manual Bezier paths or hard stroke overlays.
    private var settingsGlassDock: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(alignment: .trailing, spacing: 14) {
                if settingsSurfaceVisible {
                    MergedSettingsSurface(
                        viewModel: viewModel,
                        contentVisible: settingsContentVisible,
                        dismiss: { viewModel.showSettings = false }
                    )
                    .background {
                        if appearance == .liquid {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(reduceTransparency ? theme.espresso : theme.liquidCardTint(increasedContrast: false))
                        }
                    }
                    .glassEffect(.clear.tint(appearance == .liquid ? .black.opacity(0.21) : theme.settingsTint),
                                 in: .rect(cornerRadius: 20))
                    .glassEffectID("settings-panel", in: settingsDockNS)
                    .glassEffectTransition(.matchedGeometry)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { settingsPanelHeight = $0 }
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom))
                    )
                }

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button {
                        viewModel.showSettings.toggle()
                    } label: {
                        Image(systemName: showCloseGlyph ? "xmark" : "slider.horizontal.3")
                            .font(.system(size: showCloseGlyph ? 9.5 : 10.5, weight: showCloseGlyph ? .bold : .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .shadow(color: .black.opacity(0.45), radius: 1)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        showCloseGlyph
                            ? .clear.tint(theme.settingsTint).interactive()
                            : .clear.tint(Color.black.opacity(0.30)).interactive(),
                        in: .circle
                    )
                    .glassEffectID("settings-orb", in: settingsDockNS)
                    .glassEffectTransition(.matchedGeometry)
                    .scaleEffect(orbScale)
                    .offset(y: orbOffsetY)
                    .elasticPull()
                    .environment(\.colorScheme, .dark)
                    .accessibilityLabel(showCloseGlyph ? "收起设置" : "设置")
                    .help(showCloseGlyph ? "收起设置并还原面板（Esc）" : "设置")

                    // Match the trailing power button footprint so it sits calmly outside the glass container.
                    Color.clear
                        .frame(width: 30, height: 30)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func driveSettingsMorph(opening: Bool, scrollProxy: ScrollViewProxy) {
        transitionTask?.cancel()
        if opening {
            scrollProxy.scrollTo(viewModel.desktopSelected ? "desktop-routes" : "terminal-routes", anchor: .top)
        }
        if reduceMotion {
            lowerContentVisible = !opening
            lowerCardsFusing = opening
            settingsSurfaceVisible = opening
            settingsContentVisible = opening
            showCloseGlyph = opening
            orbOffsetY = 0
            orbScale = 1
            routesRecoilScaleY = 1
            return
        }

        if viewModel.desktopSelected {
            transitionTask = Task { @MainActor in
                if opening {
                    withAnimation(.spring(duration: 0.26, bounce: 0.14)) {
                        settingsSurfaceVisible = true
                        orbOffsetY = -22
                        orbScale = 1.22
                    }
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled, viewModel.showSettings else { return }
                    withAnimation(.spring(duration: 0.52, bounce: 0.42)) {
                        orbOffsetY = 0
                        orbScale = 1.0
                    }
                    withAnimation(.spring(duration: 0.24, bounce: 0.26)) {
                        showCloseGlyph = true
                    }
                    withAnimation(.easeOut(duration: 0.20)) {
                        settingsContentVisible = true
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.12)) {
                        settingsContentVisible = false
                    }
                    withAnimation(.spring(duration: 0.22, bounce: 0.12)) {
                        orbOffsetY = -20
                        orbScale = 1.18
                    }
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled, !viewModel.showSettings else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        settingsSurfaceVisible = false
                    }
                    withAnimation(.spring(duration: 0.46, bounce: 0.38)) {
                        orbOffsetY = 0
                        orbScale = 1.0
                    }
                    withAnimation(.spring(duration: 0.20, bounce: 0.22)) {
                        showCloseGlyph = false
                    }
                }
            }
            return
        }

        transitionTask = Task { @MainActor in
            if opening {
                // 1. Fade text, charts & card rims out; pull the 3 colored plates together inside GlassEffectContainer.
                withAnimation(.easeOut(duration: 0.14)) {
                    lowerContentVisible = false
                }
                withAnimation(.spring(duration: 0.34, bounce: 0.14)) {
                    lowerCardsFusing = true
                }
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, viewModel.showSettings else { return }

                // Hand off to the settings dock while the button rises into the glass.
                withAnimation(.spring(duration: 0.28, bounce: 0.12)) {
                    settingsSurfaceVisible = true
                    orbOffsetY = -24
                    orbScale = 1.24
                }
                withAnimation(.spring(duration: 0.22, bounce: 0.14)) {
                    routesRecoilScaleY = 0.986
                }
                try? await Task.sleep(for: .milliseconds(195))
                guard !Task.isCancelled, viewModel.showSettings else { return }

                // Settle at the top of the scroll area without clipping the Routes toolbar.
                withAnimation(.spring(duration: 0.56, bounce: 0.44)) {
                    orbOffsetY = 0
                    orbScale = 1.0
                }
                withAnimation(.spring(duration: 0.54, bounce: 0.48)) {
                    routesRecoilScaleY = 1.0
                }
                withAnimation(.spring(duration: 0.24, bounce: 0.26)) {
                    showCloseGlyph = true
                }
                withAnimation(.easeOut(duration: 0.22)) {
                    settingsContentVisible = true
                }
            } else {
                // 1. Fade Settings content out and lift the × orb back into the panel's fusion zone.
                withAnimation(.easeOut(duration: 0.12)) {
                    settingsContentVisible = false
                }
                withAnimation(.spring(duration: 0.24, bounce: 0.12)) {
                    orbOffsetY = -22
                    orbScale = 1.20
                }
                try? await Task.sleep(for: .milliseconds(165))
                guard !Task.isCancelled, !viewModel.showSettings else { return }

                // 2. Dissolve the unified dock panel back to the 3 lower tinted cards; Routes gives a slight drop bounce.
                withAnimation(.easeOut(duration: 0.18)) {
                    settingsSurfaceVisible = false
                }
                withAnimation(.spring(duration: 0.44, bounce: 0.20)) {
                    lowerCardsFusing = false
                }
                withAnimation(.spring(duration: 0.50, bounce: 0.40)) {
                    orbOffsetY = 0
                    orbScale = 1.0
                }
                withAnimation(.spring(duration: 0.20, bounce: 0.10)) {
                    routesRecoilScaleY = 0.992
                }
                withAnimation(.spring(duration: 0.22, bounce: 0.24)) {
                    showCloseGlyph = false
                }
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, !viewModel.showSettings else { return }

                // 3. Bring Usage / Models / Sessions content back and settle Routes home elastically.
                withAnimation(.easeOut(duration: 0.24)) {
                    lowerContentVisible = true
                }
                withAnimation(.spring(duration: 0.48, bounce: 0.44)) {
                    routesRecoilScaleY = 1.0
                }
            }
        }
    }

    private func updateBadge(release: UpdateRelease) -> some View {
        Button { viewModel.showUpdateSheet = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.mint)
                Text("已检测到新版本")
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
        .help("查看更新：\(release.title)")
        .accessibilityLabel("查看新版 v\(release.version) 的更新说明")
    }

}

private struct MergedSettingsSurface: View {
    let viewModel: ButlerViewModel
    let contentVisible: Bool
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                Text("设置")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.98))
                Text("v\(viewModel.config.shortVersion)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.12), in: Capsule())
                Spacer()
                Button(action: dismiss) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("返回面板")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }
                .buttonStyle(GlassControlButtonStyle(tint: .white.opacity(0.08)))
                .elasticPull()
            }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(width: 16)
                    Text("视觉效果")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                    Picker("视觉效果", selection: Binding(
                        get: { viewModel.preferences.panelAppearance },
                        set: { style in
                            guard style != viewModel.preferences.panelAppearance else { return }
                            viewModel.preferences.panelAppearance = style
                            viewModel.savePreferences()
                        }
                    )) {
                        ForEach(PanelAppearance.allCases, id: \.self) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.regular)
                    .frame(width: 178)
                    .tint(ThemePalette.default.terracotta)
                    .accessibilityHint("同时更改终端和桌面面板的外观")
                    .help("终端和桌面共用，切换后立即生效")
                }
                .padding(.vertical, 6)
                Divider().overlay(.white.opacity(0.12))
                infoRow(icon: "textformat", title: "当前字体", value: viewModel.fontProfileSummary)
                Divider().overlay(.white.opacity(0.12))
                infoRow(
                    icon: "terminal",
                    title: "Claude CLI",
                    value: viewModel.claudeExecutablePath != nil ? "已检测" : "未找到",
                    dotColor: viewModel.claudeExecutablePath != nil ? .green : .orange
                )
                Divider().overlay(.white.opacity(0.12))
                infoRow(
                    icon: "shippingbox",
                    title: "更新仓库",
                    value: viewModel.config.update.githubRepository ?? "未配置"
                )
                Divider().overlay(.white.opacity(0.12))
                infoRow(
                    icon: "internaldrive",
                    title: "数据与密钥",
                    value: "Application Support · Keychain"
                )
                Divider().overlay(.white.opacity(0.12))
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(width: 16)
                    Text("自动检查更新")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                    Toggle(
                        "自动检查更新",
                        isOn: Binding(
                            get: { viewModel.preferences.autoCheckUpdates },
                            set: { viewModel.preferences.autoCheckUpdates = $0; viewModel.savePreferences() }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
                .padding(.vertical, 6.5)
                .help("仅提示新版本，确认后才下载并安装")
                Divider().overlay(.white.opacity(0.12))
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(width: 16)
                    Text("更多模型界面")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                    Picker(
                        "更多模型界面",
                        selection: Binding(
                            get: { viewModel.preferences.modelPickerStyle },
                            set: { viewModel.preferences.modelPickerStyle = $0; viewModel.savePreferences() }
                        )
                    ) {
                        Text("旧版").tag("legacy")
                        Text("新版").tag("modern")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 108)
                    .tint(ThemePalette.default.terracotta)
                }
                .padding(.vertical, 6.5)
            }

            // Reserved single-line slot so status updates never expand the panel upward over Routes.
            HStack(spacing: 6) {
                if let msg = viewModel.updateStatusMessage {
                    Image(systemName: viewModel.availableUpdate != nil ? "sparkles" : "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(viewModel.availableUpdate != nil ? Color.green : .white.opacity(0.78))
                    Text(msg)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(msg)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
            .animation(.easeOut(duration: 0.18), value: viewModel.updateStatusMessage)

            HStack(spacing: 10) {
                Button { Task { await viewModel.checkForUpdates(manual: true) } } label: {
                    HStack(spacing: 6) {
                        if viewModel.checkingUpdates {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(viewModel.checkingUpdates ? "检查中…" : "检查更新")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7.5)
                }
                .buttonStyle(GlassControlButtonStyle(tint: .white.opacity(0.14)))
                .elasticPull()
                .disabled(viewModel.checkingUpdates)

                Button { viewModel.openDataFolder() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                        Text("打开数据目录")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.94))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7.5)
                }
                .buttonStyle(GlassControlButtonStyle(tint: .black.opacity(0.16)))
                .elasticPull()
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 288, alignment: .topLeading)
        .opacity(contentVisible ? 1 : 0)
        .scaleEffect(contentVisible ? 1 : 0.985, anchor: .center)
        .allowsHitTesting(contentVisible)
        .environment(\.colorScheme, .dark)
    }

    private func infoRow(icon: String, title: String, value: String, dotColor: Color? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))
                .frame(width: 16)
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.80))
            Spacer(minLength: 12)
            if let dotColor {
                Circle().fill(dotColor).frame(width: 6, height: 6)
            }
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.vertical, 6.5)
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
    private let theme = ThemePalette.default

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
                            .shadow(color: .black.opacity(0.62), radius: 1.6, y: 0.7)
                    }

                    RouteAddButton(glassNS: routeGlassNS) { isImporting = true }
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
    private let theme = ThemePalette.default

    var body: some View {
        Button { Task { await viewModel.reloadRoutes(force: true) } } label: {
            let hasExclusions = usableCount < viewModel.routes.count + viewModel.removed.count
            let total = viewModel.routes.count + viewModel.removed.count
            HStack(spacing: 4) {
                Image(systemName: viewModel.verifyingRoutes ? "arrow.trianglehead.2.clockwise" : "checkmark.shield")
                    .font(.system(size: 10, weight: .semibold))
                Text(viewModel.verifyingRoutes ? "校验中…" : (viewModel.isOffline ? "离线" : (hasExclusions ? "可用 · \(usableCount)/\(total)" : "校验")))
                    .font(FontPalette.sans(size: 12)).monospacedDigit().contentTransition(.numericText())
            }
            .foregroundStyle(theme.primaryText)
            .shadow(color: .black.opacity(0.40), radius: 1.4, y: 0.5)
            .padding(.horizontal, 9).padding(.vertical, 3.5)
        }
        .buttonStyle(.glass(.clear)).buttonBorderShape(.capsule)
        .environment(\.colorScheme, .dark)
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

    private let theme = ThemePalette.default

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
                    .shadow(color: .black.opacity(0.40), radius: 1.4, y: 0.5)
                    .padding(.horizontal, 10).padding(.vertical, 3.5).frame(width: 152)
                }
                .buttonStyle(.glass(.clear)).buttonBorderShape(.capsule)
                .environment(\.colorScheme, .dark)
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
                .help("选择 Claude 模型与 1M 上下文窗口")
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
                    .help("左键刷新校验 · 右键展开风控报告")
            }

            if viewModel.routes.isEmpty {
                if !isImporting {
                    emptyOnboarding
                        .shadow(color: .black.opacity(0.48), radius: 1.3, y: 0.5)
                }
            } else {
                RouteGrid {
                    ForEach(Array(viewModel.routes.enumerated()), id: \.element.id) { idx, route in
                        let shownModel = ModelCatalog.formatDisplayName(viewModel.activeModelOverride ?? route.model)
                        RouteTileButton(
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
                    Text("当前全部线路已暂停，请点击右上角「校验」刷新，或切换模型 / 关闭 1M。")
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
                    Text("正在逐一校验线路及模型兼容性…")
                        .font(FontPalette.sans(size: 12.5)).foregroundStyle(theme.secondaryText)
                }
            } else {
                let missingCLI = viewModel.claudeExecutablePath == nil
                Text(missingCLI ? "先安装 Claude Code，再接入线路" : "Claude Code 已就绪，导入第一条线路")
                    .font(FontPalette.serif(size: 15, display: false, medium: true))
                    .foregroundStyle(theme.primaryText)
                if missingCLI {
                    Text("未找到 claude 命令。请按官方说明安装，完成后点击「重新检测」。")
                        .font(FontPalette.sans(size: 12))
                        .foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button {
                            if let url = URL(string: "https://code.claude.com/docs/zh-CN/setup") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label("查看官方安装指南", systemImage: "arrow.up.right.square")
                                .padding(.horizontal, 12).padding(.vertical, 6)
                        }
                        .buttonStyle(ButlerGlassActionStyle(highlight: true))
                        Button {
                            viewModel.claudeExecutablePath = ClaudeLauncher.findExecutable()
                            checkedCLI = true
                        } label: {
                            Label("重新检测", systemImage: "arrow.clockwise")
                                .padding(.horizontal, 12).padding(.vertical, 6)
                        }
                        .buttonStyle(ButlerGlassActionStyle(highlight: false))
                    }
                    .font(FontPalette.sans(size: 12, medium: true))
                    .foregroundStyle(theme.primaryText)
                    if checkedCLI {
                        Text("仍未找到。请在终端运行 claude --version 确认安装，或先导入线路。")
                            .font(.caption).foregroundStyle(theme.primaryText)
                    }
                    Divider()
                }
                Text("粘贴服务商提供的接口地址与 API Key，支持 JSON、export 或 curl。密钥存入本机钥匙串。")
                    .font(FontPalette.sans(size: 12))
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button { isImporting = true } label: {
                    Label(missingCLI ? "先导入线路" : "导入第一条线路", systemImage: "plus")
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
    private enum Metric: String { case calls, tokens }
    let viewModel: ButlerViewModel
    let contentOpacity: Double
    let fusing: Bool
    let borderOpacity: Double
    @State private var metric: Metric = .calls
    @State private var daysShown = 30
    @State private var hoveredDetail: String?
    private let theme = ThemePalette.default

    var body: some View {
        let titleFont = FontPalette.sans(size: 12)
        let heroFont = FontPalette.serif(size: 23, display: true)
        let monoFont = FontPalette.mono(size: 11.5)

        Group {
            if let usage = viewModel.claudeUsage {
                let slice = Array(usage.days.suffix(daysShown))
                let periodCalls = slice.reduce(0) { $0 + $1.totals.calls }
                let periodTokens = slice.reduce(0) { $0 + $1.totals.tokens }

                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top, spacing: 10) {
                        HStack(spacing: 24) {
                            metricButton(.calls, title: "近 \(daysShown) 天调用", value: periodCalls.formatted(), titleFont: titleFont, heroFont: heroFont)
                            metricButton(.tokens, title: "Token 消耗", value: compactCount(periodTokens), titleFont: titleFont, heroFont: heroFont)
                        }
                        Spacer(minLength: 6)
                        VStack(alignment: .trailing, spacing: 4) {
                            SlidingGlassTrack(theme: theme, selection: $daysShown, items: [(7, "7天"), (30, "30天")])
                            if let hoveredDetail {
                                Text(hoveredDetail).font(monoFont).foregroundStyle(theme.secondaryText).monospacedDigit().lineLimit(1)
                            }
                        }
                    }

                    DailyUsageChart(
                        title: metric == .calls ? "每天调用次数" : "每天 Token 用量",
                        days: slice.map { day in
                            if metric == .calls {
                                return .init(date: day.date, value: day.totals.calls == 0 ? nil : Double(day.totals.calls), label: "\(day.totals.calls.formatted()) 次 · \(compactCount(day.totals.tokens))")
                            }
                            return .init(date: day.date, value: day.totals.tokens == 0 ? nil : Double(day.totals.tokens), label: "\(compactCount(day.totals.tokens)) · \(day.totals.calls.formatted()) 次")
                        },
                        emptyMessage: "这段时间没有调用记录。",
                        wholeNumbers: metric == .calls,
                        plotHeight: 82,
                        barColor: theme.terracotta,
                        visualStyle: .init(axisFont: monoFont, labelColor: theme.secondaryText, gridColor: theme.subtleRule, ruleColor: theme.terracotta.opacity(0.65)),
                        onSelectDetail: { hoveredDetail = $0 },
                        axisLabel: { value in metric == .calls ? value.formatted(.number.precision(.fractionLength(0))) : compactCount(Int(value.rounded())) }
                    )
                    .id(metric)
                }
                .opacity(contentOpacity)
            } else {
                Label(viewModel.usageReadFinished ? "未找到本机用量日志" : "正在读取本机用量…", systemImage: "chart.bar.xaxis")
                    .font(FontPalette.sans(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .opacity(contentOpacity)
            }
        }
        .shadow(color: .black.opacity(0.50), radius: 1.3, y: 0.55)
        .butlerCrystalCard(theme, tint: theme.trendTint, fusing: fusing, borderOpacity: borderOpacity)
    }

    private func metricButton(_ target: Metric, title: String, value: String, titleFont: Font, heroFont: Font) -> some View {
        let active = metric == target
        return Button { withAnimation(.snappy(duration: 0.22)) { metric = target } } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(titleFont).foregroundStyle(active ? theme.primaryText : theme.secondaryText)
                    if active { Circle().fill(theme.terracotta).frame(width: 4, height: 4) }
                }
                Text(value).font(heroFont).monospacedDigit().contentTransition(.numericText())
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
    private let theme = ThemePalette.default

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
                            Text("\(row.value.calls.formatted()) 次")
                                .font(FontPalette.mono(size: 11.5)).foregroundStyle(theme.secondaryText).monospacedDigit()
                        }
                        .help("\(row.key) · \(compactCount(row.value.tokens)) Token")
                    }
                }
            } else {
                Text(viewModel.usageReadFinished ? "暂无模型记录" : "正在统计…")
                    .font(FontPalette.sans(size: 13)).foregroundStyle(theme.secondaryText)
            }
        }
        .opacity(contentOpacity)
        .shadow(color: .black.opacity(0.50), radius: 1.3, y: 0.55)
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
    private let theme = ThemePalette.default

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Sessions").font(FontPalette.serif(size: 14, display: false, medium: true))
                Spacer()
                if viewModel.sessionsLoading { ProgressView().controlSize(.small) }
            }
            if viewModel.sessions.isEmpty {
                Text(viewModel.sessionsLoading ? "正在检查 Claude Code…" : "当前没有运行中的会话。")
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
        .shadow(color: .black.opacity(0.50), radius: 1.3, y: 0.55)
        .butlerCrystalCard(theme, tint: theme.sessionsTint, fillHeight: true, fusing: fusing, borderOpacity: borderOpacity)
        .alert("给标签页起个名字", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("例如：论文、后端、调试", text: $labelDraft)
            Button("保存") {
                if let editing { viewModel.setSessionLabel(labelDraft, for: editing.id) }
                editing = nil
            }
            Button("取消", role: .cancel) { editing = nil }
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
                        Label("切换", systemImage: "arrow.up.forward").labelStyle(.titleAndIcon)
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

private struct UpdateDetailsSheet: View {
    let release: UpdateRelease
    let viewModel: ButlerViewModel
    private let ink = Color(red: 0.078, green: 0.078, blue: 0.075)
    private let canvas = Color(red: 0.961, green: 0.953, blue: 0.933)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(Color.green).frame(width: 8, height: 8)
                Text("发现新版本 v\(release.version)")
                    .font(FontPalette.serif(size: 18, display: true, medium: true)).foregroundStyle(ink)
                Spacer()
                Button("稍后") { viewModel.showUpdateSheet = false }.buttonStyle(.plain).disabled(viewModel.installProgress != nil)
            }
            Text("当前版本 v\(viewModel.config.shortVersion) · 来源：GitHub Releases")
                .font(FontPalette.mono(size: 11)).foregroundStyle(ink.opacity(0.58))
            ScrollView {
                Text(release.releaseNotes.isEmpty ? "此版本暂无更新说明。" : release.releaseNotes)
                    .font(FontPalette.sans(size: 12.5)).foregroundStyle(ink.opacity(0.86))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            .padding(10)
            .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            if let error = viewModel.installError {
                Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                Button("改用浏览器下载") { viewModel.openReleaseDownload() }
            }
            HStack {
                Button("跳过此版本") { viewModel.skipAvailableUpdate() }
                    .font(FontPalette.sans(size: 12)).foregroundStyle(ink.opacity(0.66)).buttonStyle(.plain)
                Spacer()
                Button { Task { await viewModel.installUpdate(confirmed: release) } } label: {
                    Text(viewModel.installProgress ?? "下载更新并重启管家")
                        .font(FontPalette.sans(size: 12, medium: true)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(ink, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .disabled(viewModel.installProgress != nil)
        }
        .padding(18).frame(width: 400).background(canvas).environment(\.colorScheme, .light)
    }
}
