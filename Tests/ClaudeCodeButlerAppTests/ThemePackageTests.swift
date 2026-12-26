import AppKit
import ButlerCore
import ButlerDesignSystem
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct ThemePackageTests {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Themes/示例")
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    @Test func roundTrip() throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "butlertheme" }
        #expect(files.count >= 4)
        for file in files {
            let item = try ThemePackage.read(file)
            #expect(try ThemePackage.decode(item.encoded()) == item)
        }
    }

    @Test func validation() throws {
        let data = try ThemePackage(name: "Test", base: .classic).encoded()
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for (key, value) in ["name":"../test", "author":"https://example.org", "script":"run", "schemaVersion":2,
                             "base":"other", "accent":"#123", "tint":"#12345Z", "texture":"shader",
                             "radius":25, "strength":81, "border":-1] as [String:Any] {
            var edited = object
            edited[key] = value
            let invalid = try JSONSerialization.data(withJSONObject: edited)
            #expect(throws: ThemeIssue.self) { try ThemePackage.decode(invalid) }
        }
        #expect(throws: ThemeIssue.self) { try ThemePackage.decode(Data(count: 65537)) }
    }

    @Test func library() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let owner = ButlerViewModel(storagePaths: paths)
        let studio = try StudioSession(owner: owner)
        var item = ThemePackage(name: "Test", base: .classic)
        studio.select(.classic, package: item, edit: true)
        #expect(!studio.model.dashboardReady && owner.preferences.themes.isEmpty)
        let id = try owner.saveTheme(item, apply: false)
        #expect(owner.preferences.panelAppearance == .liquid && owner.preferences.activeTheme == nil)
        #expect(throws: ThemeIssue.self) { try owner.saveTheme(item, apply: true) }
        item.name = "Renamed"
        _ = try owner.saveTheme(item, replacing: id, apply: true)
        let next = ButlerViewModel(storagePaths: paths)
        #expect(next.preferences.activeTheme?.package == item)
        #expect(throws: ThemeIssue.self) { try next.deleteTheme(id) }
        try next.applyAppearance(.classic)
        #expect(ButlerViewModel(storagePaths: paths).preferences.activeTheme == nil)
        try next.deleteTheme(id)
        #expect(ButlerViewModel(storagePaths: paths).preferences.themes.isEmpty)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_THEME_CAPTURE"] != nil))
    func themeWindow() async throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_THEME_CAPTURE"])
        defer { try? FileManager.default.removeItem(at: home) }
        _ = NSApplication.shared
        let owner = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        for (name,w,h) in [("月港",940,686),("松烟",830,510),("杏笺",940,686),("紫电",940,686),("总览",940,686),("专注",830,510),("桌面",940,686),("",830,510)] {
            owner.preferences.useDesktop = name == "桌面"
            if ["总览","专注","桌面"].contains(name) {
                let preset: LayoutPreset = name == "专注" ? .focus : .overview
                var item = ThemePackage(name: name, base: name == "专注" ? .classic : .liquid)
                item.arrangement = DashboardLayout(terminal: preset.items(desktop: false),
                    desktop: preset.items(desktop: true), gap: 8, native: true)
                owner.incomingTheme = item
            } else if !name.isEmpty { owner.incomingTheme = try ThemePackage.read(folder.appendingPathComponent(name + ".butlertheme")) }
            let studio = StudioWindowController(owner: owner, rememberFrame: false)
            let window = studio.window
            window.ignoresMouseEvents = true
            window.level = .floating
            window.setContentSize(NSSize(width: w, height: h))
            window.center()
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(950))
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/theme-\(name).png"]
            try capture.run()
            capture.waitUntilExit()
            #expect(capture.terminationStatus == 0)
            #expect(owner.incomingTheme == nil && owner.preferences.themes.isEmpty)
            window.close()
        }
    }
}
