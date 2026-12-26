import AppKit
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct MenuOrbTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_ORB_CAPTURE"] != nil))
    func menuBackgrounds() async throws {
        _ = NSApplication.shared
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_ORB_CAPTURE"])
        let frame = NSRect(x: 0, y: 0, width: 240, height: 48)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let root = NSView(frame: frame)
        window.contentView = root
        for i in 0..<6 {
            let bg = NSView(frame: NSRect(x: i * 40, y: 0, width: 40, height: 48))
            bg.appearance = NSAppearance(named: i < 3 ? .aqua : .darkAqua)
            bg.wantsLayer = true
            bg.layer?.backgroundColor = NSColor(white: i < 3 ? 0.81 : 0.19, alpha: 1).cgColor
            root.addSubview(bg)
            let orb = MenuGlass(frame: NSRect(x: 8, y: 12, width: 24, height: 24))
            orb.state.visible = i % 3 == 1
            orb.state.hovering = i % 3 == 2
            bg.addSubview(orb)
            #expect(orb.hitTest(NSPoint(x: 12, y: 12)) == nil)
        }
        window.center()
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(600))
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/orb.png"]
        try shot.run()
        shot.waitUntilExit()
        #expect(shot.terminationStatus == 0)
    }
}
