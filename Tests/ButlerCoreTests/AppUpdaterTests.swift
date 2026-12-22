import Foundation
import Testing
@testable import ButlerCore

struct AppUpdaterTests {
    @Test func onlyNewStableReleases() throws {
        #expect(try AppUpdater.assetName("0.1.2", current: "0.1.1") == "ClaudeCodeButler-0.1.2-arm64.zip")
        for invalid in ["0.1.1", "0.0.9", "0.1.2-beta", "../0.1.2", "0.2.0/extra"] {
            #expect(throws: UpgradeFailure.self) { try AppUpdater.assetName(invalid, current: "0.1.1") }
        }
    }

    @Test(arguments: ["success", "launchFailure", "wrongVersion", "wrongID"])
    func transactionalInstall(_ mode: String) throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: parent) }
        let stage = parent.appendingPathComponent("stage")
        let target = parent.appendingPathComponent("旧版本.app")
        let candidate = stage.appendingPathComponent("Claude Code 管家.app")
        func make(_ url: URL, _ version: String, _ id: String) throws {
            try fm.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": id, "CFBundleExecutable": "ClaudeCodeButler",
                        "CFBundleShortVersionString": version]
            try PropertyListEncoder().encode(info).write(to: url.appendingPathComponent("Contents/Info.plist"))
        }
        let id = AppConfig.current.bundleIdentifier
        try make(target, "0.1.1", id)
        try make(candidate, mode == "wrongVersion" ? "0.1.0" : "0.1.2", mode == "wrongID" ? "other" : id)
        let upgrade = PreparedUpgrade(folder: stage, candidate: candidate, target: target,
                                      currentVersion: "0.1.1", version: "0.1.2")
        var launched = false
        do {
            try upgrade.exchangeAndLaunch { url in
                launched = true
                #expect(AppUpdater.matches(url, version: "0.1.2"))
                #expect(AppUpdater.matches(candidate, version: "0.1.1"))
                if mode == "launchFailure" { throw UpgradeFailure("test failure") }
            }
            #expect(mode == "success")
        } catch { #expect(mode != "success") }
        #expect(launched == (mode == "success" || mode == "launchFailure"))
        #expect(AppUpdater.matches(target, version: mode == "success" ? "0.1.2" : "0.1.1"))
        #expect(!fm.fileExists(atPath: stage.path))
    }
}
