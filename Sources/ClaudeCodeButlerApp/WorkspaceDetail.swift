import SwiftUI
import ButlerCore

enum WorkspacePage: String, Hashable, CaseIterable {
    case account = "账户与订阅"
    case session = "新建会话", studio = "材质工坊", icons = "应用图标", location = "显示位置"
    case general = "通用", about = "关于"

    var symbol: String {
        switch self {
        case .account: "person.crop.circle"
        case .session: "terminal"
        case .studio: "paintpalette"
        case .icons: "app.dashed"
        case .location: "dock.rectangle"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
}

@MainActor @Observable
final class WorkspaceNavigation {
    var page: WorkspacePage = .studio
    var query = ""
    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    func open(_ target: WorkspacePage) {
        query = ""
        page = target
    }
}

struct WorkspaceDetail: View {
    let owner: ButlerViewModel
    let navigation: WorkspaceNavigation
    @Environment(\.previewDesktopHome) private var previewHome
    @State private var failure: String?
    @State private var iconsByID: [String: NSImage] = [:]
    @State private var hoveredIcon: String?
    @State private var launching: String?
    private var preferences: AppPreferences { owner.preferences }

    var body: some View {
        VStack(spacing: 0) {
            if navigation.page == .icons {
                let choice = hoveredIcon ?? preferences.iconChoice
                IconPreview(id: choice, icon: iconsByID[choice == "auto" ? owner.seasonalResource : choice], hovering: hoveredIcon != nil,
                            applied: choice == preferences.iconChoice)
                    .padding(.horizontal, 20).padding(.top, 14)
            }
            settingsForm
        }
        .toolbar {
            if navigation.page == .account {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("刷新状态", "Refresh"), systemImage: "arrow.clockwise") {
                        Task { await owner.refreshAccountPage() }
                    }.disabled(owner.account.busy)
                }
            } else if navigation.page == .session {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("刷新线路", "Refresh routes"), systemImage: "arrow.clockwise") {
                        Task { await owner.reloadRoutes(force: true) }
                    }.disabled(owner.verifyingRoutes || owner.isOpeningRoute)
                }
            }
        }
        .id(navigation.page)
        .alert(L("设置未保存", "Settings not saved"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button(L("知道了", "OK"), role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private var settingsForm: some View {
        Form {
            if navigation.page == .location || navigation.page == .session {
                Section {
                    Group {
                        if navigation.page == .location {
                            LocationPreview(mode: preferences.entryLocation,
                                            icon: SeasonalIcon.image(owner.activeIcon),
                                            style: preferences.panelAppearance)
                        } else {
                            SessionPreview()
                        }
                    }
                    .padding(-10)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            switch navigation.page {
            case .icons: icons
            case .location: location
            case .general: general
            case .about: about
            case .account: AccountView(owner: owner, navigation: navigation)
            case .session: sessions
            case .studio: EmptyView()
            }
        }
        .formStyle(.grouped)
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    private func save(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }

    private var icons: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("悬停预览，点击应用。", "Hover to preview an icon. Click to apply it."))
                .font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                ForEach(SeasonalIcon.choices, id: \.0) { id, name in
                    Button {
                        save { try owner.applyEntry(location: preferences.entryLocation, icon: id) }
                    } label: {
                        VStack(spacing: 6) {
                            if let image = iconsByID[id == "auto" ? owner.seasonalResource : id] {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: 64, height: 64)
                            } else {
                                Image(systemName: "app").font(.largeTitle).frame(width: 64, height: 64)
                            }
                            Text(name).lineLimit(2).minimumScaleFactor(0.85)
                                .multilineTextAlignment(.center).frame(height: AppLanguage.shared.english ? 32 : 18, alignment: .top)
                        }.frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Color.accentColor.opacity(preferences.iconChoice == id ? 0.13 : hoveredIcon == id ? 0.07 : 0),
                                        in: RoundedRectangle(cornerRadius: 14))
                            .overlay(alignment: .topTrailing) { mark(preferences.iconChoice == id).padding(6) }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(preferences.iconChoice == id ? .isSelected : [])
                    .onHover { inside in
                        if inside { hoveredIcon = id }
                        else if hoveredIcon == id { hoveredIcon = nil }
                    }
                }
            }
            .onAppear {
                var images: [String: NSImage] = [:]
                for (id, _) in SeasonalIcon.choices where id != "auto" { images[id] = SeasonalIcon.image(id) }
                iconsByID = images
            }
            .onDisappear { hoveredIcon = nil }
            if preferences.entryLocation == .menu {
                Button(L("更改显示位置…", "Change location…")) { navigation.page = .location }
            }
        }
    }

    @ViewBuilder private func mark(_ selected: Bool) -> some View {
        if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
    }

    private var location: some View {
        Section {
            ForEach(EntryLocation.allCases, id: \.self) { mode in
                let selected = mode == preferences.entryLocation
                Button {
                    save { try owner.applyEntry(location: mode, icon: preferences.iconChoice) }
                } label: {
                    HStack {
                        Image(systemName: mode == .menu ? "menubar.rectangle" : mode == .dock ? "dock.rectangle" : "macwindow")
                            .frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
                        switch mode {
                        case .menu: Text(L("仅菜单栏", "Menu bar only"))
                        case .dock: Text(L("仅程序坞", "Dock only"))
                        case .both: Text(L("菜单栏和程序坞", "Menu bar and Dock"))
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.accentColor : .secondary.opacity(0.45))
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        } header: {
            Text(L("管家图标显示在哪里？", "Where should the Butler icon appear?"))
        } footer: {
            switch preferences.entryLocation {
            case .menu:
                Text(L("关闭设置窗口后，管家只保留菜单栏图标。", "After closing Settings, only the menu bar icon remains."))
            case .dock:
                Text(L("点击程序坞图标打开快捷胶囊，右键点击可打开设置。", "Click the Dock icon to open the capsule. Right-click for Settings."))
            case .both:
                Text(L("点击预览中的菜单栏或程序坞图标，查看快捷胶囊从哪里打开。",
                       "Click either Butler icon in the preview to see where the capsule opens."))
            }
        }
    }

    @ViewBuilder private var general: some View {
        Section(L("基本设置", "Basics")) {
            LanguagePicker()
        }
        Section {
            Toggle(L("显示额度", "Show quota"), isOn: Binding(
                get: { preferences.showQuota }, set: { value in save { try owner.setQuota(visible: value) } }
            ))
            dashboardRow(.quota(preferences.quotaDisplay, preferences.showQuota), L("额度条", "Quota bars")) {
                Picker(L("额度条", "Quota bars"), selection: Binding(get: { preferences.quotaDisplay },
                    set: { value in save { try owner.setQuota(mode: value) } })) {
                    ForEach(QuotaDisplay.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }.disabled(!preferences.showQuota)
            }
            dashboardRow(.activity(preferences.showActivity), L("用量图表", "Usage chart")) {
                Picker(L("用量图表", "Usage chart"), selection: Binding(get: { preferences.showActivity },
                    set: { value in save { try owner.setActivity(value) } })) {
                    Text(L("柱状图", "Bars")).tag(false)
                    Text(L("活跃日历", "Activity")).tag(true)
                }
            }
            dashboardRow(.models(preferences.modelPickerStyle == "modern"), L("模型选择器", "Model picker")) {
                Picker(L("模型选择器", "Model picker"), selection: Binding(get: { preferences.modelPickerStyle }, set: { choice in
                    save { try owner.applyGeneral(autoCheck: preferences.autoCheckUpdates, modelPicker: choice) }
                })) {
                    Text(L("旧版", "Legacy")).tag("legacy")
                    Text(L("新版", "New")).tag("modern")
                }
            }
        } header: {
            HStack {
                Text(L("主面板", "Dashboard"))
                Spacer()
                Text(L("示例数据", "Sample data")).font(.caption).foregroundStyle(.secondary)
            }
        }
        Section(L("更新", "Updates")) {
            Toggle(L("自动检查更新", "Check for updates automatically"), isOn: Binding(get: { preferences.autoCheckUpdates }, set: { enabled in
                save { try owner.applyGeneral(autoCheck: enabled, modelPicker: preferences.modelPickerStyle) }
            })).help(L("下载前确认", "Ask before downloading"))
            HStack {
                Button(L("检查更新", "Check for Updates")) {
                    Task { await owner.checkForUpdates(manual: true) }
                }.disabled(owner.checkingUpdates || owner.installProgress != nil)
                if owner.checkingUpdates { ProgressView().controlSize(.small) }
                else if let status = owner.updateStatusMessage { Text(status).font(.callout).foregroundStyle(.secondary) }
            }
        }
        Section(L("数据", "Data")) {
            Button(L("打开数据目录", "Open Data Folder")) { owner.openDataFolder() }
        }
    }

    private func dashboardRow<Control: View>(_ illustration: PanelIllustration, _ title: String,
                                             @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 14) {
            PreferenceSample(illustration: illustration)
            Text(title).accessibilityHidden(true)
            Spacer(minLength: 0)
            control().labelsHidden().pickerStyle(.segmented).fixedSize()
        }
    }

    @ViewBuilder private var about: some View {
        Section {
            HStack(spacing: 12) {
                if let icon = SeasonalIcon.image(owner.activeIcon) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 66, height: 66)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L(owner.config.displayName, "Claude Code Butler")).font(.headline)
                    Text(L("版本 \(owner.config.shortVersion) · macOS", "Version \(owner.config.shortVersion) · macOS")).foregroundStyle(.secondary)
                }
            }
        }
        Section(L("运行环境", "Environment")) {
            LabeledContent("Claude CLI", value: owner.claudeExecutablePath == nil ? L("未找到", "Missing") : L("已检测", "Detected"))
            LabeledContent(L("当前字体", "Font"), value: owner.fontProfileSummary)
            LabeledContent(L("更新仓库", "Update source"), value: owner.config.update.githubRepository ?? L("未配置", "Not set"))
            LabeledContent(L("数据与密钥", "Data & keys"), value: "Application Support · Keychain")
        }.textSelection(.enabled)
        Section {
            if let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt") {
                Button(L("开源许可与致谢", "Licenses & credits")) { NSWorkspace.shared.open(url) }
            }
        } footer: {
            Text(L("管理 Claude Code 线路、模型和终端会话。本应用为独立开发的非官方工具。", "An independent, unofficial tool for Claude Code routes, models and terminal sessions."))
        }
    }

    @ViewBuilder private var sessions: some View {
        Section(L("账户", "Account")) {
            HStack(spacing: 12) {
                Image(systemName: "terminal.fill").foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Claude 官方", "Claude account")).font(.headline)
                    Text(owner.account.snapshot?.official.title ?? L("正在检查登录状态…", "Checking sign-in…")).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("账户详情", "Account details")) { navigation.page = .account }
                OfficialAction(owner: owner).fixedSize()
            }
            .task { if previewHome == nil { await owner.account.refresh() } }
            if let message = owner.account.message { Text(message).foregroundStyle(.secondary) }
        }
        Section {
            if owner.routes.isEmpty && !owner.verifyingRoutes {
                Text(L("暂无可用线路，可从快捷面板「＋」导入。", "No available routes. Import with + in the quick panel.")).foregroundStyle(.secondary)
            }
            ForEach(owner.routes, id: \.id) { route in
                    let ban = owner.banInfo(for: route)
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(route.name).font(.headline).lineLimit(1).truncationMode(.middle).help(route.name)
                            Text(ban?.detail ?? route.host).font(.callout).foregroundStyle(.secondary)
                                .lineLimit(2).truncationMode(.middle).help(ban?.detail ?? route.host)
                        }
                        Spacer()
                        Button(L("启动", "Start")) { launching = route.name; owner.launch(route) }
                            .fixedSize().disabled(ban != nil || owner.isOpeningRoute || owner.verifyingRoutes)
                            .accessibilityLabel(L("启动 ", "Start ") + route.name)
                    }
            }
            if let error = owner.routeError { Text(error).foregroundStyle(.red) }
            else if let launching {
                Text(owner.isOpeningRoute ? L("正在启动…", "Starting…") : L("已向终端发送「\(launching)」启动请求。", "Requested \(launching) in Terminal."))
            }
        } header: {
            HStack {
                Text(L("第三方线路", "Third-party routes"))
                Spacer()
                Text(owner.currentModelTriggerLabel).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .task {
            if previewHome == nil && !owner.fetchedRoutes && !owner.verifyingRoutes { await owner.reloadRoutes(force: false) }
        }
    }
}

struct LanguagePicker: View {
    var body: some View {
        Picker(L("语言", "Language"), selection: Binding(
            get: { AppLanguage.shared.choice },
            set: { choice in
                AppLanguage.shared.select(choice)
                (NSApp.delegate as? AppDelegate)?.languageChanged()
            }
        )) {
            Text(L("跟随系统", "System")).tag(LanguageChoice.system)
            Text("简体中文").tag(LanguageChoice.chinese)
            Text("English").tag(LanguageChoice.english)
        }
    }
}
