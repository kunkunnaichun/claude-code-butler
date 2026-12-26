import AppKit
import SwiftUI
import Testing
import ButlerDesignSystem
@testable import ClaudeCodeButlerApp

@MainActor
struct SettingsResizeTests {
    // Opening preferences must leave the panel's layout and host intact,
    // including when the app window is closed again immediately.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_RESIZE"] != nil))
    func toggleDuringResize() async throws {
        _ = NSApplication.shared
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try StudioPreview.makeModel(home: home)
        model.preferences.panelAppearance = .classic
        model.preferences.showQuota = false
        let panel = NSPanel(contentRect: NSRect(x: 32, y: 40, width: 560, height: 672),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0.02
        panel.hidesOnDeactivate = false
        let stage = NSView(frame: panel.contentView!.bounds)
        stage.autoresizingMask = [.width, .height]
        stage.wantsLayer = true
        panel.contentView!.addSubview(stage)
        var initialTarget: NSRect?
        let host = NSHostingView(rootView: MainDashboardView(viewModel: model, collapse: {}, onToggleWide: { _ in },
            onDashboardHeight: { [weak panel, weak stage] height in
                guard let panel, let stage else { return }
                let target = height.map { DashboardMetrics.height(for: $0) } ?? 672
                guard target != panel.frame.height else { return }
                var frame = panel.frame
                frame.origin.y += frame.height - target
                frame.size.height = target
                initialTarget = frame
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.28
                    context.allowsImplicitAnimation = true
                    panel.animator().setFrame(frame, display: true)
                    stage.layoutSubtreeIfNeeded()
                }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.previewDesktopHome, home))
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(host)
        NSLayoutConstraint.activate([host.topAnchor.constraint(equalTo: stage.topAnchor),
            host.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            host.widthAnchor.constraint(equalToConstant: 560),
            host.heightAnchor.constraint(equalTo: stage.heightAnchor)])
        panel.orderBack(nil)
        defer { panel.close() }
        // Other window tests also run on the main actor. Capture the baseline
        // after the fixture's first resize, never an intermediate animation frame.
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while initialTarget != panel.frame && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        try #require(initialTarget == panel.frame)
        var workspace: StudioWindowController?
        model.openSettings = { [weak model, weak panel] in
            guard let model else { return }
            panel?.orderOut(nil)
            let controller = StudioWindowController(owner: model, initialPage: .general, rememberFrame: false)
            controller.window.ignoresMouseEvents = true
            controller.window.alphaValue = 0.02
            controller.window.orderBack(nil)
            workspace = controller
        }
        defer { model.openSettings = nil }
        for pass in 0..<12 {
            if pass == 6 {
                model.preferences.panelAppearance = .liquid
                try await Task.sleep(for: .milliseconds(500))
            }
            let start = ContinuousClock.now
            let before = panel.frame
            model.openSettings?()
            let settings = try #require(workspace)
            #expect(settings.navigation.page == .general)
            #expect(!panel.isVisible)
            #expect(settings.window.isVisible)
            try await Task.sleep(for: .milliseconds(pass % 2 == 0 ? 890 : 235))
            #expect(panel.frame == before)
            settings.window.close()
            workspace = nil
            panel.orderBack(nil)
            try await Task.sleep(for: .milliseconds(850))
            #expect(start.duration(to: .now) < .seconds(4), "Panel freeze on pass \(pass)")
            #expect(panel.frame == before)
            #expect(host.window === panel)
            #expect(!model.dashboardReady)
        }
    }
}
