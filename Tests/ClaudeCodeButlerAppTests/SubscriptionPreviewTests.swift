import ButlerCore
import ButlerDesignSystem
import AppKit
import SwiftUI
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct SubscriptionPreviewTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_STUDIO_CAPTURE"] != nil))
    func previewPlans() async throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_STUDIO_CAPTURE"])
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        defer { window.close() }
        for plan in SubscriptionPreview.Plan.allCases {
            let scenario: SubscriptionPreview.Scenario = plan == .team ? .full : plan == .max ? .near : .normal
            let host = NSHostingView(rootView: SubscriptionPreview(scenario: scenario, plan: plan).fixedSize())
            window.appearance = NSAppearance(named: plan == .team ? .darkAqua : .aqua)
            window.contentView = host
            window.setContentSize(host.fittingSize)
            window.center()
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(350))
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/preview-\(plan).png"]
            try capture.run()
            capture.waitUntilExit()
            #expect(capture.terminationStatus == 0)
            #expect(window.frame.width >= 490)
        }
    }
}

extension SubscriptionPreviewTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_SECONDARY_CAPTURE"] != nil))
    func secondaryWindows() throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_SECONDARY_CAPTURE"])
        _ = NSApplication.shared
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        func capture<V: View>(_ view: V, _ name: String) throws -> CGSize {
            let host = NSHostingView(rootView: view)
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
            return host.bounds.size
        }
        for style in PanelAppearance.allCases {
            model.preferences.panelAppearance = style
            let size = try capture(EntrySettings(model: model).panelTheme(style, system: .light), "icons-" + style.rawValue)
            #expect(size.width == 528 && size.height < 610)
            var heights = Set<CGFloat>()
            for plan in SubscriptionPreview.Plan.allCases {
                let scenario: SubscriptionPreview.Scenario = plan == .team ? .full : plan == .max ? .near : .normal
                let sheet = SubscriptionPreview(scenario: scenario, plan: plan).panelTheme(style, system: .light)
                let frame = try capture(sheet, "\(style.rawValue)-preview-\(plan)")
                #expect(frame.width == 490)
                heights.insert(frame.height)
            }
            #expect(heights.count == 1)
        }
    }
}
