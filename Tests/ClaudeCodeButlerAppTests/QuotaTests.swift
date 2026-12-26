import Foundation
import ButlerCore
import Testing
@testable import ClaudeCodeButlerApp

struct QuotaTests {
    @Test func direction() {
        for used in 0...100 {
            #expect(QuotaDisplay.remaining.value(used: used) == 100 - used)
            #expect(QuotaDisplay.used.value(used: used) == used)
        }
        #expect(QuotaDisplay.remaining.value(used: 100) == 0)
        #expect(QuotaDisplay.remaining.value(used: -1) == 100)
    }

    @Test @MainActor func savedDirectionAndVisibility() throws {
        let old = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(old.quotaDisplay == .remaining && old.showQuota)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let vm = ButlerViewModel(storagePaths: paths)
        try vm.applyAppearance(.classic)
        try vm.setQuota(mode: .used)
        try vm.setQuota(visible: false)
        let saved = ButlerViewModel(storagePaths: paths).preferences
        #expect(saved.quotaDisplay == .used && !saved.showQuota)
        #expect(saved.panelAppearance == .classic)
    }

    @Test func snapshotOnlyAcceptsFreshWindows() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let now = Date.now.timeIntervalSince1970
        let json = #"{"private":"unused","rate_limits":{"five_hour":{"used_percentage":36,"resets_at":\#(now+5000)},"seven_day":{"used_percentage":100,"resets_at":\#(now-10)}}}"#
        try QuotaSnapshot.record(Data(json.utf8), paths: paths)
        let value = try #require(QuotaSnapshot.read(paths))
        #expect(value.five_hour?.used_percentage == 36)
        #expect(value.seven_day == nil)
        #expect(QuotaSnapshot.read(paths, now: .now.addingTimeInterval(910)) == nil)
        let saved = try String(contentsOf: QuotaSnapshot.location(paths), encoding: .utf8)
        #expect(!saved.contains("unused"))
        try QuotaSnapshot.record(Data("{}".utf8), paths: paths)
        #expect(QuotaSnapshot.read(paths) == nil)
    }
}
