import ButlerCore
import Foundation
import Testing
@testable import ClaudeCodeButlerApp

struct UpdateHandoffTests {
    @Test func onlyRecognizeLegacyUpdaterFromSameSwap() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("Claude Code 管家.app")
        let stage = root.appendingPathComponent(".butler-" + UUID().uuidString)
        let contents = stage.appendingPathComponent("Claude Code 管家.app/Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let executable = contents.appendingPathComponent("MacOS/ClaudeCodeButler")
        func write(_ version: String, id: String = AppConfig.current.bundleIdentifier) throws {
            let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version,
                        "CFBundleExecutable": "ClaudeCodeButler"]
            try PropertyListEncoder().encode(info).write(to: contents.appendingPathComponent("Info.plist"))
        }
        for version in ["0.2.2", "0.2.3"] {
            try write(version)
            #expect(UpdateHandoff.legacyStage(executable: executable, target: target)?.path == stage.path)
        }
        let other = root.appendingPathComponent("other/Test.app")
        #expect(UpdateHandoff.legacyStage(executable: executable, target: other) == nil)
        #expect(UpdateHandoff.legacyStage(executable: contents.appendingPathComponent("MacOS/Other"), target: target) == nil)
        try write("0.2.3", id: "other")
        #expect(UpdateHandoff.legacyStage(executable: executable, target: target) == nil)
        try write("0.2.4")
        #expect(UpdateHandoff.legacyStage(executable: executable, target: target) == nil)
    }
}
