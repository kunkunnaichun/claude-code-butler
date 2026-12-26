import SwiftUI
import ButlerCore

extension WorkspacePage {
    var title: String { localizedTitle(rawValue) }
    var subtitle: String {
        switch self {
        case .general: L("语言、主面板和更新", "Language, dashboard and updates")
        case .session: L("选择账户或线路启动终端", "Start a terminal with an account or route")
        case .account: L("登录状态、用量和费用", "Sign-in, usage and costs")
        case .studio: L("面板布局、材质和配色", "Dashboard layout, materials and colors")
        case .icons: L("程序坞中的应用图标", "Application icon in the Dock")
        case .location: L("菜单栏和程序坞", "Menu bar and Dock")
        case .about: L("版本、环境和开源许可", "Version, environment and licenses")
        }
    }

    var searchTerms: String {
        switch self {
        case .general: "语言 English 中文 language 主面板额度 额度条 剩余 已用 quota usage chart activity 用量图表 柱状图 活跃日历 模型选择器 model picker 检查更新 update 数据目录 folder"
        case .session: "新建会话 官方 线路 启动 terminal route"
        case .account: "账户 订阅 登录 价格 单价 费用 cost pricing token 用量 Claude Desktop"
        case .studio: "布局 材质 主题 外观 自定义 编辑 导入 玻璃 黑底 theme color glass classic AI"
        case .icons: "icon 图标 节日 自动"
        case .location: "位置 Dock menu bar 菜单栏 程序坞"
        case .about: "关于 版本 密钥 仓库 开源 许可 license CLI version"
        }
    }

    static func matches(_ query: String) -> [Self] {
        let words = query.split(whereSeparator: { $0.isWhitespace })
        return [.general, .session, .account, .studio, .icons, .location, .about].filter { page in
            let text = [page.title, page.subtitle, page.searchTerms].joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains(String($0)) }
        }
    }
}

struct WorkspaceSidebar: View {
    let navigation: WorkspaceNavigation
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                row(.general)
                heading(L("功能", "Features"))
                row(.session)
                row(.account)
                heading(L("自定义", "Customize"))
                row(.studio)
                row(.icons)
                row(.location)
                heading(L("系统", "System"))
                row(.about)
            }.padding(.horizontal, 10)
        }
        .safeAreaInset(edge: .top, spacing: 0) { search }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .frame(minWidth: 230, maxWidth: 230)
        .navigationSplitViewColumnWidth(min: 230, ideal: 230, max: 230)
        .toolbar(removing: .sidebarToggle)
        .background {
            Button("") { focused = true }.keyboardShortcut("f", modifiers: .command).hidden()
        }
    }

    private var search: some View {
        @Bindable var state = navigation
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("搜索设置…", "Search settings…"), text: $state.query)
                .textFieldStyle(.plain).focused($focused)
                .onSubmit {
                    if navigation.searching, let first = WorkspacePage.matches(navigation.query).first {
                        navigation.open(first)
                        focused = false
                    }
                }
                .onExitCommand { navigation.query = ""; focused = false }
            if !navigation.query.isEmpty {
                Button { navigation.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }
        }
        .font(.callout).padding(.vertical, 5).padding(.horizontal, 8)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 8)
    }

    private func heading(_ label: String) -> some View {
        Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.leading, 8).padding(.top, 12).padding(.bottom, 4)
    }

    private func row(_ page: WorkspacePage) -> some View {
        let active = !navigation.searching && navigation.page == page
        return Button {
            navigation.open(page)
            focused = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: page.symbol).foregroundStyle(Color.accentColor).frame(width: 18)
                Text(page.title).font(.callout).lineLimit(1)
            }
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.45))
                        .overlay(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.22)))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.28)))
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct WorkspaceResults: View {
    let navigation: WorkspaceNavigation
    var body: some View {
        let results = WorkspacePage.matches(navigation.query)
        if results.isEmpty {
            ContentUnavailableView(L("未找到设置", "No settings found"), systemImage: "magnifyingglass")
        } else {
            Form {
                ForEach(results, id: \.self) { page in
                    Button { navigation.open(page) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: page.symbol).frame(width: 20).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(page.title).font(.headline)
                                Text(page.subtitle).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.formStyle(.grouped)
        }
    }
}
