import AppKit
import SwiftUI
import ButlerCore
import ButlerDesignSystem

/// Shared by the workshop and snapshot tests. Never set dashboardReady on a fixture.
@MainActor
enum StudioPreview {
    static func makeModel(home: URL) throws -> ButlerViewModel {
        let fm = FileManager.default
        let vm = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        vm.claudeExecutablePath = "/example/claude"
        vm.sessionsLoading = false
        vm.fetchedRoutes = true
        vm.usageReadFinished = true
        let project = vm.storagePaths.claudeProjectsDirectory.appendingPathComponent("demo")
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        let formatter = ISO8601DateFormatter()
        let now = Date(timeIntervalSince1970: 1798020000)
        let calls = [13, 8, 3, 5, 17, 12, 9, 14, 6, 2, 4, 11, 15, 8, 7,
                     12, 1, 3, 9, 18, 14, 10, 6, 3, 2, 8, 5, 12, 7, 4]
        var lines: [String] = []
        let earlier = (30..<56).map { $0 % 6 == 0 ? 0 : ($0 * 7) % 19 }
        for (i, count) in (calls + earlier).enumerated() {
            let time = formatter.string(from: now.addingTimeInterval(-86400 * Double(i)))
            for j in 0..<count {
                let tokens = 200 + (i * 3571 + j * 173) % 2400
                let model = j % 4 == 0 ? "claude-opus-4-6" : "claude-sonnet-4-6"
                lines.append(#"{"type":"assistant","timestamp":"\#(time)","message":{"id":"demo-\#(i)-\#(j)","model":"\#(model)","usage":{"input_tokens":\#(tokens),"output_tokens":380}}}"#)
            }
        }
        let file = project.appendingPathComponent("usage.jsonl")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        vm.claudeUsage = ClaudeUsageReader().read(now: now, folder: vm.storagePaths.claudeProjectsDirectory)
        for i in 1...4 {
            let host = "route-\(i).example.org"
            let model = "claude-sonnet-4-6"
            let entry = RouteEntry(id: "demo-\(i)", name: L("示例线路 \(i)", "Sample route \(i)"), host: host,
                baseURL: "https://" + host, topUpURL: "", model: model, source: .managed,
                supportedModels: [model])
            vm.routes.append(entry)
            vm.resolvedRoutesByID[entry.id] = ResolvedRoute(entry: entry,
                credentials: RouteCredentials(baseURL: entry.baseURL, apiKey: "preview", model: model))
        }

        return vm
    }
}

struct StudioDraft {
    let package: ThemePackage
    let original: ThemePackage
    let id: UUID?
    let desktop: Bool
}

@MainActor
@Observable final class StudioSession {
    enum Collection: CaseIterable {
        case builtIn, featured, saved
        var title: String {
            switch self {
            case .builtIn: L("内置", "Built-in")
            case .featured: L("精选", "Featured")
            case .saved: L("我的", "Mine")
            }
        }
    }
    enum Inspector: CaseIterable {
        case layout, material, info
        var title: String {
            switch self {
            case .layout: L("布局", "Layout")
            case .material: L("材质", "Style")
            case .info: L("信息", "Info")
            }
        }
    }

    var collection: Collection = .builtIn
    var inspector: Inspector = .layout
    var style: PanelAppearance { model.preferences.panelAppearance }
    var package: ThemePackage? { model.previewTheme }
    var title: String { package?.name ?? style.title }
    var dirty: Bool { editing && package != original }
    var isNew: Bool { package != nil && selectedID == nil }

    func isApplied(_ owner: ButlerViewModel) -> Bool {
        style == owner.preferences.panelAppearance && selectedID == owner.preferences.activeThemeID &&
            package == owner.preferences.activeTheme?.package
    }

    // Keep the exact selection to return to when an edit or import is cancelled.
    private struct Previous {
        let style: PanelAppearance
        let package: ThemePackage?
        let id: UUID?
        let collection: Collection
    }
    private var previous: Previous?

    private func availableName(_ name: String, owner: ButlerViewModel) -> String {
        var result = name
        var number = 1
        while owner.preferences.themes.contains(where: { $0.package.name.localizedCaseInsensitiveCompare(result) == .orderedSame }) {
            number += 1
            result = String(name.prefix(40)) + " " + String(number)
        }
        return result
    }

    // A template may share a name with a user's own work. Resolve a distinct
    // display name before selection and reuse an already saved, identical copy.
    func featured(_ theme: ThemePackage, owner: ButlerViewModel) -> (package: ThemePackage, id: UUID?) {
        var item = theme
        var number = 1
        while let match = owner.preferences.themes.first(where: {
            $0.package.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame
        }) {
            if match.package == item { return (item, match.id) }
            number += 1
            item.name = theme.name + " " + String(number)
        }
        return (item, nil)
    }

    func previewFeatured(_ theme: ThemePackage, owner: ButlerViewModel) {
        let item = featured(theme, owner: owner)
        select(item.package.base, package: item.package, id: item.id)
        collection = .featured
    }

    func browse(_ group: Collection, owner: ButlerViewModel) {
        guard !editing, group != collection else { return }
        switch group {
        case .builtIn:
            select(owner.preferences.panelAppearance)
        case .featured:
            let examples = ThemePackage.examples
            if let example = examples.first(where: { featured($0, owner: owner).id == owner.preferences.activeTheme?.id && owner.preferences.activeTheme != nil }) ?? examples.first {
                previewFeatured(example, owner: owner)
            }
        case .saved:
            if let item = owner.preferences.activeTheme ?? owner.preferences.themes.first {
                select(item.package.base, package: item.package, id: item.id)
            } else { restore(owner) }
        }
        collection = group
    }

    func beginEditing(_ owner: ButlerViewModel, importing: ThemePackage? = nil) {
        if !editing {
            previous = Previous(style: style, package: package, id: selectedID, collection: collection)
        }
        var copy: ThemePackage
        if let importing {
            copy = importing
        } else if let package {
            copy = package
        } else {
            copy = ThemePackage(name: style.title + L(" 副本", " Copy"), base: style)
            copy.arrangement = DashboardLayout(native: true)
        }
        let id = importing == nil ? selectedID : nil
        if id == nil { copy.name = availableName(copy.name, owner: owner) }
        select(copy.base, package: copy, id: id, edit: true)
        inspector = importing == nil ? .layout : .info
    }

    func cancelEditing(_ owner: ButlerViewModel) {
        if let previous {
            select(previous.style, package: previous.package, id: previous.id)
            collection = previous.collection
        } else if let id = selectedID, let original {
            select(original.base, package: original, id: id)
        } else { restore(owner) }
    }

    func commit(to owner: ButlerViewModel, apply: Bool) throws {
        if let package {
            let id = try owner.saveTheme(package, replacing: selectedID, apply: apply)
            select(package.base, package: package, id: id)
        } else if apply {
            try owner.applyAppearance(style)
        }
    }

    var editing = false
    var original: ThemePackage?
    var selectedID: UUID?
    private(set) var undoStack: [ThemePackage] = []
    private(set) var redoStack: [ThemePackage] = []
    private var lastEdit = Date.distantPast

    private func display(_ value: ThemePackage) {
        model.previewTheme = value
        if model.preferences.panelAppearance != value.base { model.preferences.panelAppearance = value.base }
    }

    func edit(_ value: ThemePackage) {
        guard let old = model.previewTheme, old != value else { return }
        // Coalesce typing and slider updates without merging card operations.
        var prior = old
        prior.strength = value.strength
        prior.radius = value.radius
        prior.border = value.border
        prior.tint = value.tint
        prior.accent = value.accent
        prior.name = value.name
        prior.author = value.author
        if let gap = value.layout?.gap { prior.layout?.gap = gap }
        let continuous = prior == value
        if !continuous || Date.now.timeIntervalSince(lastEdit) > 0.45 || undoStack.isEmpty {
            undoStack.append(old)
            if undoStack.count > 60 { undoStack.removeFirst() }
        }
        lastEdit = continuous ? .now : .distantPast
        redoStack.removeAll()
        display(value)
    }

    func undo() {
        guard let current = model.previewTheme, let prior = undoStack.popLast() else { return }
        redoStack.append(current)
        lastEdit = .distantPast
        display(prior)
    }

    func redo() {
        guard let current = model.previewTheme, let next = redoStack.popLast() else { return }
        undoStack.append(current)
        lastEdit = .distantPast
        display(next)
    }

    func select(_ style: PanelAppearance, package: ThemePackage? = nil, id: UUID? = nil, edit: Bool = false) {
        undoStack.removeAll()
        redoStack.removeAll()
        selectedID = id
        model.preferences.panelAppearance = package?.base ?? style
        model.previewTheme = package
        original = package
        editing = edit
        if !edit {
            previous = nil
            collection = id != nil ? .saved : package == nil ? .builtIn : .featured
        }
    }
    func restore(_ owner: ButlerViewModel) {
        let applied = owner.preferences.activeTheme
        select(owner.preferences.panelAppearance, package: applied?.package, id: applied?.id)
    }

    func remember(in owner: ButlerViewModel) {
        guard editing, let value = model.previewTheme, let original, value != original else {
            owner.studioDraft = nil
            return
        }
        owner.studioDraft = StudioDraft(package: value, original: original, id: selectedID, desktop: model.desktopSelected)
    }

    let home: URL
    let model: ButlerViewModel

    init(owner: ButlerViewModel) throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("ButlerStudio-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        home = folder
        do {
            model = try StudioPreview.makeModel(home: folder)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
        model.preferences.showActivity = owner.preferences.showActivity
        model.preferences.showQuota = owner.preferences.showQuota
        model.preferences.quotaDisplay = owner.preferences.quotaDisplay
        model.preferences.modelPickerStyle = owner.preferences.modelPickerStyle
        model.preferences.useDesktop = owner.desktopSelected
        if let draft = owner.studioDraft {
            let id = owner.preferences.themes.first { $0.id == draft.id && $0.package == draft.original }?.id
            select(draft.original.base, package: draft.original, id: id, edit: true)
            model.preferences.useDesktop = draft.desktop
            edit(draft.package)
            owner.studioDraft = nil
        } else { restore(owner) }
    }

    deinit { try? FileManager.default.removeItem(at: home) }
}

/// Host the same AppKit glass and SwiftUI dashboard as the floating panel.
struct StudioPanel: NSViewRepresentable {
    let session: StudioSession
    let style: PanelAppearance
    let scheme: ColorScheme
    @Binding var height: CGFloat

    func makeNSView(context: Context) -> NSView {
        let panel = NSView(frame: NSRect(x: 0, y: 0, width: DashboardMetrics.width, height: height))
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 30
        panel.layer?.masksToBounds = true
        panel.layer?.backgroundColor = CapsuleGlassSurface.backing
        let surface = CapsuleGlassSurface()
        surface.mount(in: panel, radius: 30, includesHeader: true)
        surface.highlight.isHidden = style.usesMacControls
        surface.material.alphaValue = style.materialOpacity
        let preview = MainDashboardView(viewModel: session.model, collapse: {}, onToggleWide: { _ in },
            onDashboardHeight: { measured in
                if let measured {
                    let next = max(DashboardMetrics.height(for: measured), measured + 112)
                    if abs(next - height) > 0.5 { height = next }
                }
            })
            .environment(\.controlActiveState, .key)
            .environment(\.previewDesktopHome, session.home)
            .environment(\.colorScheme, scheme)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        let host = NSHostingView(rootView: preview)
        host.sizingOptions = []
        host.frame = panel.bounds
        host.autoresizingMask = [.width, .height]
        panel.addSubview(host)
        return panel
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    }
}

enum StudioScene: String, CaseIterable {
    case dashboard = "主面板"
    case models = "模型选择"
    case routes = "线路右键菜单"
    case desktop = "桌面操作确认"
}

/// Use the production views with isolated data and inert callbacks.
struct StudioDetail: View {
    let session: StudioSession
    let scene: StudioScene
    @Environment(\.panelAppearance) private var style

    @ViewBuilder var body: some View {
        let vm = session.model
        switch scene {
        case .dashboard:
            EmptyView()
        case .models:
            ModelPickerPopover(catalog: vm.modelCatalog, discoveredModels: [],
                useModernStyle: vm.preferences.modelPickerStyle == "modern",
                selectedFamily: .constant("sonnet"), selectedModel: .constant("claude-sonnet-4-6"),
                enable1M: .constant(false), onChanged: {})
                .clipShape(RoundedRectangle(cornerRadius: 15))
        case .routes:
            if let route = vm.routes.first {
                RouteContextPopover(onBalance: {}, route: route, ban: nil, recentDirectories: ["~/Demo"],
                    onLaunch: {}, onContinue: {}, onChooseFolder: {}, onLaunchDirectory: { _ in },
                    onToggleBan: {}, onDeleteManaged: {}, dismiss: {})
                    .clipShape(RoundedRectangle(cornerRadius: 15))
            }
        case .desktop:
            VStack(spacing: 18) {
                DesktopConfirmation(choice: DesktopChoice(icon: "person", title: L("官方登录", "Official account"),
                    detail: L("退出并重启 Claude", "Quit and restart Claude"), host: nil, routeID: nil, isDestructive: false,
                    action: .official), morphBridged: false, confirm: {}, dismissChoice: {})
                DesktopConfirmation(choice: DesktopChoice(icon: "arrow.uturn.backward", title: L("恢复配置", "Restore"),
                    detail: L("移除管家凭据并重启", "Remove Butler credentials and restart"), host: nil, routeID: nil, isDestructive: true,
                    action: .restore), morphBridged: false, confirm: {}, dismissChoice: {})
            }
            .frame(width: 490).padding(22)
            .background { base }
            .clipShape(RoundedRectangle(cornerRadius: 24))
        }
    }

    @ViewBuilder private var base: some View {
        if style.usesMacControls { MacPanelBackdrop() }
        else if style == .liquid { Color(white: 0.16).opacity(0.82) }
        else { Color(white: 0.08) }
    }
}
