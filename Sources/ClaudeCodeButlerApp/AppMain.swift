import AppKit
import UserNotifications
import ButlerCore

@main
enum ClaudeCodeButlerMain {
    @MainActor static func main() throws {
        if CommandLine.arguments.dropFirst().first == "--desktop-credential" { DesktopHelper.serve() }
        if try ReleaseChecks.run(CommandLine.arguments) { return }
        AppLanguage.shared.load()
        let app = NSApplication.shared
        let bundle = Bundle.main.bundleURL
        if bundle.path.hasPrefix("/Volumes/"),
           (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            app.setActivationPolicy(.accessory)
            app.activate()
            let alert = NSAlert()
            alert.messageText = L("请先把管家拖入「应用程序」", "Drag Butler to Applications first")
            alert.informativeText = L("当前安装盘是只读的。请将左侧的管家拖到右侧文件夹，再从「应用程序」中打开。", "The disk image is read-only. Drag Butler into the folder on the right, then open it from Applications.")
            alert.addButton(withTitle: L("返回安装盘", "Back to disk image"))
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
    private var studio: StudioWindowController?
    private let balanceNotifications = BalanceNotifications()
    private var pendingThemeURL: URL?
    private var updateTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()

        let vm = ButlerViewModel()
        viewModel = vm
        if Bundle.main.bundleURL.pathExtension == "app" { UNUserNotificationCenter.current().delegate = balanceNotifications }
        vm.enableBalanceScheduling()
        vm.openAccount = { [weak self] in self?.showAccount() }
        vm.openSettings = { [weak self] in self?.showSettings() }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "ClaudeCodeButlerStatusItem"
        item.isVisible = true
        if let button = item.button {
            // AppKit sizes its hit area from the image even when SwiftUI draws the glyph.
            let side = NSStatusBar.system.thickness
            button.image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in true }
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(L(vm.config.displayName, "Claude Code Butler"))
            button.addSubview(MenuGlass(frame: button.bounds))
            button.toolTip = L(vm.config.displayName, "Claude Code Butler")
            button.target = self
            button.action = #selector(togglePanel)
        }
        statusItem = item

        let controller = CapsuleWindowController(viewModel: vm, statusItem: item)
        capsuleController = controller
        vm.entryChanged = { [weak self] in self?.syncEntry() }
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshIcon), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshIcon),
            name: NSWorkspace.didWakeNotification, object: nil)
        syncEntry()
        controller.showInitialCapsule()
        if let pendingThemeURL {
            self.pendingThemeURL = nil
            openTheme(pendingThemeURL)
        }
        if CommandLine.arguments.dropFirst().first == "--updated-launch" {
            let legacy = UpdateHandoff.legacyParent()
            FileHandle.standardOutput.write(Data(("ready:" + vm.config.shortVersion).utf8))
            dup2(STDERR_FILENO, STDOUT_FILENO)
            legacy?.retireAfterCommit()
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

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.pathExtension.lowercased() == "butlertheme" }) else { return }
        if viewModel == nil { pendingThemeURL = url } else { openTheme(url) }
    }

    private func openTheme(_ url: URL) {
        do {
            let package = try ThemePackage.read(url)
            viewModel?.incomingTheme = package
            showWorkspace(.studio)
        } catch { NSAlert(error: error).runModal() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let studio {
            studio.present()
            return true
        }
        capsuleController?.toggle(fromDock: viewModel?.preferences.entryLocation.dockVisible == true)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        viewModel?.stopBalanceScheduling()
        updateTask?.cancel()
        capsuleController?.tearDown()
    }

    @objc private func refreshIcon() {
        guard let vm = viewModel else { return }
        vm.refreshSeasonalIcon()
        NSApp.applicationIconImage = SeasonalIcon.image(vm.activeIcon)
    }

    private func syncEntry() {
        guard let mode = viewModel?.preferences.entryLocation else { return }
        if mode.menuVisible { statusItem?.isVisible = true }
        let policy: NSApplication.ActivationPolicy = mode.dockVisible || studio != nil ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
            // AppKit can rebuild the Dock tile after switching activation policy.
            DispatchQueue.main.async { [weak self] in self?.refreshIcon() }
        }
        if !mode.menuVisible && NSApp.activationPolicy() == .regular { statusItem?.isVisible = false }
        refreshIcon()
        capsuleController?.reconcileEntry()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        dockMenu(preferences: viewModel?.preferences)
    }

    func dockMenu(preferences: AppPreferences?) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: L("打开快捷面板", "Open Quick Panel"), action: #selector(openFromDock), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("新建 Claude Code 会话…", "New Claude Code Session…"), action: #selector(newSession), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("账户与订阅…", "Account & Plan…"), action: #selector(showAccount), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("材质工坊…", "Theme Studio…"), action: #selector(showStudio), keyEquivalent: "").target = self
        if let preferences {
            let icons = NSMenu(title: L("应用图标", "App Icon"))
            icons.autoenablesItems = false
            for (id, name) in SeasonalIcon.choices {
                let item = icons.addItem(withTitle: name, action: #selector(selectIcon(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = id
                item.state = preferences.iconChoice == id ? .on : .off
                let image = SeasonalIcon.image(id)
                image?.size = NSSize(width: 22, height: 22)
                item.image = image
            }
            icons.addItem(.separator())
            icons.addItem(withTitle: L("打开图标画廊…", "Open Icon Gallery…"), action: #selector(showIcons), keyEquivalent: "").target = self
            menu.addItem(withTitle: icons.title, action: nil, keyEquivalent: "").submenu = icons
            let locations = NSMenu(title: L("显示位置", "App Location"))
            for mode in EntryLocation.allCases {
                let item = locations.addItem(withTitle: mode.title, action: #selector(selectLocation(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = mode.rawValue
                item.state = preferences.entryLocation == mode ? .on : .off
            }
            menu.addItem(withTitle: locations.title, action: nil, keyEquivalent: "").submenu = locations
        }
        menu.addItem(withTitle: L("设置…", "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("检查更新", "Check for Updates"), action: #selector(checkUpdate), keyEquivalent: "").target = self
        return menu
    }

    @objc private func openFromDock() {
        if let studio { studio.window.close() }
        capsuleController?.toggle(fromDock: true, forceShow: true)
    }

    @objc private func checkUpdate() {
        guard let vm = viewModel else { return }
        openFromDock()
        capsuleController?.expandForUpdate()
        Task {
            await vm.checkForUpdates(manual: true)
            if !vm.showUpdateSheet {
                let alert = NSAlert()
                alert.messageText = vm.updateStatusMessage ?? L("请稍后重试", "Try again later")
                alert.runModal()
            }
        }
    }

    @objc private func selectIcon(_ sender: NSMenuItem) {
        guard let vm = viewModel, let icon = sender.representedObject as? String else { return }
        do { try vm.applyEntry(location: vm.preferences.entryLocation, icon: icon) }
        catch { NSAlert(error: error).runModal() }
    }

    @objc private func selectLocation(_ sender: NSMenuItem) {
        guard let vm = viewModel, let id = sender.representedObject as? String,
              let mode = EntryLocation(rawValue: id) else { return }
        do { try vm.applyEntry(location: mode, icon: vm.preferences.iconChoice) }
        catch { NSAlert(error: error).runModal() }
    }

    @objc private func showAccount() { showWorkspace(.account) }
    @objc private func showStudio() { showWorkspace(.studio) }
    @objc private func newSession() { showWorkspace(.session) }
    @objc private func showSettings() { showWorkspace(.general) }
    @objc private func showIcons() { showWorkspace(.icons) }

    private func showWorkspace(_ page: WorkspacePage) {
        guard let viewModel else { return }
        if let studio { studio.present(page); return }
        let controller = StudioWindowController(owner: viewModel, initialPage: page)
        controller.onClose = { [weak self] in
            self?.studio = nil
            self?.syncEntry()
            self?.capsuleController?.restoreAfterStudio()
        }
        studio = controller
        capsuleController?.suspendForStudio()
        syncEntry()
        controller.present()
    }

    @objc private func togglePanel() {
        if let studio { studio.present(); return }
        capsuleController?.toggle()
    }

    func languageChanged() {
        installEditMenu(refresh: true)
        let name = L("Claude Code 管家", "Claude Code Butler")
        statusItem?.button?.toolTip = name
        statusItem?.button?.setAccessibilityLabel(name)
        studio?.window.title = name
        capsuleController?.updateLanguage()
        if let account = viewModel?.account, account.snapshot != nil {
            Task { await account.refresh() }
        }
    }

    private func installEditMenu(refresh: Bool = false) {
        let mainMenu = NSMenu()
        let appContainer = NSMenuItem()
        mainMenu.addItem(appContainer)
        let appMenu = NSMenu(title: L("Claude Code 管家", "Claude Code Butler"))
        appMenu.addItem(withTitle: L("设置…", "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: L("材质工坊…", "Theme Studio…"), action: #selector(showStudio), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: L("新建 Claude Code 会话…", "New Claude Code Session…"), action: #selector(newSession), keyEquivalent: "n").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("退出 Claude Code 管家", "Quit Claude Code Butler"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appContainer.submenu = appMenu
        let windowContainer = NSMenuItem()
        mainMenu.addItem(windowContainer)
        let windowMenu = NSMenu(title: L("窗口", "Window"))
        windowMenu.addItem(withTitle: L("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowContainer.submenu = windowMenu
        let editContainer = NSMenuItem()
        mainMenu.addItem(editContainer)
        let editMenu = NSMenu(title: L("编辑", "Edit"))
        editMenu.addItem(withTitle: L("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editContainer.submenu = editMenu
        NSApplication.shared.mainMenu = mainMenu
        guard !refresh else { return }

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
