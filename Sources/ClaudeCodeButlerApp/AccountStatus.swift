import Foundation
import ButlerCore

enum CLIIdentity: Equatable, Sendable {
    case missing, unavailable, signedOut, api, token, provider, unknown
    case subscription(plan: String?, maskedEmail: String?)

    private struct Response: Decodable {
        let loggedIn: Bool
        let authMethod: String?
        let apiProvider: String?
        let subscriptionType: String?
        let email: String?
    }

    static func decode(_ text: String?) -> Self {
        guard let text, let result = try? JSONDecoder().decode(Response.self, from: Data(text.utf8)) else {
            return .unavailable
        }
        guard result.loggedIn else { return .signedOut }
        if let provider = result.apiProvider, provider.lowercased() != "firstparty" { return .provider }
        switch result.authMethod?.lowercased() {
        case "claude.ai", "claudeai", "claude_ai":
            let plans = ["pro": "Pro", "max": "Max", "team": "Team", "enterprise": "Enterprise"]
            let plan = result.subscriptionType.flatMap { plans[$0.lowercased()] }
            var masked: String?
            if let email = result.email, email.count < 255, !email.contains(where: { $0.isWhitespace }) {
                let parts = email.split(separator: "@", omittingEmptySubsequences: false)
                if parts.count == 2, let initial = parts[0].first, !parts[1].isEmpty {
                    masked = "\(initial)***@\(parts[1])"
                }
            }
            return .subscription(plan: plan, maskedEmail: masked)
        case "api_key", "apikey", "api-key", "console": return .api
        case "oauth_token", "auth_token", "token": return .token
        default: return .unknown
        }
    }

    var title: String {
        switch self {
        case .missing: L("未找到 Claude CLI", "Claude CLI not found")
        case .unavailable: L("无法读取认证状态", "Cannot read sign-in status")
        case .signedOut: L("未登录", "Signed out")
        case .api: L("API 认证", "API authentication")
        case .token: L("令牌认证", "Token authentication")
        case .provider: L("外部服务商", "External provider")
        case .unknown: L("认证方式未知", "Unknown authentication")
        case .subscription(let plan, _): plan.map { L("Claude \($0) · 已登录", "Claude \($0) · Signed in") } ?? L("官方账户 · 已登录", "Official account · Signed in")
        }
    }

    var canStart: Bool {
        if case .subscription = self { return true }
        return false
    }
}

enum OfficialCLI {
    enum Action: Sendable { case status, login, session }

    // These overrides are removed from the child only. Terminal shells can
    // reintroduce them, so the probe and interactive command use the same env.
    static let overrides = [
        "ANTHROPIC_BASE_URL", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_CUSTOM_HEADERS",
        "ANTHROPIC_MODEL", "ANTHROPIC_DEFAULT_OPUS_MODEL", "ANTHROPIC_DEFAULT_SONNET_MODEL",
        "ANTHROPIC_DEFAULT_HAIKU_MODEL", "ANTHROPIC_SMALL_FAST_MODEL", "CLAUDE_CODE_OAUTH_TOKEN",
        "CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR", "CLAUDE_CODE_API_KEY_FILE_DESCRIPTOR",
        "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
        "CLAUDE_CODE_USE_GATEWAY", "CLAUDE_CODE_USE_ANTHROPIC_AWS", "CLAUDE_CODE_SUBAGENT_MODEL",
        "CLAUDE_CONFIG_DIR", "CLAUDECODE"
    ]

    static func request(_ action: Action, executable: String, home: URL) -> TerminalLaunchRequest {
        var args = overrides.flatMap { ["-u", $0] }
        args += [executable, "--setting-sources", ""]
        switch action {
        case .status: args += ["auth", "status", "--json"]
        case .login: args += ["auth", "login", "--claudeai"]
        case .session: break
        }
        return TerminalLaunchRequest(executablePath: "/usr/bin/env", arguments: args, workingDirectory: home.path)
    }

    static func permits(_ action: Action, expected: CLIIdentity?, current: CLIIdentity) -> Bool {
        guard expected == current else { return false }
        switch action {
        case .login: return current == .signedOut
        case .session: return current.canStart
        case .status: return false
        }
    }

    static func check(_ executable: String, home: URL) -> CLIIdentity {
        let request = request(.status, executable: executable, home: home)
        // Claude exits 1 with valid JSON when the user is signed out.
        let output = LocalProcessRunner.capture(request.executablePath, request.arguments,
                                               timeout: 8, acceptedCodes: [0, 1], directory: home)
        return CLIIdentity.decode(output)
    }

    static func gateway(home: URL, environment: [String: String]) -> String? {
        struct Settings: Decodable {
            struct Env: Decodable { let ANTHROPIC_BASE_URL: String? }
            let env: Env?
        }
        let directory = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".claude")
        let data = try? Data(contentsOf: directory.appendingPathComponent("settings.json"))
        let settings = data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        guard let raw = environment["ANTHROPIC_BASE_URL"] ?? settings?.env?.ANTHROPIC_BASE_URL,
              let host = URL(string: raw)?.host?.lowercased(), host != "api.anthropic.com" else { return nil }
        return host
    }
}

struct AccountSnapshot: Sendable {
    let official: CLIIdentity
    let configured: CLIIdentity
    let gatewayHost: String?
    let desktop: String

    static func read(home: URL, installed: Bool) -> Self {
        let desktop: String
        if !installed { desktop = L("未安装 Claude Desktop", "Claude Desktop not installed") }
        else if let status = try? DesktopProfiles(home: home).status() {
            desktop = status.usesGateway ? L("第三方配置 · ", "Third-party profile · ") + status.title + (status.needsRepair ? L("（需修复）", " (needs repair)") : "")
                : L("官方模式 · 登录状态请在桌面端确认", "Official mode · Check sign-in in Claude Desktop")
        } else { desktop = L("无法读取桌面配置", "Cannot read desktop configuration") }

        guard let cli = ClaudeLauncher.findExecutable(homeDirectory: home) else {
            return Self(official: .missing, configured: .missing, gatewayHost: nil, desktop: desktop)
        }
        let host = OfficialCLI.gateway(home: home, environment: ProcessInfo.processInfo.environment)
        let configured = CLIIdentity.decode(LocalProcessRunner.capture(cli, ["auth", "status", "--json"],
            timeout: 8, acceptedCodes: [0, 1], directory: home))
        return Self(official: OfficialCLI.check(cli, home: home), configured: configured,
                    gatewayHost: host, desktop: desktop)
    }
}

@MainActor @Observable
final class AccountState {
    private(set) var snapshot: AccountSnapshot?
    private(set) var busy = false
    private(set) var message: String?
    private(set) var updated: Date?
    var probe: (@Sendable () -> AccountSnapshot)?

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let installed = ClaudeDesktop.path != nil
        let probe = probe
        snapshot = await Task.detached(priority: .utility) {
            probe?() ?? AccountSnapshot.read(home: FileManager.default.homeDirectoryForCurrentUser, installed: installed)
        }.value
        updated = .now
        message = nil
    }

    func start(_ action: OfficialCLI.Action, adapter: any TerminalAdapter) async {
        guard !busy, action != .status else { return }
        busy = true
        defer { busy = false }
        message = nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let cli = ClaudeLauncher.findExecutable() else { message = L("未找到 Claude CLI。", "Claude CLI not found."); return }
        let current = await Task.detached(priority: .utility) { OfficialCLI.check(cli, home: home) }.value
        guard !Task.isCancelled else { return }
        let expected = snapshot?.official
        if let previous = snapshot {
            snapshot = AccountSnapshot(official: current, configured: previous.configured,
                                       gatewayHost: previous.gatewayHost, desktop: previous.desktop)
        }
        guard OfficialCLI.permits(action, expected: expected, current: current) else {
            message = L("认证状态已变化，请刷新后再操作。", "Sign-in status changed. Refresh to continue.")
            return
        }
        let opened = await adapter.launch(OfficialCLI.request(action, executable: cli, home: home))
        message = opened ? (action == .login ? L("请在终端完成登录，然后回来刷新状态。", "Finish signing in in Terminal, then refresh.") : L("已向终端发送官方会话启动请求。", "Official session requested in Terminal."))
            : L("无法打开终端，请检查系统自动化权限。", "Cannot open Terminal. Check Automation permissions.")
    }
}
