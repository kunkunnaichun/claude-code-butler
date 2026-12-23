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
    @State private var notice: String?
    @State private var choice: DesktopChoice?
    @State private var importing = false
    @State private var selectedModel: String?
    private let theme = ThemePalette.default

    private func refresh() {
        desktopURL = ClaudeDesktop.path
        do { status = try DesktopProfiles().status() }
        catch { status = nil; notice = "无法读取桌面配置：" + error.localizedDescription }
    }

    private func gateway(_ route: RouteEntry) throws -> DesktopGateway {
        guard !viewModel.manualBannedIDs.contains(route.id) else { throw DesktopIssue("线路已暂停") }
        guard let resolved = viewModel.resolvedRoutesByID[route.id] else { throw DesktopIssue("请重新校验线路") }
        let models = route.supportedModels.isEmpty ? [route.model] + route.models : route.supportedModels
        let preferred = route.model
        let ordered = models.filter { $0 == preferred } + models.filter { $0 != preferred }
        return try DesktopGateway(resolved.credentials, models: ordered.filter { route.modelErrors[$0] == nil })
    }

    private func action(_ label: String, _ symbol: String, primary: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(label, systemImage: symbol)
                .font(FontPalette.sans(size: 12, medium: true))
                .padding(.horizontal, 11).padding(.vertical, 7)
        }
        .buttonStyle(ButlerGlassActionStyle(highlight: primary))
    }

    var body: some View {
        let available = Set(viewModel.routes.flatMap { (try? gateway($0).models) ?? [] }).sorted()
        let chosen = selectedModel.flatMap { available.contains($0) ? $0 : nil }
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 8) {
                RoutesToolbar(viewModel: viewModel, isImporting: $importing) {
                    Menu {
                        Button("跟随线路") { selectedModel = nil }
                        Divider()
                        ForEach(available, id: \.self) { model in
                            Button { selectedModel = model } label: {
                                if model == chosen { Label(model, systemImage: "checkmark") }
                                else { Text(model) }
                            }
                        }
                    } label: {
                        HStack {
                            Text(chosen.map { ModelCatalog.formatDisplayName($0) } ?? "跟随线路")
                                .font(FontPalette.serif(size: 12.5, display: false, medium: true)).lineLimit(1)
                            Spacer(minLength: 3)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 3.5).frame(width: 152)
                    }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(.glass(.clear)).buttonBorderShape(.capsule)
                    .help("选择桌面默认模型，点击线路后确认应用")
                } check: {
                    RouteCheckButton(viewModel: viewModel, usableCount: viewModel.routes.filter {
                        (try? connection($0, chosen)) != nil
                    }.count)
                    .help("重新校验共享线路")
                }
                if viewModel.routes.isEmpty && !importing {
                    if !viewModel.fetchedRoutes || viewModel.verifyingRoutes {
                        HStack { ProgressView().controlSize(.small); Text("正在检查共享线路…") }
                    } else {
                        Text("点击 ＋ 导入线路，或在下方使用官方登录。")
                    }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 100), spacing: 8), count: 2), spacing: 7) {
                        ForEach(viewModel.routes) { route in
                            tile(route, chosen)
                        }
                    }
                }
                if let error = viewModel.routeError {
                    Text(error).font(FontPalette.sans(size: 11.5)).foregroundStyle(theme.terracotta)
                } else if !viewModel.removed.isEmpty {
                    Text("另有 \(viewModel.removed.count) 条未通过校验，详情见终端面板。").foregroundStyle(theme.secondaryText)
                }
            }
            .butlerCrystalCard(theme)

            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: "asterisk").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.terracotta)
                    Text("Claude Desktop").font(FontPalette.serif(size: 14, display: false, medium: true))
                    Spacer()
                    Button { notice = nil; refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).help("重新读取桌面配置")
                }
                if desktopURL != nil {
                    HStack {
                        Text("当前配置").foregroundStyle(theme.secondaryText)
                        Text(status?.title ?? "未能读取").lineLimit(1)
                        Spacer()
                        Text(ClaudeDesktop.instances.isEmpty ? "未运行" : "运行中")
                            .foregroundStyle(theme.secondaryText)
                    }
                } else {
                    Text("未找到 Claude Desktop。安装后点击右上角刷新。")
                }
                if status?.needsRepair == true {
                    Text("管家位置或配置有变化，请重新应用线路。").foregroundStyle(.orange)
                }
                HStack(spacing: 7) {
                    if desktopURL != nil {
                        action("打开桌面端", "arrow.up.forward.app", primary: true) {
                            Task { do { try await ClaudeDesktop.open() } catch { notice = error.localizedDescription } }
                        }
                        action("官方登录", "person.crop.circle") {
                            choice = DesktopChoice(title: "切换到官方登录？",
                                explanation: "使用 Claude 自带的登录方式。保留其他供应商的配置。", action: .official)
                        }.disabled(status == nil)
                    } else {
                        action("下载 Claude", "arrow.down.circle", primary: true) {
                            if let url = URL(string: "https://claude.ai/download") { NSWorkspace.shared.open(url) }
                        }
                    }
                    if status?.canRestore == true {
                        action("恢复原配置", "arrow.uturn.backward") {
                            choice = DesktopChoice(title: "恢复接入管家前的配置？",
                                explanation: "恢复原来的登录模式和选中项，移除管家创建的桌面凭据。终端线路不会删除。",
                                action: .restore)
                        }
                    }
                }
                if viewModel.switchingDesktop {
                    HStack { ProgressView().controlSize(.small); Text("正在等待 Claude 退出并切换配置…") }
                } else if let info = notice ?? viewModel.desktopMessage {
                    Text(info).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            .butlerCrystalCard(theme)
        }
        .font(FontPalette.sans(size: 12))
        .foregroundStyle(theme.primaryText)
        .disabled(viewModel.switchingDesktop)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: viewModel.switchingDesktop) { _, busy in if !busy { refresh() } }
        .alert(item: $choice) { item in
            Alert(title: Text(item.title), message: Text(item.explanation + "\n请先保存工作。管家会请求退出 Claude，应用配置后重新打开。"),
                  primaryButton: .default(Text("应用配置")) {
                      notice = nil
                      viewModel.applyDesktop(item.action)
                  }, secondaryButton: .cancel(Text("取消")))
        }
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
                notice = route.name + " · " + error.localizedDescription
            case .success(let gateway):
                choice = DesktopChoice(title: "使用「\(route.name)」直连？",
                    explanation: "\(gateway.url)\n默认模型：\(gateway.models[0])\n聊天及代码请求将发往此网关，可能产生费用。凭据保存在钥匙串。云端环境和远程控制可能不可用。",
                    action: .route(gateway, id: route.id, name: route.name))
            }
        } label: {
            HStack(spacing: 5) {
                if current {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.terracotta)
                }
                Text(route.name).font(FontPalette.sans(size: 13, medium: true)).lineLimit(1)
                Spacer(minLength: 3)
                Text(gateway.map { ModelCatalog.formatDisplayName($0.models[0]) } ?? (paused ? "已暂停" : "不兼容"))
                    .font(FontPalette.serif(size: 12.5, display: false))
                    .foregroundStyle(gateway == nil ? theme.terracotta : theme.secondaryText).lineLimit(1)
                Image(systemName: gateway == nil ? "info.circle" : "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.tertiaryText)
            }
            .padding(.horizontal, 12).frame(height: 35).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(ButlerGlassActionStyle(routeTile: true, paused: gateway == nil ? 1 : 0, highlight: current))
        .elasticPull(limit: 10)
        .disabled(viewModel.verifyingRoutes || (gateway != nil && (desktopURL == nil || status == nil)))
        .help(route.host + (current ? " · 当前线路，点击重新应用" : ""))
    }
}
