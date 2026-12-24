import ButlerCore
import Foundation
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct UpdateConsentTests {
    private struct Feed: UpdateProvider {
        let release = UpdateRelease(version: "1.0.0", tagName: "v1.0.0", title: "Patch",
            releaseNotes: "Changes", publishedAt: nil, htmlURL: URL(string: "https://example.org")!)
        func checkForUpdates(currentVersion: String) async -> UpdateCheckOutcome {
            .updateAvailable(release)
        }
    }

    @Test func backgroundOnlyNotifies() async {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        let feed = Feed()
        await vm.checkForUpdates(using: feed)
        #expect(vm.availableUpdate == feed.release)
        #expect(!vm.showUpdateSheet)
        #expect(vm.installProgress == nil)
        #expect(vm.installError == nil)
        vm.showUpdateSheet = true
        vm.showUpdateSheet = false
        await vm.installUpdate(confirmed: feed.release)
        #expect(vm.availableUpdate == feed.release)
        #expect(vm.installProgress == nil)
        #expect(vm.installError == nil)
    }

    @Test func manualCheckShowsNotesEvenWhenBackgroundChecksAreOff() async {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        vm.preferences.autoCheckUpdates = false
        let feed = Feed()
        await vm.checkForUpdates(using: feed)
        #expect(vm.availableUpdate == nil)
        await vm.checkForUpdates(manual: true, using: feed)
        #expect(vm.showUpdateSheet)
        #expect(vm.availableUpdate?.releaseNotes == "Changes")
        vm.skipAvailableUpdate()
        #expect(vm.preferences.skippedVersion == feed.release.version)
        #expect(vm.availableUpdate == nil)
        #expect(!vm.showUpdateSheet)
        #expect(vm.installProgress == nil)
    }
}
