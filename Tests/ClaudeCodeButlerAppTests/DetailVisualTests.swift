import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI
import Testing
@testable import ClaudeCodeButlerApp

@MainActor
struct DetailVisualTests {
    @Test func detailSchemes() {
        for style in PanelAppearance.allCases {
            for system in [ColorScheme.light, .dark] {
                let detail = DetailPalette(style, system)
                #expect(detail.scheme == (!style.usesMacControls ? .light : style.scheme(system: system)))
                #expect(detail.canvas != detail.card)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_DETAIL_OUTPUT"] != nil))
    func detailScreens() async throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_DETAIL_OUTPUT"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        _ = NSApplication.shared
        let vm = try StudioPreview.makeModel(home: home)
        let original = vm.preferences
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1140, height: 814),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.center()
        defer { window.close() }
        for style in PanelAppearance.allCases {
            for system in style == .sequoia ? [ColorScheme.light, .dark] : [.light] {
                vm.preferences.panelAppearance = style
                let view = DetailBoard(vm: vm)
                    .environment(\.previewDesktopHome, home)
                    .environment(\.controlActiveState, .key)
                    .panelTheme(style, system: system)
                    .allowsHitTesting(false)
                let host = NSHostingView(rootView: view)
                host.sizingOptions = []
                window.contentView = host
                window.orderFrontRegardless()
                try await Task.sleep(for: .milliseconds(420))
                let name = style.rawValue + (system == .dark ? "-dark" : "")
                let capture = Process()
                capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/" + name + ".png"]
                try capture.run()
                capture.waitUntilExit()
                #expect(capture.terminationStatus == 0)
            }
        }
        vm.preferences.panelAppearance = original.panelAppearance
        #expect(vm.preferences == original)
        #expect(!vm.dashboardReady)
    }
}

private struct DetailBoard: View {
    let vm: ButlerViewModel
    @Namespace private var namespace
    @Environment(\.panelAppearance) private var style
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 16) {
                RouteImportGlassBar(viewModel: vm, glassNS: namespace, separated: true, dismiss: {})
                DesktopConfirmation(choice: DesktopChoice(icon: "person", title: "官方登录",
                    detail: "退出并重启 Claude", host: nil, routeID: nil, isDestructive: false,
                    action: .official), morphBridged: false, confirm: {}, dismissChoice: {})
            }.frame(width: 500)
            ModelPickerPopover(catalog: vm.modelCatalog, discoveredModels: [],
                selectedFamily: .constant("sonnet"), selectedModel: .constant("claude-sonnet-4-6"),
                enable1M: .constant(false), onChanged: {})
            VStack(spacing: 12) {
                RouteContextPopover(onBalance: {}, route: vm.routes[0], ban: nil, recentDirectories: ["~/Demo"],
                    onLaunch: {}, onContinue: {}, onChooseFolder: {}, onLaunchDirectory: { _ in },
                    onToggleBan: {}, onDeleteManaged: {}, dismiss: {})
                RouteSuspensionPopover(route: vm.routes[0],
                    ban: RouteBanBadge(badge: "已暂停", detail: "示例线路暂停中", isManual: true), dismiss: {})
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            if style.usesMacControls { MacPanelBackdrop() } else { Color(white: 0.14) }
        }
    }
}

extension DetailVisualTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_ROUTE_OUTPUT"] != nil))
    func routeScreens() throws {
        configureVisualLanguage()
        _ = NSApplication.shared
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_ROUTE_OUTPUT"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        var route = vm.routes[0]
        route.check = try JSONDecoder().decode(RouteCheck.self, from: Data(#"{"reason":"可用","date":0,"milliseconds":186}"#.utf8))
        for style in PanelAppearance.allCases {
            let popover = RouteContextPopover(onBalance: {}, route: route, ban: nil, recentDirectories: ["~/Demo"],
                onLaunch: {}, onContinue: {}, onChooseFolder: {}, onLaunchDirectory: { _ in },
                onToggleBan: {}, onDeleteManaged: {}, dismiss: {})
            let host = NSHostingView(rootView: popover.panelTheme(style, system: .light))
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/route-" + style.rawValue + ".png"))
        }
    }
}
