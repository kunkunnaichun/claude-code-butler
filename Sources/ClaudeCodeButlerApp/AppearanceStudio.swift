import UniformTypeIdentifiers
import ButlerCore
import AppKit
import ButlerDesignSystem
import SwiftUI

@MainActor
final class StudioWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    let navigation = WorkspaceNavigation()
    private let owner: ButlerViewModel
    var onClose: (() -> Void)?

    init(owner: ButlerViewModel, initialPage: WorkspacePage = .studio,
         rememberFrame: Bool = true, initialScene: StudioScene = .dashboard, session: StudioSession? = nil) {
        self.owner = owner
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 750),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = L("Claude Code 管家", "Claude Code Butler")
        window.isReleasedWhenClosed = false
        window.delegate = self
        navigation.page = initialPage
        let host = NSHostingController(rootView: AppearanceStudio(owner: owner, navigation: navigation, scene: initialScene, session: session)
            .modifier(UpdatePresentation(model: owner, inWorkspace: true)))
        host.sizingOptions = []
        window.contentViewController = host
        window.toolbarStyle = .unified
        window.toolbar = NSToolbar(identifier: "WorkspaceToolbar")
        window.contentMinSize = NSSize(width: 830, height: 510)
        window.setContentSize(NSSize(width: 940, height: 750))
        window.center()
        if rememberFrame { window.setFrameAutosaveName("ButlerAppearanceStudio") }
    }

    func present(_ page: WorkspacePage? = nil) {
        owner.workspaceVisible = true
        if let page { navigation.open(page) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        owner.workspaceVisible = false
        window.contentViewController = nil
        onClose?()
    }
}

struct AppearanceStudio: View {
    let owner: ButlerViewModel
    @Bindable var navigation: WorkspaceNavigation
    @State var scene: StudioScene = .dashboard
    @State var session: StudioSession?
    @State private var previewError: String?

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            WorkspaceSidebar(navigation: navigation)
        } detail: {
            content
                .toolbar(.visible, for: .windowToolbar)
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
        }
    }

    private var title: String {
        if navigation.searching { return L("搜索", "Search") }
        if navigation.page == .studio, let session, session.editing {
            return L("编辑材质", "Edit Theme")
        }
        return navigation.page.title
    }

    private var subtitle: String {
        if navigation.searching { return "" }
        guard navigation.page == .studio else { return navigation.page.subtitle }
        let current = owner.preferences.activeTheme?.package.name ?? owner.preferences.panelAppearance.title
        if let session {
            if session.editing {
                let name = session.title.isEmpty ? L("未命名材质", "Untitled") : session.title
                return name + (session.isNew ? L(" · 新材质", " · New theme") :
                    session.dirty ? L(" · 未保存", " · Unsaved") : "")
            }
            if !session.isApplied(owner) {
                return L("预览 · ", "Preview · ") + session.title + L("　当前 · ", "    Active · ") + current
            }
        }
        return L("正在使用 · ", "Active · ") + current
    }

    @ViewBuilder private var content: some View {
        if navigation.searching {
            WorkspaceResults(navigation: navigation)
        } else if navigation.page == .studio {
            if let session {
                ThemeStudioContent(owner: owner, session: session, scene: $scene)
            } else if let previewError {
                ContentUnavailableView(L("无法加载预览", "Preview unavailable"),
                                       systemImage: "paintpalette", description: Text(previewError))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .task {
                        guard !Task.isCancelled, navigation.page == .studio else { return }
                        do { session = try StudioSession(owner: owner) }
                        catch { previewError = error.localizedDescription }
                    }
            }
        } else {
            WorkspaceDetail(owner: owner, navigation: navigation)
        }
    }
}

private struct ThemeStudioContent: View {
    let owner: ButlerViewModel
    @Bindable var session: StudioSession
    @Binding var scene: StudioScene
    @State private var enlarged = false
    @State private var errorMessage: String?
    @State private var prompt = false
    @State private var deleting = false
    @State private var discarding = false
    @State private var pending: ThemePackage?

    private var draft: ThemePackage? { session.package }
    private var editing: Bool { session.editing }
    private var current: Bool { session.isApplied(owner) }

    var body: some View {
        GeometryReader { area in
            HStack(alignment: .top, spacing: 16) {
                StudioStage(session: session, scene: $scene, enlarged: $enlarged)
                if !enlarged {
                    Group {
                        if editing, let draft {
                            ThemeInspector(package: Binding(get: { session.package ?? draft }, set: { session.edit($0) }),
                                           section: $session.inspector, desktop: session.model.desktopSelected,
                                           quotaEnabled: owner.preferences.showQuota)
                        } else {
                            StudioLibrary(owner: owner, session: session, scene: $scene,
                                          customize: { begin() })
                        }
                    }
                    .frame(width: min(318, max(244, area.size.width * 0.39)))
                }
            }
            .frame(width: area.size.width, height: area.size.height, alignment: .top)
        }
        .padding(16)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { tools }
            if editing {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("取消", "Cancel")) {
                        if session.dirty { discarding = true } else { cancel() }
                    }
                }
            }
            if !current {
                ToolbarItem(placement: .confirmationAction) {
                    Button(session.dirty || session.isNew ? L("保存并应用", "Save & Apply") : L("应用", "Apply")) { save(true) }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.borderedProminent)
                        .help(L("应用到终端和桌面", "Apply to Terminal and Desktop"))
                }
            }
        }
        .onDisappear { session.remember(in: owner) }
        .onAppear {
            if draft != nil { scene = .dashboard }
            owner.studioDraft = nil
        }
        .onChange(of: owner.preferences.showQuota, initial: true) { session.model.preferences.showQuota = owner.preferences.showQuota }
        .onChange(of: owner.preferences.showActivity, initial: true) { session.model.preferences.showActivity = owner.preferences.showActivity }
        .onChange(of: owner.preferences.quotaDisplay, initial: true) { session.model.preferences.quotaDisplay = owner.preferences.quotaDisplay }
        .onChange(of: owner.preferences.modelPickerStyle, initial: true) { session.model.preferences.modelPickerStyle = owner.preferences.modelPickerStyle }
        .onChange(of: owner.incomingTheme, initial: true) { _, value in
            if let value { owner.incomingTheme = nil; receive(value) }
        }
        .sheet(isPresented: $prompt) {
            ThemePromptSheet(seed: aiSeed, preview: { receive($0) })
        }
        .alert(L("无法完成操作", "Unable to finish"), isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(L("好", "OK")) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .alert(L("替换未保存的预览？", "Replace unsaved preview?"), isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { item in
            Button(L("替换", "Replace"), role: .destructive) { begin(importing: item) }
            Button(L("取消", "Cancel"), role: .cancel) {}
        }
        .alert(L("放弃本次修改？", "Discard your changes?"), isPresented: $discarding) {
            Button(L("放弃修改", "Discard"), role: .destructive) { cancel() }
            Button(L("继续编辑", "Keep Editing"), role: .cancel) {}
        }
        .alert(L("删除所选材质？", "Delete selected theme?"), isPresented: $deleting) {
            Button(L("删除", "Delete"), role: .destructive) {
                if let id = session.selectedID { perform { try owner.deleteTheme(id); session.restore(owner) } }
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        }
    }

    private var tools: some View {
        Menu {
            if editing {
                if session.isNew {
                    Button(L("仅保存到「我的」", "Save Without Applying")) { save(false) }
                } else if session.dirty {
                    if session.selectedID == owner.preferences.activeThemeID, let draft {
                        Button(L("另存副本…", "Save a Copy…")) { begin(importing: draft) }
                    } else {
                        Button(L("仅保存修改", "Save Changes Only")) { save(false) }
                    }
                }
                if !session.undoStack.isEmpty { Button(L("撤销", "Undo"), action: session.undo) }
                if !session.redoStack.isEmpty { Button(L("重做", "Redo"), action: session.redo) }
            } else {
                Button(action: importFile) { Label(L("导入材质…", "Import Theme…"), systemImage: "square.and.arrow.down") }
            }
            Button { prompt = true } label: { Label(L("AI 创作…", "AI Design…"), systemImage: "sparkles") }
            if let draft {
                Divider()
                Button(L("导出材质包…", "Export Theme…")) { exportFile(draft) }
                if !editing, let id = session.selectedID {
                    Button(L("另存副本…", "Save a Copy…")) { begin(importing: draft) }
                    if id != owner.preferences.activeThemeID {
                        Button(L("删除材质…", "Delete Theme…"), role: .destructive) { deleting = true }
                    }
                }
            }
        } label: {
            Label(L("更多操作", "More actions"), systemImage: "ellipsis.circle")
        }
        .help(editing ? L("保存选项和编辑操作", "Save and edit options") : L("导入、AI 创作与材质管理", "Import, design with AI and manage themes"))
    }

    private func begin(importing package: ThemePackage? = nil) {
        scene = .dashboard
        enlarged = false
        session.beginEditing(owner, importing: package)
    }

    private func cancel() {
        enlarged = false
        session.cancelEditing(owner)
    }

    private func save(_ apply: Bool) {
        perform {
            do {
                try session.commit(to: owner, apply: apply)
                enlarged = false
            } catch {
                if editing { session.inspector = .info; enlarged = false }
                throw error
            }
        }
    }

    private var aiSeed: ThemePackage {
        var value = draft ?? ThemePackage(name: session.style.title, base: session.style)
        if value.layout == nil { value.arrangement = DashboardLayout() }
        return value
    }

    private func receive(_ value: ThemePackage) {
        if editing && (session.dirty || session.isNew) { pending = value }
        else { begin(importing: value) }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { errorMessage = error.localizedDescription }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.butlerTheme, .json]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            perform { receive(try ThemePackage.read(url)) }
        }
    }

    private func exportFile(_ value: ThemePackage) {
        perform {
            let bytes = try value.encoded()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.butlerTheme]
            panel.nameFieldStringValue = value.name + ".butlertheme"
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                perform { try bytes.write(to: url, options: .atomic) }
            }
        }
    }

}
