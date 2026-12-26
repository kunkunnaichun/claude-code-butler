import ButlerCore
import Foundation
import Testing
@testable import ClaudeCodeButlerApp

struct AccountTests {
    @Test func officialPlansAndRedaction() {
        for plan in ["Pro", "Max", "Team", "Enterprise"] {
            let response = #"{"loggedIn":true,"apiProvider":"firstParty","authMethod":"claude.ai","email":"demo@example.org","subscriptionType":"\#(plan.lowercased())"}"#
            let identity = CLIIdentity.decode(response)
            #expect(identity == .subscription(plan: plan, maskedEmail: "d***@example.org"))
            #expect(identity.canStart)
        }
        let other = CLIIdentity.decode(#"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"other"}"#)
        #expect(other == .subscription(plan: nil, maskedEmail: nil))
    }

    @Test func ambiguousAuthDoesNotProveSubscription() {
        #expect(CLIIdentity.decode(nil) == .unavailable)
        #expect(CLIIdentity.decode("invalid") == .unavailable)
        #expect(CLIIdentity.decode(#"{"loggedIn":true,"authMethod":"api_key","subscriptionType":"max"}"#) == .api)
        #expect(CLIIdentity.decode(#"{"loggedIn":false,"authMethod":"claude.ai"}"#) == .signedOut)
        #expect(CLIIdentity.decode(#"{"loggedIn":true,"authMethod":"oauth_token","apiProvider":"firstParty"}"#) == .token)
        #expect(CLIIdentity.decode(#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"vertex"}"#) == .provider)
        #expect(CLIIdentity.decode(#"{"loggedIn":true}"#) == .unknown)
    }

    @Test func statusAndTerminalUseSameSettings() {
        let folder = URL(fileURLWithPath: "/tmp/home name")
        let path = "/tmp/cli path/claude"
        let status = OfficialCLI.request(.status, executable: path, home: folder)
        let login = OfficialCLI.request(.login, executable: path, home: folder)
        let session = OfficialCLI.request(.session, executable: path, home: folder)
        #expect(session.executablePath == "/usr/bin/env")
        #expect(session.environment.isEmpty)
        #expect(session.arguments.suffix(3) == [path, "--setting-sources", ""])
        #expect(status.arguments == session.arguments + ["auth", "status", "--json"])
        #expect(login.arguments == session.arguments + ["auth", "login", "--claudeai"])
        for key in ["ANTHROPIC_API_KEY", "ANTHROPIC_BASE_URL", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN"] {
            #expect(ClaudeLauncher.shellCommand(for: session).contains("'-u' '\(key)'"))
        }
        #expect(!session.arguments.contains("--settings"))
        #expect(!session.arguments.contains("--continue"))
    }

    @Test func refuseChangedAccountOrUnknownState() {
        let pro = CLIIdentity.subscription(plan: "Pro", maskedEmail: nil)
        #expect(OfficialCLI.permits(.session, expected: pro, current: pro))
        #expect(OfficialCLI.permits(.login, expected: .signedOut, current: .signedOut))
        #expect(!OfficialCLI.permits(.login, expected: .signedOut, current: pro))
        #expect(!OfficialCLI.permits(.session, expected: pro, current: .signedOut))
        #expect(!OfficialCLI.permits(.session, expected: pro, current: .subscription(plan: "Team", maskedEmail: nil)))
        for state in [CLIIdentity.api, .provider, .token, .unknown, .missing, .unavailable] {
            #expect(!OfficialCLI.permits(.session, expected: state, current: state))
            #expect(!OfficialCLI.permits(.login, expected: state, current: state))
        }
    }

    @Test func gatewayReportsOnlyHost() {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let env = ["ANTHROPIC_BASE_URL":"https://example.org/path?value=demo"]
        #expect(OfficialCLI.gateway(home: home, environment: env) == "example.org")
        #expect(OfficialCLI.gateway(home: home, environment: ["ANTHROPIC_BASE_URL":"https://api.anthropic.com"]) == nil)
    }

    @Test(arguments: ["exec sleep 3", "exec 1>&-; exec sleep 3"])
    func cancelHelperDuringReadOrExit(_ script: String) async throws {
        let worker = Task.detached {
            LocalProcessRunner.capture("/bin/sh", ["-c", script])
        }
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        worker.cancel()
        let result = await worker.value
        #expect(result == nil)
        #expect(start.duration(to: .now) < .seconds(1))
    }

    @Test func captureBoundsInheritedOutput() {
        let start = ContinuousClock.now
        let result = LocalProcessRunner.capture("/bin/sh", ["-c", "sleep 2 & printf ok"], timeout: 0.15)
        #expect(result == nil)
        #expect(start.duration(to: .now) < .milliseconds(1500))
        let large = LocalProcessRunner.capture("/usr/bin/head", ["-c", "262144", "/dev/zero"])
        #expect(large?.utf8.count == 262144)
    }

    @Test func nonzeroStatusRequiresExplicitOptIn() {
        let args = ["-c", "printf '%s' '{\"loggedIn\":false}'; exit 1"]
        #expect(LocalProcessRunner.capture("/bin/sh", args) == nil)
        #expect(CLIIdentity.decode(LocalProcessRunner.capture("/bin/sh", args, acceptedCodes: [0,1])) == .signedOut)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_AUTH_SMOKE"] != nil))
    func localStatusOnly() throws {
        let path = try #require(ClaudeLauncher.findExecutable())
        let result = OfficialCLI.check(path, home: FileManager.default.homeDirectoryForCurrentUser)
        #expect(result != .unavailable)
    }
}
