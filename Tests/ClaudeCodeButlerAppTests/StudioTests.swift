import AppKit
import ButlerCore
import ButlerDesignSystem
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct StudioTests {
    @Test func isolatedPreviewAndApply() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let owner = ButlerViewModel(storagePaths: paths)
        owner.preferences.useDesktop = false
        owner.preferences.selectedModel = "demo-model"
        owner.savePreferences()
        let original = owner.preferences
        let bytes = try Data(contentsOf: paths.settingsFileURL)
        var session: StudioSession? = try StudioSession(owner: owner)
        let folder = try #require(session?.home)
        session?.model.preferences.panelAppearance = .paper
        session?.model.preferences.useDesktop = true
        #expect(owner.preferences == original)
        #expect(try Data(contentsOf: paths.settingsFileURL) == bytes)
        #expect(session?.model.dashboardReady == false)
        #expect(session?.model.routes.count == 4)
        session = nil
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(owner.preferences == original)
        try owner.applyAppearance(.paper)
        var expected = original
        expected.panelAppearance = .paper
        #expect(ButlerViewModel(storagePaths: paths).preferences == expected)
        #expect(!FileManager.default.fileExists(atPath: paths.routesFileURL.path))
    }

    @Test func previewAndEditingAreReversible() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let owner = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        let session = try StudioSession(owner: owner)
        let start = owner.preferences
        session.select(.aqua)
        session.beginEditing(owner)
        #expect(session.editing && session.inspector == .layout && session.isNew)
        var draft = try #require(session.package)
        #expect(draft.arrangement.native)
        draft.arrangement.gap = 14
        session.edit(draft)
        #expect(session.dirty)
        session.cancelEditing(owner)
        #expect(!session.editing && session.style == .aqua && session.package == nil)
        session.browse(.featured, owner: owner)
        #expect(session.isNew && !session.editing)
        session.browse(.saved, owner: owner)
        #expect(session.isApplied(owner) && session.collection == .saved)
        #expect(start == owner.preferences)
        #expect(!FileManager.default.fileExists(atPath: owner.storagePaths.settingsFileURL.path))
        session.beginEditing(owner, importing: draft)
        #expect(session.inspector == .info)
        try session.commit(to: owner, apply: false)
        #expect(!session.isApplied(owner) && session.collection == .saved && !session.editing)
        #expect(owner.preferences.panelAppearance == start.panelAppearance)
        try session.commit(to: owner, apply: true)
        #expect(session.isApplied(owner) && owner.preferences.activeTheme?.package == draft)
        session.beginEditing(owner)
        draft.name = ""
        session.edit(draft)
        #expect(throws: ThemeIssue.self) { try session.commit(to: owner, apply: true) }
        #expect(session.editing && session.dirty && owner.preferences.activeTheme?.package.name != "")
        session.cancelEditing(owner)
        #expect(session.isApplied(owner))
    }

    @Test func featuredThemeCannotOverwriteSameNamedTheme() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let owner = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        let example = ThemePackage.examples[0]
        var custom = example
        custom.author = "Author"
        try owner.saveTheme(custom, apply: true)
        let session = try StudioSession(owner: owner)
        session.previewFeatured(example, owner: owner)
        #expect(session.title != custom.name && session.isNew)
        try session.commit(to: owner, apply: true)
        let id = session.selectedID
        session.browse(.featured, owner: owner)
        #expect(id != nil && session.selectedID == id && session.isApplied(owner))
        #expect(owner.preferences.themes.count == 2)
        #expect(owner.preferences.themes.first?.package == custom)
    }

    @Test func failedSavePreservesAppearance() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let owner = ButlerViewModel(storagePaths: paths)
        try fm.createDirectory(at: paths.settingsFileURL, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try owner.applyAppearance(.graphite) }
        #expect(owner.preferences.panelAppearance == .liquid)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_FLOW_CAPTURE"] != nil))
    func scrollingWorkspace() async throws {
        configureVisualLanguage()
        _ = NSApplication.shared
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_FLOW_CAPTURE"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let owner = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        owner.preferences.useDesktop = false
        let sample = try StudioSession(owner: owner)
        let studio = StudioWindowController(owner: owner, initialPage: .general, rememberFrame: false, session: sample)
        let window = studio.window
        defer { window.close() }
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        func capture(_ name: String) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/" + name + ".png"]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }
        for i in 0..<3 {
            try await Task.sleep(for: .milliseconds(i == 0 ? 850 : 1900))
            #expect(window.frame.width >= 830)
            #expect(window.frame.height >= 510)
            try capture("general-\(i)")
        }
        #expect(owner.preferences.showActivity == false)
        studio.navigation.open(.icons)
        try await Task.sleep(for: .milliseconds(700))
        try capture("icons")
        studio.navigation.query = "quota"
        try await Task.sleep(for: .milliseconds(450))
        try capture("search")
        studio.navigation.open(.studio)
        try await Task.sleep(for: .milliseconds(950))
        try capture("library")
        sample.select(.aqua)
        try await Task.sleep(for: .milliseconds(950))
        try capture("preview")
        sample.beginEditing(owner)
        try await Task.sleep(for: .milliseconds(510))
        try capture("layout")
        sample.inspector = .material
        try await Task.sleep(for: .milliseconds(350))
        try capture("original")
        sample.cancelEditing(owner)
        sample.previewFeatured(ThemePackage.examples[1], owner: owner)
        try await Task.sleep(for: .milliseconds(500))
        try capture("featured")
        sample.browse(.saved, owner: owner)
        try await Task.sleep(for: .milliseconds(450))
        try capture("empty")
        sample.restore(owner)
        window.setContentSize(NSSize(width: 830, height: 510))
        try await Task.sleep(for: .milliseconds(540))
        try capture("library-small")
        func scrolls(_ v: NSView) -> [NSScrollView] {
            if let scroll = v as? NSScrollView { return [scroll] }
            return v.subviews.flatMap(scrolls)
        }
        let host = try #require(window.contentView)
        let presets = try #require(scrolls(host).first { (231...320).contains($0.bounds.width) })
        let library = try #require(presets.documentView)
        #expect(library.bounds.height <= presets.contentView.bounds.height + 1)

        owner.incomingTheme = ThemePackage.examples[0]
        try await Task.sleep(for: .milliseconds(680))
        #expect(sample.editing && sample.inspector == .info)
        try capture("info")
        sample.inspector = .material
        try await Task.sleep(for: .milliseconds(450))
        try capture("material")
        sample.inspector = .layout
        try await Task.sleep(for: .milliseconds(450))
        try capture("edit-top")
        #expect(scrolls(host).contains { (231...320).contains($0.bounds.width) })
        #expect(owner.preferences.themes.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: owner.storagePaths.settingsFileURL.path))
        try sample.commit(to: owner, apply: false)
        window.appearance = NSAppearance(named: .darkAqua)
        try await Task.sleep(for: .milliseconds(600))
        try capture("saved")
        #expect(!sample.isApplied(owner) && !sample.model.dashboardReady)

        // Use a long collection so compact editors can fit without scrolling.
        for index in 1...10 {
            var item = ThemePackage.examples[0]
            item.name = "Sample \(index)"
            owner.preferences.themes.append(SavedTheme(id: UUID(), package: item))
        }
        try await Task.sleep(for: .milliseconds(450))
        let scroll = try #require(scrolls(host).first {
            (231...320).contains($0.bounds.width) && ($0.documentView?.bounds.height ?? 0) > $0.contentView.bounds.height
        })
        let content = try #require(scroll.documentView)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: content.bounds.height - scroll.contentView.bounds.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(400))
        #expect(scroll.contentView.bounds.origin.y > 0)
        try capture("library-bottom")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_STUDIO_CAPTURE"] != nil))
    func studioWindow() async throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_STUDIO_CAPTURE"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        _ = NSApplication.shared
        let owner = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        owner.preferences.useDesktop = false
        owner.preferences.panelAppearance = .aqua
        let studio = StudioWindowController(owner: owner, rememberFrame: false)
        let window = studio.window
        var closed = false
        studio.onClose = { closed = true }
        window.ignoresMouseEvents = true
        window.level = .floating
        for (w,h) in [(940,686),(830,510)] {
            window.setContentSize(NSSize(width: w, height: h))
            window.center()
            window.orderFrontRegardless()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(1250))
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/studio-\(w).png"]
            try capture.run()
            capture.waitUntilExit()
            #expect(capture.terminationStatus == 0)
        }
        let projects = owner.storagePaths.claudeProjectsDirectory.appendingPathComponent("sample")
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter()
        var events = [String]()
        for i in 0..<14 {
            let time = stamp.string(from: Date.now.addingTimeInterval(-86400 * Double(i)))
            for j in 0..<(17 - (i * 7 % 16)) {
                events.append(#"{"type":"assistant","timestamp":"\#(time)","message":{"id":"demo-\#(i)-\#(j)","model":"claude-sonnet-4-6","usage":{"input_tokens":1300,"output_tokens":380}}}"#)
            }
        }
        try events.joined(separator: "\n").write(to: projects.appendingPathComponent("example.jsonl"),
                                                   atomically: true, encoding: .utf8)
        owner.account.probe = {
            AccountSnapshot(official: .signedOut, configured: .token, gatewayHost: "gateway.example.org",
                            desktop: L("官方模式 · 登录状态请在桌面端确认", "Official mode · Check sign-in in Claude Desktop"))
        }
        owner.fetchedRoutes = true
        let number = window.windowNumber
        for page in WorkspacePage.allCases where page != .studio {
            studio.navigation.page = page
            try await Task.sleep(for: .milliseconds(450))
            #expect(window.windowNumber == number)
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l\(number)", dir + "/workspace-\(page).png"]
            try capture.run()
            capture.waitUntilExit()
            #expect(capture.terminationStatus == 0)
        }
        window.close()
        #expect(closed)
        #expect(owner.preferences.panelAppearance == .aqua)
        for scene in StudioScene.allCases where scene != .dashboard {
            let detail = StudioWindowController(owner: owner, rememberFrame: false, initialScene: scene)
            let window = detail.window
            window.ignoresMouseEvents = true
            window.setContentSize(NSSize(width: 830, height: 510))
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(520))
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/studio-\(scene).png"]
            try capture.run()
            capture.waitUntilExit()
            #expect(capture.terminationStatus == 0)
            window.close()
        }
    }
}
