import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct PanelVisualTests {
    @Test func presetIdentities() {
        #expect(PanelAppearance.allCases.map(\.rawValue) ==
                ["liquid", "classic", "aqua", "platinum", "paper", "graphite", "sequoia"])
        for scheme in [ColorScheme.light, .dark] {
            #expect(PanelAppearance.sequoia.scheme(system: scheme) == scheme)
            #expect(PanelAppearance.paper.scheme(system: scheme) == .light)
            #expect(PanelAppearance.graphite.scheme(system: scheme) == .dark)
        }
        for style in PanelAppearance.allCases where style.usesMacControls {
            #expect(style.materialOpacity == 0)
        }
    }

    @Test func builtinMetrics() {
        #expect(DashboardMetrics.width == 560)
        #expect([0, 300, 800].map { DashboardMetrics.height(for: CGFloat($0)) } == [320, 412, 672])
        let glass = PanelAppearance.liquid
        let dark = PanelAppearance.classic
        #expect(glass.materialOpacity == 0.30)
        #expect(dark.materialOpacity == 1)
        #expect([glass.routeHeight, glass.columnGap, glass.rowGap] == [45, 16, 12])
        #expect([dark.routeHeight, dark.columnGap, dark.rowGap] == [35, 8, 7])
        #expect(glass.routeInsets.leading == 20)
        #expect(dark.routeInsets.leading == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_VISUAL_OUTPUT"] != nil))
    func renderPanels() async throws {
        configureVisualLanguage()
        let output = try #require(ProcessInfo.processInfo.environment["BUTLER_VISUAL_OUTPUT"])
        let directory = URL(fileURLWithPath: output, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        _ = NSApplication.shared
        let vm = try StudioPreview.makeModel(home: home)
        #expect(vm.claudeUsage?.days.count == 30)
        let styles = Array(PanelAppearance.allCases)
        let calendarOnly = ProcessInfo.processInfo.environment["BUTLER_CALENDAR_ONLY"] == "1"
        for desktop in calendarOnly ? [false] : [false, true] {
            vm.preferences.useDesktop = desktop
            for style in styles {
                vm.preferences.panelAppearance = style
                let id = (desktop ? "desktop-" : "terminal-") + style.rawValue
                try await capture(vm, home: home, directory: directory, id: id)
            }
        }
        #expect(!vm.dashboardReady)
        #expect(!fm.fileExists(atPath: vm.storagePaths.routesFileURL.path))
    }

    private func capture(_ vm: ButlerViewModel, home: URL, directory: URL, id: String) async throws {
        let frame = NSRect(x: 0, y: 0, width: DashboardMetrics.width + 32, height: DashboardMetrics.maximumHeight + 32)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        defer { window.close() }
        let root = NSView(frame: frame)
        window.contentView = root
        root.wantsLayer = true
        let gradient = CAGradientLayer()
        gradient.frame = frame
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 0.7)
        root.layer?.addSublayer(gradient)
        let panel = NSView(frame: frame.insetBy(dx: 16, dy: 16))
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 30
        panel.layer?.masksToBounds = true
        panel.layer?.backgroundColor = CapsuleGlassSurface.backing
        root.addSubview(panel)
        let surface = CapsuleGlassSurface()
        surface.mount(in: panel, radius: 30, includesHeader: true)
        surface.highlight.isHidden = vm.preferences.panelAppearance.usesMacControls
        surface.material.alphaValue = vm.preferences.panelAppearance.materialOpacity
        var measured: CGFloat?
        let view = MainDashboardView(viewModel: vm, collapse: {}, onToggleWide: { _ in },
                                     onDashboardHeight: { measured = $0 })
            .environment(\.controlActiveState, .key)
            .environment(\.previewDesktopHome, home)
            .allowsHitTesting(false)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = panel.bounds
        panel.addSubview(host)
        host.autoresizingMask = [.width, .height]
        window.center()
        window.orderFrontRegardless()
        for _ in 0..<40 where measured == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let height = DashboardMetrics.height(for: try #require(measured))
        window.setContentSize(NSSize(width: frame.width, height: height + 32))
        panel.frame = root.bounds.insetBy(dx: 16, dy: 16)
        gradient.frame = root.bounds
        if ProcessInfo.processInfo.environment["BUTLER_CALENDAR_ONLY"] == "1" {
            window.setContentSize(frame.size)
            panel.frame = root.bounds.insetBy(dx: 16, dy: 16)
            gradient.frame = root.bounds
            gradient.colors = [NSColor.black, .white, .systemTeal, .darkGray, .white, .black].map { $0.cgColor }
            vm.showQuotaExample = true
            try await Task.sleep(for: .milliseconds(450))
            let trendHeight = try #require(measured)
            let trend = Process()
            trend.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            trend.arguments = ["-x", "-o", "-l\(window.windowNumber)", directory.appendingPathComponent("trend-\(id).png").path]
            try trend.run()
            trend.waitUntilExit()
            #expect(trend.terminationStatus == 0)
            vm.preferences.showActivity = true
            defer { vm.preferences.showActivity = false; vm.showQuotaExample = false }
            try await Task.sleep(for: .milliseconds(750))
            #expect(measured == trendHeight)
            let calendar = Process()
            calendar.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            calendar.arguments = ["-x", "-o", "-l\(window.windowNumber)", directory.appendingPathComponent("activity-\(id).png").path]
            try calendar.run()
            calendar.waitUntilExit()
            #expect(calendar.terminationStatus == 0)
            return
        }
        for (name, colors) in [("light", [NSColor.white, .lightGray]), ("dark", [.darkGray, .black]),
                               ("mixed", [.black, .white, .systemTeal, .darkGray, .white, .black])] {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if vm.preferences.panelAppearance == .sequoia {
                window.appearance = NSAppearance(named: name == "dark" ? .darkAqua : .aqua)
            }
            gradient.colors = colors.map(\.cgColor)
            CATransaction.commit()
            try await Task.sleep(for: .milliseconds(650))
            let file = directory.appendingPathComponent("\(id)-\(name).png")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
            let image = try #require(NSImage(contentsOf: file))
            #expect(image.size.width >= frame.width)
        }
        if let dir = ProcessInfo.processInfo.environment["BUTLER_DETAIL_OUTPUT"] {
            window.setContentSize(frame.size)
            panel.frame = root.bounds.insetBy(dx: 16, dy: 16)
            gradient.frame = root.bounds
            for mode in QuotaDisplay.allCases {
                vm.showQuotaExample = true
                vm.preferences.quotaDisplay = mode
                try await Task.sleep(for: .milliseconds(360))
                let shot = Process()
                shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/quota-\(id)-\(mode.rawValue).png"]
                try shot.run()
                shot.waitUntilExit()
                #expect(shot.terminationStatus == 0)
            }
            if !vm.desktopSelected {
                let original = vm.preferences.pricing
                var example = UsagePricing()
                for key in vm.claudeUsage?.models.keys.map({ $0 }) ?? [] {
                    example.models[key] = .init(input: "2", output: "10", read: "0.2", write: "2.5")
                }
                vm.preferences.quotaDisplay = .remaining
                vm.preferences.pricing = example
                try await Task.sleep(for: .milliseconds(650))
                let shot = Process()
                shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/cost-\(id)-example.png"]
                try shot.run()
                shot.waitUntilExit()
                #expect(shot.terminationStatus == 0)
                vm.preferences.showActivity = true
                try await Task.sleep(for: .milliseconds(500))
                let calendar = Process()
                calendar.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                calendar.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/activity-\(id).png"]
                try calendar.run()
                calendar.waitUntilExit()
                #expect(calendar.terminationStatus == 0)
                vm.preferences.showActivity = false
                vm.preferences.pricing = original
                try await Task.sleep(for: .milliseconds(650))
            }
            vm.showQuotaExample = false
            vm.preferences.quotaDisplay = .remaining
        }
    }
}
