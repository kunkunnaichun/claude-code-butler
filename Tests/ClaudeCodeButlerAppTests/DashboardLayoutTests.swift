import AppKit
import SwiftUI
import ButlerCore
import ButlerDesignSystem
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct DashboardLayoutTests {
    @Test func packageVersions() throws {
        for var theme in ThemePackage.examples {
            let old = try theme.encoded()
            #expect(try ThemePackage.decode(old).layout == nil)
            theme.arrangement = DashboardLayout(terminal: [.usage, .models, .sessions], desktop: [.controls], gap: 6, native: true)
            #expect(try ThemePackage.decode(theme.encoded()) == theme)
            let data = try theme.encoded()
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let layout = try #require(object["layout"] as? [String: Any])
            for (key,value) in [("terminal",["usage","usage"] as Any),("terminal",["quota"]),("desktop",["routes"]),
                                ("terminal",["controls"]),("desktop",["controls","models"]),("gap",17),("gap",3),
                                ("script","x"),("native",1)] {
                var edited = object, bad = layout
                bad[key] = value
                edited["layout"] = bad
                let raw = try JSONSerialization.data(withJSONObject: edited)
                #expect(throws: ThemeIssue.self) { try ThemePackage.decode(raw) }
            }
        }
    }

    @Test func presetsAndPairing() throws {
        for preset in LayoutPreset.allCases {
            let layout = DashboardLayout(terminal: preset.items(desktop: false), desktop: preset.items(desktop: true))
            try layout.validate()
            #expect(!layout.rows(showQuota: false).contains { $0.id == .quota })
        }
        var layout = DashboardLayout(terminal: [.sessions, .models, .usage])
        #expect(layout.rows(showQuota: true).first?.second == .models)
        layout.paired = false
        #expect(layout.rows(showQuota: true).count == 3)
    }

    @Test func corruptEntryDoesNotEraseLibrary() throws {
        let saved = SavedTheme(id: UUID(), package: ThemePackage.examples[0])
        var prefs = AppPreferences()
        prefs.themes = [saved]
        prefs.activeThemeID = saved.id
        let data = try JSONEncoder().encode(prefs)
        var raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var items = try #require(raw["themes"] as? [Any])
        items.insert(["invalid": 3], at: 0)
        raw["themes"] = items
        let recovered = try JSONDecoder().decode(AppPreferences.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(recovered.themes == [saved])
        #expect(recovered.activeTheme == saved)
    }

    @Test func reversibleLayout() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let owner = ButlerViewModel(storagePaths: paths)
        let session = try StudioSession(owner: owner)
        let initial = ThemePackage(name: "Classic", base: .classic)
        session.select(.classic, package: initial, edit: true)
        var item = initial
        item.arrangement = DashboardLayout(terminal: [.usage, .sessions], desktop: [.controls], native: true)
        session.edit(item)
        session.undo()
        #expect(session.model.dashboardTheme == initial)
        session.redo()
        #expect(session.model.dashboardTheme == item)
        #expect(owner.dashboardTheme == nil)
        session.remember(in: owner)
        let reopened = try StudioSession(owner: owner)
        #expect(reopened.model.dashboardTheme == item && reopened.editing)
        reopened.undo()
        #expect(reopened.model.dashboardTheme == initial)
        reopened.remember(in: owner)
        #expect(owner.studioDraft == nil)
        _ = try owner.saveTheme(item, apply: true)
        let restarted = ButlerViewModel(storagePaths: paths)
        #expect(restarted.dashboardTheme == item)
        try restarted.applyAppearance(.classic)
        #expect(restarted.dashboardTheme == nil)
        #expect(restarted.preferences.themes.first?.package == item)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_LAYOUT_STRESS"] != nil))
    func liveEdits() async throws {
        _ = NSApplication.shared
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try StudioPreview.makeModel(home: home)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 650),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        var heights: [CGFloat] = []
        let view = MainDashboardView(viewModel: model, collapse: {}, onToggleWide: { _ in },
            onDashboardHeight: { if let height = $0 { heights.append(height) } })
            .environment(\.previewDesktopHome, home)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        for index in 0..<36 {
            let start = ContinuousClock.now
            var theme = ThemePackage.examples[(index / 3) % 4]
            let preset = LayoutPreset.allCases[index % 3]
            theme.arrangement = DashboardLayout(terminal: preset.items(desktop: false),
                desktop: preset.items(desktop: true), paired: index % 4 != 0,
                gap: 4 + index % 13, native: index % 2 == 0)
            model.previewTheme = theme
            model.preferences.useDesktop = (index / 3) % 2 == 1
            model.preferences.panelAppearance = theme.base
            model.preferences.showQuota = index % 4 != 1
            try await Task.sleep(for: .milliseconds(230))
            #expect(start.duration(to: .now) < .seconds(4))
        }
        #expect(heights.count > 5 && heights.count < 150)
        #expect(!model.dashboardReady)
    }
}
