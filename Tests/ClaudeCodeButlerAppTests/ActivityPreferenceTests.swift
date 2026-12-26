import ButlerCore
import Foundation
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct ActivityPreferenceTests {
    @Test func restoreSelectionAndKeepOtherPreferences() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let model = ButlerViewModel(storagePaths: paths)
        #expect(!model.preferences.showActivity)
        try model.applyAppearance(.classic)
        try model.setQuota(mode: .used)
        try model.setActivity(true)
        let restored = ButlerViewModel(storagePaths: paths)
        #expect(restored.preferences.showActivity)
        #expect(restored.preferences.panelAppearance == .classic)
        #expect(restored.preferences.quotaDisplay == .used)
        try restored.setActivity(false)
        #expect(!ButlerViewModel(storagePaths: paths).preferences.showActivity)
        let old = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"showQuota":false}"#.utf8))
        #expect(!old.showActivity && !old.showQuota)
    }

    @Test func failedSavePreservesCurrentChart() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let model = ButlerViewModel(storagePaths: paths)
        try FileManager.default.createDirectory(at: paths.settingsFileURL, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try model.setActivity(true) }
        #expect(!model.preferences.showActivity)
    }

    @Test func cancelledScanKeepsLastSnapshot() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try StudioPreview.makeModel(home: home)
        let snapshot = try #require(model.claudeUsage)
        let task = Task { @MainActor in await model.refreshUsage() }
        task.cancel()
        await task.value
        #expect(model.claudeUsage == snapshot)
    }
}
