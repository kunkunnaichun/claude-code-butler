import Foundation
import Testing
@testable import ButlerCore

@Suite("M2 Claude Launcher")
struct ClaudeLauncherTests {
    @Test("Prepares 0600 settings file with model override, 1M beta, --continue, and valid cwd")
    func prepareLaunchAndPermissions() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-launch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let route = ResolvedRoute(
            entry: RouteEntry(
                id: "provider:launch",
                name: "Launch Test",
                host: "api.example.com",
                baseURL: "https://api.example.com",
                topUpURL: "https://api.example.com",
                source: .managed
            ),
            credentials: RouteCredentials(
                baseURL: "https://api.example.com",
                authToken: "sk-launch-1234567890"
            )
        )

        let prepared = try ClaudeLauncher.prepareLaunch(
            executablePath: "/usr/local/bin/claude",
            route: route,
            modelOverride: "claude-opus-5-5",
            enable1M: true,
            continueSession: true,
            workingDirectory: root.path,
            tempDirectory: root
        )

        #expect(prepared.request.arguments == [
            "--settings", prepared.settingsFileURL.path,
            "--betas", RouteProber.context1MBeta,
            "--continue"
        ])
        #expect(prepared.request.workingDirectory == root.path)

        let attrs = try FileManager.default.attributesOfItem(atPath: prepared.settingsFileURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o600)

        let data = try Data(contentsOf: prepared.settingsFileURL)
        let decoded = try JSONDecoder().decode([String: JSONValue].self, from: data)
        #expect(decoded["model"]?.stringValue == "claude-opus-5-5")
        #expect(decoded["env"]?.objectValue?["ANTHROPIC_AUTH_TOKEN"]?.stringValue == "sk-launch-1234567890")
    }

    @Test("Shell command quotes paths and single quotes safely")
    func posixQuotingSafety() {
        let request = TerminalLaunchRequest(
            executablePath: "/opt/my bin/claude",
            environment: ["FOO": "bar'baz"],
            arguments: ["--settings", "/tmp/a b/settings.json"],
            workingDirectory: "/tmp/project's dir"
        )
        let cmd = ClaudeLauncher.shellCommand(for: request)
        #expect(cmd.contains("cd '/tmp/project'\"'\"'s dir' &&"))
        #expect(cmd.contains("FOO='bar'\"'\"'baz'"))
        #expect(cmd.contains("'/opt/my bin/claude'"))
        #expect(cmd.contains("'/tmp/a b/settings.json'"))
    }
}
