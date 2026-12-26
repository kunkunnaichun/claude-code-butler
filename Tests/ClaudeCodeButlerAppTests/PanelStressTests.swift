import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct PanelStressTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_STRESS"] != nil))
    func repeatedTransitions() async throws {
        _ = NSApplication.shared
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try StudioPreview.makeModel(home: home)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 672),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        let host = NSHostingView(rootView: MainDashboardView(viewModel: model, collapse: {}, onToggleWide: { _ in })
            .environment(\.previewDesktopHome, home))
        host.sizingOptions = []
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        var priced = UsagePricing()
        for key in model.claudeUsage?.models.keys.map({ $0 }) ?? [] {
            priced.models[key] = .init(input: "2", output: "10")
        }
        let repeats = Int(ProcessInfo.processInfo.environment["BUTLER_STRESS"] ?? "") ?? 1
        for style in Array(repeating: PanelAppearance.allCases, count: max(1, min(5, repeats))).flatMap({ $0 }) {
            model.preferences.panelAppearance = style
            model.showQuotaExample = true
            for pass in 0..<3 {
                let start = ContinuousClock.now
                window.setContentSize(.init(width: 560, height: pass == 1 ? 490 : 672))
                model.preferences.pricing = priced
                try await Task.sleep(for: .milliseconds(155))
                try model.setActivity(true)
                try await Task.sleep(for: .milliseconds(130))
                try model.setActivity(false)
                model.preferences.pricing = .init()
                let workspace = StudioWindowController(owner: model, initialPage: .general, rememberFrame: false)
                workspace.window.ignoresMouseEvents = true
                workspace.window.alphaValue = 0.01
                window.orderOut(nil)
                workspace.window.orderBack(nil)
                #expect(workspace.navigation.page == .general)
                try await Task.sleep(for: .milliseconds(pass == 1 ? 160 : 810))
                workspace.window.close()
                window.orderBack(nil)
                try await Task.sleep(for: .milliseconds(420))
                let elapsed = start.duration(to: .now)
                #expect(elapsed < .seconds(5), "Slow transition: \(style.rawValue), pass \(pass)")
            }
        }
    }
}
