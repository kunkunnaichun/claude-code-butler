import AppKit
import ButlerCore

@main
enum ClaudeCodeButlerMain {
    @MainActor static func main() throws {
        if CommandLine.arguments.dropFirst().first == "--desktop-credential" { DesktopHelper.serve() }
        if try ReleaseChecks.run(CommandLine.arguments) { return }
        let app = NSApplication.shared
        let bundle = Bundle.main.bundleURL
        if bundle.path.hasPrefix("/Volumes/"),
           (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            app.setActivationPolicy(.accessory)
            app.activate()
            let alert = NSAlert()
            alert.messageText = "请先把管家拖入「应用程序」"
            alert.informativeText = "当前安装盘是只读的。请将左侧的管家拖到右侧文件夹，再从「应用程序」中打开。"
            alert.addButton(withTitle: "返回安装盘")
            alert.runModal()
            NSWorkspace.shared.activateFileViewerSelecting([bundle])
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: ButlerViewModel?
    private var capsuleController: CapsuleWindowController?
    private var statusItem: NSStatusItem?
    private var updateTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()

        let vm = ButlerViewModel()
        viewModel = vm

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "ClaudeCodeButlerStatusItem"
        item.isVisible = true
        if let button = item.button {
            // AppKit sizes its hit area from the image even when SwiftUI draws the glyph.
            let side = NSStatusBar.system.thickness
            button.image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in true }
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(vm.config.displayName)
            button.addSubview(MenuGlass(frame: button.bounds))
            button.toolTip = vm.config.displayName
            button.target = self
            button.action = #selector(togglePanel)
        }
        statusItem = item

        let controller = CapsuleWindowController(viewModel: vm, statusItem: item)
        capsuleController = controller
        controller.showInitialCapsule()
        if CommandLine.arguments.dropFirst().first == "--updated-launch" {
            FileHandle.standardOutput.write(Data(("ready:" + vm.config.shortVersion).utf8))
            dup2(STDERR_FILENO, STDOUT_FILENO)
        }

        // Background GitHub Releases update loop (delayed startup check + configured interval).
        updateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            while !Task.isCancelled {
                await vm.checkForUpdates(manual: false)
                self?.capsuleController?.refreshCapsuleLabelIfCollapsed()
                try? await Task.sleep(for: .seconds(max(3600, vm.config.update.checkIntervalSeconds)))
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        capsuleController?.toggle()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateTask?.cancel()
        capsuleController?.tearDown()
    }

    @objc private func togglePanel() {
        capsuleController?.toggle()
    }

    private func installEditMenu() {
        let mainMenu = NSMenu()
        let editContainer = NSMenuItem()
        mainMenu.addItem(editContainer)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editContainer.submenu = editMenu
        NSApplication.shared.mainMenu = mainMenu

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags == .command,
                  let responder = NSApp.keyWindow?.firstResponder,
                  responder is NSTextView || responder is NSText else {
                return event
            }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": if NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) { return nil }
            case "c": if NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) { return nil }
            case "x": if NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) { return nil }
            case "a": if NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) { return nil }
            default: break
            }
            return event
        }
    }
}
