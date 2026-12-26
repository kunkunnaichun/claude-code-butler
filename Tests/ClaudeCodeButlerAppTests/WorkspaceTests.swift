import SwiftUI
import AppKit
import ButlerCore
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct WorkspaceTests {
    @Test func searchSettings() {
        let navigation = WorkspaceNavigation()
        navigation.query = "活跃日历"
        #expect(navigation.searching)
        #expect(WorkspacePage.matches(navigation.query) == [.general])
        #expect(WorkspacePage.matches("  theme   GLASS ") == [.studio])
        #expect(WorkspacePage.matches("pricing") == [.account])
        #expect(WorkspacePage.matches("????").isEmpty)
        navigation.open(.location)
        #expect(navigation.page == .location && !navigation.searching)
    }

    @Test func dockChoicesAndSelection() throws {
        _ = NSApplication.shared
        let delegate = AppDelegate()
        var preferences = AppPreferences()
        preferences.entryLocation = .dock
        preferences.iconChoice = "Lantern"
        let menu = delegate.dockMenu(preferences: preferences)
        let icons = try #require(menu.item(withTitle: "应用图标")?.submenu)
        let locations = try #require(menu.item(withTitle: "显示位置")?.submenu)
        #expect(icons.items.compactMap { $0.representedObject as? String } == SeasonalIcon.choices.map { $0.0 })
        #expect(icons.items.filter { $0.state == .on }.map { $0.title } == ["元宵"])
        #expect(locations.items.filter { $0.state == .on }.map { $0.title } == ["程序坞"])
        #expect(menu.item(withTitle: "设置…")?.keyEquivalent == ",")
        #expect(menu.item(withTitle: "新建 Claude Code 会话…")?.target === delegate)
        #expect(icons.items.filter { $0.image != nil }.count == SeasonalIcon.choices.count)
    }

    @Test func settingsAreIndependent() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let owner = ButlerViewModel(storagePaths: paths)
        try owner.applyAppearance(.classic)
        let preview = try StudioSession(owner: owner)
        preview.model.preferences.panelAppearance = .graphite
        try owner.applyEntry(location: .dock, icon: "auto")
        try owner.applyEntry(location: owner.preferences.entryLocation, icon: "Lantern")
        try owner.applyGeneral(autoCheck: false, modelPicker: "modern")
        let saved = ButlerViewModel(storagePaths: paths).preferences
        #expect(saved.entryLocation == .dock)
        #expect(saved.iconChoice == "Lantern")
        #expect(saved.panelAppearance == .classic)
        #expect(!saved.autoCheckUpdates)
        #expect(saved.modelPickerStyle == "modern")
        #expect(preview.model.preferences.panelAppearance == .graphite)
        #expect(!owner.isOpeningRoute)
    }
}

extension WorkspaceTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_WORKSPACE_CAPTURE"] != nil))
    func workspaceScreens() async throws {
        configureVisualLanguage()
        _ = NSApplication.shared
        let output = try #require(ProcessInfo.processInfo.environment["BUTLER_WORKSPACE_CAPTURE"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        let usage = vm.claudeUsage
        vm.account.probe = {
            AccountSnapshot(official: .subscription(plan: "Enterprise", maskedEmail: "d***@example.org"),
                            configured: .api, gatewayHost: "route-1.example.org", desktop: L("官方模式", "Official mode"))
        }
        await vm.account.refresh()
        for (width, height, scheme) in [(665, 510, ColorScheme.light), (775, 686, .dark)] {
            vm.preferences.showActivity = scheme == .dark
            vm.preferences.modelPickerStyle = scheme == .dark ? "modern" : "legacy"
            vm.preferences.quotaDisplay = scheme == .dark ? .used : .remaining
            let notice = BalanceNoticePreview(route: String(repeating: "Sample route ", count: 10),
                                              limit: BalanceAlert(threshold: 10, unit: "USD", scope: .account).label,
                                              icon: "Clawd-Classic")
                .frame(width: 376)
                .background(.background)
                .environment(\.colorScheme, scheme)
            let noticeHost = NSHostingView(rootView: notice)
            noticeHost.frame.size = noticeHost.fittingSize
            noticeHost.layoutSubtreeIfNeeded()
            #expect(noticeHost.bounds.width == 376)
            let rendered = try #require(noticeHost.bitmapImageRepForCachingDisplay(in: noticeHost.bounds))
            noticeHost.cacheDisplay(in: noticeHost.bounds, to: rendered)
            try rendered.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output + "/alert-\(width).png"))
            func capture(_ page: WorkspacePage, suffix: String = "") throws {
                let original = vm.preferences
                vm.claudeUsage = usage
                let navigation = WorkspaceNavigation()
                navigation.page = page
                let view = WorkspaceDetail(owner: vm, navigation: navigation)
                    .environment(\.previewDesktopHome, home)
                    .environment(\.controlActiveState, .key)
                    .frame(width: CGFloat(width), height: CGFloat(height))
                    .background(.background).environment(\.colorScheme, scheme)
                let host = NSHostingView(rootView: view)
                host.frame.size = host.fittingSize
                host.layoutSubtreeIfNeeded()
                #expect(host.bounds.width == CGFloat(width))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let data = try #require(bitmap.representation(using: .png, properties: [:]))
                try data.write(to: URL(fileURLWithPath: output + "/\(page)\(suffix)-\(width).png"))
                #expect(vm.preferences == original)
                #expect(!vm.dashboardReady && !vm.isOpeningRoute)
            }
            vm.preferences.entryLocation = .both
            vm.preferences.showQuota = true
            for page in [WorkspacePage.account, .session, .general, .icons, .location, .about] {
                try capture(page)
            }
            for mode in [EntryLocation.menu, .dock] {
                vm.preferences.entryLocation = mode
                try capture(.location, suffix: "-\(mode.rawValue)")
            }
            vm.preferences.showQuota = false
            try capture(.general, suffix: "-hidden")
        }
        #expect(!FileManager.default.fileExists(atPath: vm.storagePaths.settingsFileURL.path))
    }
}
