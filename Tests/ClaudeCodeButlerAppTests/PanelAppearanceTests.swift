import ButlerCore
import ButlerDesignSystem
import Foundation
import Testing
@testable import ClaudeCodeButlerApp

@Suite("Shared panel appearance")
struct PanelAppearanceTests {
    @Test("Existing settings default to liquid glass without changing the selected client or model picker")
    func upgrade() throws {
        let data = Data(#"{"useDesktop":true,"modelPickerStyle":"modern","enable1M":true,"autoCheckUpdates":false}"#.utf8)
        let settings = try JSONDecoder().decode(AppPreferences.self, from: data)
        #expect(settings.panelAppearance == .liquid)
        #expect(settings.useDesktop == true)
        #expect(settings.modelPickerStyle == "modern")
        #expect(settings.enable1M)
        #expect(!settings.autoCheckUpdates)
    }

    @Test("An unknown appearance value does not invalidate the rest of the settings")
    func unknownValue() throws {
        let data = Data(#"{"panelAppearance":"future","selectedFamily":"opus","useDesktop":false}"#.utf8)
        let settings = try JSONDecoder().decode(AppPreferences.self, from: data)
        #expect(settings.panelAppearance == .liquid)
        #expect(settings.selectedFamily == "opus")
        #expect(settings.useDesktop == false)
    }

    @Test("Both clients share one saved appearance across relaunches")
    @MainActor func roundTrip() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        try paths.ensureDirectories()
        var model = ButlerViewModel(storagePaths: paths)
        #expect(model.preferences.panelAppearance == .liquid)
        model.preferences.modelPickerStyle = "modern"
        model.preferences.sessionLabels = ["session": "Work"]
        for appearance in [PanelAppearance.classic, .liquid] {
            model.preferences.panelAppearance = appearance
            for desktop in [true, false] {
                model.preferences.useDesktop = desktop
                model.savePreferences()
                let reloaded = ButlerViewModel(storagePaths: paths)
                #expect(reloaded.desktopSelected == desktop)
                #expect(reloaded.preferences.panelAppearance == appearance)
                #expect(reloaded.preferences == model.preferences)
                model = reloaded
            }
        }
        #expect(!fm.fileExists(atPath: paths.routesFileURL.path))
    }
}
