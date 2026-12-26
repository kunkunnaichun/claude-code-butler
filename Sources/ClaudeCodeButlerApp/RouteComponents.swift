import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI

struct ImportTextView: NSViewRepresentable {
    @Environment(\.panelPalette) private var theme
    @Environment(\.previewDesktopHome) private var previewHome
    @Binding var text: String
    var singleLineBar: Bool = false
    var onSubmit: () -> Void

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ImportTextView
        var syncingFromSwiftUI = false
        init(_ parent: ImportTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard !syncingFromSwiftUI, let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                if (parent.singleLineBar && !flags.contains(.shift)) || flags.contains(.command) {
                    parent.onSubmit()
                    return true
                }
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = !singleLineBar
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.backgroundColor = .clear
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true

        let tv = NSTextView()
        tv.delegate = context.coordinator
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.usesFontPanel = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        tv.textColor = theme.macControls ? NSColor(theme.primaryText) : NSColor.white.withAlphaComponent(0.95)
        tv.insertionPointColor = theme.macControls ? NSColor(theme.primaryText) : .white
        tv.textContainerInset = NSSize(width: 2, height: singleLineBar ? 0 : 7)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.string = text
        scroll.documentView = tv
        guard previewHome == nil else { return scroll }

        DispatchQueue.main.async { [weak tv] in
            guard let tv, let window = tv.window else { return }
            if !window.isKeyWindow {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
            }
            window.makeFirstResponder(tv)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NSTextView else { return }
        tv.textColor = theme.macControls ? NSColor(theme.primaryText) : NSColor.white.withAlphaComponent(0.95)
        tv.insertionPointColor = theme.macControls ? NSColor(theme.primaryText) : .white
        if scroll.hasVerticalScroller != !singleLineBar {
            scroll.hasVerticalScroller = !singleLineBar
            tv.textContainerInset = NSSize(width: 2, height: singleLineBar ? 0 : 7)
            DispatchQueue.main.async { [weak tv] in
                guard let tv, let window = tv.window else { return }
                window.makeFirstResponder(tv)
                tv.scrollRangeToVisible(tv.selectedRange())
            }
        }
        if tv.string != text {
            context.coordinator.syncingFromSwiftUI = true
            tv.string = text
            context.coordinator.syncingFromSwiftUI = false
        }
    }
}

struct RouteAddButton: View {
    let glassNS: Namespace.ID
    let action: () -> Void
    @State private var pull = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dx = pull.width, dy = pull.height
        Button(action: action) {
            ZStack {
                RouteLiquidEdge(direction: -2.30 + (dx - dy) * 0.85)
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ThemePalette.default.primaryText)
                    .offset(x: dx * 0.9, y: dy * 0.9)
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.interactive(), in: SplitPillShape(radii: nil, glassEdgeWidth: 1.5))
        .glassEffectID("import-pod", in: glassNS)
        .glassEffectTransition(.matchedGeometry)
        .scaleEffect(x: 1 + abs(dx) * 0.10, y: 1 + abs(dy) * 0.10)
        .offset(x: dx * 1.7, y: dy * 1.7)
        .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.68), value: pull)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point) where !reduceMotion:
                pull = CGSize(width: min(1, max(-1, (point.x - 16) / 16)), height: min(1, max(-1, (point.y - 16) / 16)))
            default:
                pull = .zero
            }
        }
        .elasticPull(limit: 14)
        .help(L("液态变形导入：粘贴链接与 Key，自动识别并探测可用模型（密钥安全存入 Keychain）", "Paste a URL and key to check models. Keys are saved in Keychain."))
    }
}

private struct EditableCandidate: Identifiable {
    let candidate: ProbedRouteCandidate
    var name: String
    var id: String { candidate.id }
}

struct RouteImportGlassBar: View {
    enum BannerTone { case info, success, warning, error }
    struct StatusBanner { let tone: BannerTone; let text: String }

    let viewModel: ButlerViewModel
    let glassNS: Namespace.ID
    let separated: Bool
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var rawText = ""
    @State private var scanning = false
    @State private var importingID: String?
    @State private var candidates: [EditableCandidate] = []
    @State private var statusDetached = false
    @State private var banner: StatusBanner?
    @State private var importedIDs: Set<String> = []

    @Environment(\.panelPalette) private var theme
    private let mint = Color(red: 0.36, green: 0.86, blue: 0.62)
    private let amber = Color(red: 1.0, green: 0.82, blue: 0.28)
    private let coral = Color(red: 1.0, green: 0.45, blue: 0.40)

    private var localPrecheck: (dotColor: Color, text: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (theme.macControls ? theme.tertiaryText : Color.white.opacity(0.32), L("支持：网址 / 裸域名 + Key、export、JSON、curl", "URL or domain + key, export, JSON or curl")) }
        let draft = RouteTextParser.parseText(trimmed)
        if !draft.drafts.isEmpty { return (mint, L("可探测", "Ready")) }
        switch draft.diagnostics.stage {
        case .missingKey: return (amber, L("缺少 API Key", "API key required"))
        case .missingURL: return (amber, L("缺少地址", "URL required"))
        default: return (coral, L("未识别", "Unknown"))
        }
    }

    var body: some View {
        let hasText = !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let check = localPrecheck
        let apart = separated || reduceMotion || theme.macControls

        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: expanded ? .top : .center, spacing: apart ? 12 : 0) {
                HStack(alignment: expanded ? .top : .center, spacing: 5) {
                    Button(action: loadClipboardAndScan) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.primaryText.opacity(0.78))
                            .frame(width: 24, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .elasticPull()
                    .disabled(scanning || importingID != nil)
                    .help(L("读取剪贴板并自动探测", "Read clipboard and check models"))

                    ZStack(alignment: expanded ? .topLeading : .leading) {
                        if rawText.isEmpty {
                            Text(verbatim: expanded ? L("粘贴多行配置，⌘↩ 探测", "Paste multiple lines, then press ⌘↩") : L("⌘V 粘贴接口地址和 API Key", "⌘V Paste URL and API key"))
                                .font(FontPalette.sans(size: 12))
                                .foregroundStyle(theme.primaryText.opacity(0.80))
                                .lineLimit(1)
                                .padding(.leading, 8)
                                .padding(.top, expanded ? 7 : 0)
                                .allowsHitTesting(false)
                        }
                        ImportTextView(text: $rawText, singleLineBar: !expanded, onSubmit: scanText)
                            .frame(height: expanded ? 126 : 15)
                            .clipped()
                    }

                    if hasText {
                        Circle().fill(check.dotColor).frame(width: 6, height: 6)
                            .frame(height: expanded ? 28 : 16)
                        Text(check.text)
                            .font(FontPalette.sans(size: 10, medium: true))
                            .foregroundStyle(theme.primaryText)
                            .fixedSize()
                            .frame(height: expanded ? 28 : 16)
                        Button {
                            rawText = ""; candidates = []; banner = nil; importedIDs = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.primaryText.opacity(0.64))
                                .frame(width: 20, height: 28)
                        }
                        .buttonStyle(.plain)
                        .elasticPull()
                        .help(L("清空", "Clear"))
                    }

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.16)) { expanded.toggle() }
                    } label: {
                        Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .frame(width: 26, height: 28)
                    }
                    .buttonStyle(.plain)
                    .elasticPull()
                    .help(expanded ? L("收回输入区", "Collapse input") : L("展开多行输入区", "Expand input"))
                }
                .padding(.leading, 9)
                .padding(.trailing, 6)
                .frame(height: expanded ? 142 : (apart ? 34 : 46))
                .panelSurface(.clear.interactive(), in: .rect(cornerRadius: apart || expanded ? 17 : 23))
                .frame(height: expanded ? 142 : 36)
                .glassEffectID("import-pod", in: glassNS)
                .glassEffectTransition(.matchedGeometry)

                if hasText {
                    Button(action: scanText) {
                        HStack(spacing: 5) {
                            Text(scanning ? L("探测中", "Testing") : L("探测", "Test")).font(FontPalette.sans(size: 12, medium: true))
                            if scanning { ProgressView().controlSize(.mini) }
                            else { Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)) }
                        }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 13)
                        .frame(height: 32)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .panelSurface(.clear.tint(theme.terracotta.opacity(0.32)).interactive(), in: .capsule, control: true)
                    .keyboardShortcut(.return, modifiers: .command)
                    .glassEffectID("import-scan", in: glassNS)
                    .glassEffectTransition(.matchedGeometry)
                    .elasticPull()
                    .disabled(scanning || importingID != nil)
                }

                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .panelSurface(.clear.interactive(), in: .circle, control: true)
                .glassEffectID("import-close", in: glassNS)
                .glassEffectTransition(.matchedGeometry)
                .scaleEffect(apart ? 1 : 1.30)
                .elasticPull()
                .help(L("收起导入栏", "Close import"))
            }
            .padding(.trailing, apart || expanded ? 0 : 21)
            .frame(height: expanded ? 142 : 36)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12), value: hasText)

            if let banner {
                let tint = bannerColor(for: banner.tone)
                HStack(alignment: .center, spacing: 6) {
                    if scanning || importingID != nil { ProgressView().controlSize(.mini) }
                    else { Image(systemName: bannerIcon(for: banner.tone)).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint) }
                    Text(banner.text).font(FontPalette.sans(size: 11, medium: true)).foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if !importedIDs.isEmpty && importingID == nil {
                        Button(action: dismiss) {
                            Text(L("完成", "Done")).font(FontPalette.sans(size: 10.5, medium: true)).foregroundStyle(theme.primaryText)
                                .padding(.horizontal, 9).padding(.vertical, 3)
                        }
                        .modifier(RouteToolbarButton()).elasticPull()
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 6)
                .panelSurface(.clear, in: .rect(cornerRadius: 15))
                .glassEffectID("probe-status", in: glassNS)
                .glassEffectTransition(.matchedGeometry)
                .elasticPull(limit: 8)
                .scaleEffect(x: reduceMotion || statusDetached ? 1 : 0.94, y: reduceMotion || statusDetached ? 1 : 0.74, anchor: .top)
                .offset(y: reduceMotion || statusDetached ? 0 : -11)
                .transition(reduceMotion ? .opacity : .offset(y: -9).combined(with: .scale(scale: 0.74, anchor: .top)).combined(with: .opacity))
            }

            if !candidates.isEmpty {
                let pendingCount = candidates.filter { $0.candidate.ok && !importedIDs.contains($0.id) }.count
                if pendingCount > 1 {
                    HStack {
                        Text(L("共识别 \(candidates.count) 条路线", "Routes found: \(candidates.count)")).font(FontPalette.sans(size: 11, medium: true)).foregroundStyle(theme.primaryText)
                        Spacer()
                        Button(action: importAllAvailable) {
                            Text(L("全部加入可用 (\(pendingCount))", "Add ready (\(pendingCount))")).font(FontPalette.sans(size: 10.5, medium: true)).foregroundStyle(theme.primaryText)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                        }
                        .modifier(RouteToolbarButton()).elasticPull().disabled(importingID != nil)
                    }
                }
                if candidates.count <= 2 {
                    VStack(spacing: 11) { ForEach($candidates) { $item in candidateCard($item) } }
                } else {
                    ScrollView { VStack(spacing: 11) { ForEach($candidates) { $item in candidateCard($item) } } }
                        .scrollIndicators(.hidden).frame(height: 184)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .spring(duration: 0.39, bounce: 0.16), value: banner != nil)
        .task(id: banner != nil) {
            guard banner != nil else { statusDetached = false; return }
            guard !reduceMotion else { statusDetached = true; return }
            try? await Task.sleep(for: .milliseconds(195))
            guard !Task.isCancelled, banner != nil else { return }
            withAnimation(.spring(duration: 0.59, bounce: 0.47)) { statusDetached = true }
        }
        .onChange(of: rawText) { _, _ in
            if !scanning && importingID == nil { candidates = []; importedIDs = []; banner = nil }
        }
    }

    private func candidateCard(_ itemBinding: Binding<EditableCandidate>) -> some View {
        let item = itemBinding.wrappedValue
        let cand = item.candidate
        let isImported = importedIDs.contains(cand.id)
        let cardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField(L("路线名称", "Route name"), text: itemBinding.name)
                    .textFieldStyle(.plain)
                    .font(FontPalette.sans(size: 12.5, medium: true))
                    .foregroundStyle(theme.primaryText)
                Spacer(minLength: 4)
                Circle().fill(cand.ok && cand.isClaudeReady ? mint : (cand.ok ? amber : coral)).frame(width: 6, height: 6)
                Text(cand.ok ? (cand.isClaudeReady ? L("可用 · \(cand.claudeModels.count) Claude", "Ready · \(cand.claudeModels.count) Claude") : L("非 Claude 接口", "No Claude models")) : routeMessage(cand.reason))
                    .font(FontPalette.mono(size: 10, medium: true))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)
            }
            Text("\(cand.baseURL)  ·  \(cand.keyMasked)")
                .font(FontPalette.mono(size: 10))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1).truncationMode(.middle)
            if !cand.models.isEmpty {
                let preview = (cand.claudeModels.isEmpty ? cand.models : cand.claudeModels).prefix(5).map { ModelCatalog.formatDisplayName($0) }
                Text(L("探测到：", "Found: ") + preview.joined(separator: " · ") + (cand.models.count > 5 ? L(" 等 \(cand.models.count) 个", " (\(cand.models.count) total)") : ""))
                    .font(FontPalette.sans(size: 10.5)).foregroundStyle(theme.primaryText).lineLimit(2)
            }
            HStack {
                if !cand.ok {
                    Text(L("探测未通过，仍可先写入", "Test failed. You can still save.")).font(FontPalette.sans(size: 10.5)).foregroundStyle(theme.secondaryText)
                } else if !cand.isClaudeReady {
                    Text(L("返回非 Claude 模型列表", "No Claude models returned")).font(FontPalette.sans(size: 10.5)).foregroundStyle(theme.secondaryText)
                }
                Spacer()
                if isImported {
                    Button(action: dismiss) {
                        Text(L("已加入 Routes ✓", "Added ✓")).font(FontPalette.sans(size: 11, medium: true)).foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    .modifier(RouteToolbarButton()).elasticPull()
                } else {
                    Button { Task { await importItem(item) } } label: {
                        Text(importingID == cand.id ? L("写入中…", "Saving…") : (cand.alreadyExists ? L("更新配置", "Update") : L("加入 Routes", "Add route")))
                            .font(FontPalette.sans(size: 11, medium: true)).foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 11).padding(.vertical, 4.5)
                    }
                    .modifier(RouteToolbarButton()).elasticPull().disabled(importingID != nil)
                }
            }
        }
        .padding(11)
        .panelSurface(.clear, in: cardShape)
        .glassEffectID("probe-result-\(cand.id)", in: glassNS)
    }

    private func loadClipboardAndScan() {
        let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !clip.isEmpty else {
            banner = StatusBanner(tone: .warning, text: L("剪贴板为空或不含纯文本，请先复制链接与 API Key", "Copy the URL and API key as plain text first."))
            return
        }
        rawText = clip
        scanText()
    }

    private func scanText() {
        guard !scanning, importingID == nil else { return }
        let input = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            banner = StatusBanner(tone: .warning, text: L("请先粘贴包含接口地址与 API Key 的内容", "Paste the endpoint and API key first."))
            return
        }
        scanning = true
        banner = nil
        candidates = []
        let progress = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard scanning, !Task.isCancelled else { return }
            banner = StatusBanner(tone: .info, text: L("正在解析内容并向 /v1/models 发起探测…", "Parsing and checking /v1/models…"))
        }
        Task {
            let existingIDs = Set(viewModel.resolvedRoutesByID.keys)
            let result = await RouteTextParser.parseAndProbe(
                input,
                existingIDs: existingIDs,
                prober: viewModel.routeProber,
                modelCatalog: viewModel.modelCatalog
            )
            progress.cancel()
            scanning = false
            guard rawText.trimmingCharacters(in: .whitespacesAndNewlines) == input else { banner = nil; return }
            candidates = result.candidates.map { EditableCandidate(candidate: $0, name: $0.name) }
            let tone: BannerTone = switch result.diagnostics.stage {
            case .ok: .success
            case .missingKey, .missingURL, .nonClaude: .warning
            case .empty, .probeFailed, .parsed: .error
            }
            banner = StatusBanner(tone: tone, text: result.diagnostics.summary)
        }
    }

    private func importItem(_ item: EditableCandidate) async {
        importingID = item.id
        banner = StatusBanner(tone: .info, text: L("正在安全写入 Keychain 并验证路线健康状态…", "Saving to Keychain and checking routes…"))
        let result = await viewModel.importCandidate(item.candidate, displayName: item.name)
        importingID = nil
        if result.ok {
            importedIDs.insert(item.id)
            banner = StatusBanner(tone: .success, text: result.message)
        } else {
            banner = StatusBanner(tone: .error, text: result.message)
        }
    }

    private func importAllAvailable() {
        let pending = candidates.filter { $0.candidate.ok && !importedIDs.contains($0.id) }
        guard !pending.isEmpty else { return }
        Task { for item in pending { await importItem(item) } }
    }

    private func bannerColor(for tone: BannerTone) -> Color {
        switch tone {
        case .info: theme.primaryText.opacity(0.86)
        case .success: mint
        case .warning: amber
        case .error: coral
        }
    }

    private func bannerIcon(for tone: BannerTone) -> String {
        switch tone {
        case .info: "dot.radiowaves.left.and.right"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }
}

struct ModelPickerRow: View {
    let title: String
    var badge: String? = nil
    var trailingDetail: String? = nil
    var selected: Bool = false
    var highlightSelectedText: Bool = false
    var showsChevron: Bool = false
    let ink: Color
    let blue: Color
    let badgeKraft: Color
    let action: () -> Void
    @Environment(\.panelAppearance) private var rowAppearance
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title)
                    .font(FontPalette.sans(size: 13.5, medium: selected))
                    .foregroundStyle((selected && highlightSelectedText) ? blue : ink)
                if let badge {
                    Text(badge)
                        .font(FontPalette.sans(size: 10.5, medium: true))
                        .foregroundStyle(ink.opacity(0.65))
                        .padding(.horizontal, 6.5).padding(.vertical, 2)
                        .background(badgeKraft, in: Capsule())
                }
                Spacer(minLength: 6)
                if let trailingDetail {
                    Text(trailingDetail).font(FontPalette.sans(size: 12)).foregroundStyle(ink.opacity(0.48))
                }
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(blue)
                } else if showsChevron {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(ink.opacity(0.38))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? (rowAppearance.usesMacControls ? ink.opacity(0.08) : Color.black.opacity(0.035)) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct ModelPickerPopover: View {
    let catalog: ModelCatalog
    let discoveredModels: [String]
    var routeCounts: [String: Int] = [:]
    var useModernStyle: Bool = false
    @Binding var selectedFamily: String
    @Binding var selectedModel: String
    @Binding var enable1M: Bool
    let onChanged: () -> Void

    @State private var showingAllModels = false

    @Environment(\.panelAppearance) private var detailStyle
    @Environment(\.colorScheme) private var detailScheme
    private var colors: DetailPalette { DetailPalette(detailStyle, detailScheme) }
    private var ink: Color { !detailStyle.usesMacControls ? Color(red: 0.078, green: 0.078, blue: 0.075) : colors.ink }
    private var canvas: Color {
        if detailStyle.usesMacControls { return colors.canvas }
        return useModernStyle
            ? Color(red: 0.945, green: 0.941, blue: 0.925)
            : Color(red: 0.933, green: 0.918, blue: 0.882)
    }
    private var card: Color {
        if detailStyle.usesMacControls { return colors.card }
        return useModernStyle
            ? Color(red: 0.996, green: 0.996, blue: 0.992)
            : Color(red: 0.969, green: 0.961, blue: 0.941)
    }
    private var border: Color {
        if detailStyle.usesMacControls { return ink.opacity(0.22) }
        return useModernStyle
            ? Color(red: 0.898, green: 0.890, blue: 0.871)
            : Color(red: 0.871, green: 0.847, blue: 0.800)
    }
    private var divider: Color {
        if detailStyle.usesMacControls { return ink.opacity(0.16) }
        return useModernStyle
            ? Color(red: 0.910, green: 0.902, blue: 0.882)
            : Color(red: 0.855, green: 0.831, blue: 0.780)
    }
    private var badgeKraft: Color { !detailStyle.usesMacControls ? Color(red: 0.894, green: 0.871, blue: 0.824) : ink.opacity(0.12) }
    private var nativePillFill: Color { !detailStyle.usesMacControls ? Color(red: 0.902, green: 0.933, blue: 0.984) : colors.accent.opacity(0.16) }
    private var nativePillText: Color { !detailStyle.usesMacControls ? Color(red: 0.149, green: 0.212, blue: 0.306) : ink }
    private var blue: Color { !detailStyle.usesMacControls ? Color(red: 0.141, green: 0.388, blue: 0.851) : colors.accent }

    private var mergedCatalog: ModelCatalog {
        catalog.merging(discoveredModels: discoveredModels)
    }

    private var presets: [(family: String, id: String, label: String)] {
        mergedCatalog.families
            .filter { $0.id != "custom" }
            .compactMap { fam in
                guard let latest = ModelCatalog.latestModel(in: fam) else { return nil }
                return (fam.id, latest.id, latest.label)
            }
    }

    /// Secondary list entries sorted by the active visual style:
    /// - Legacy (default kraft): Opus -> Sonnet -> Fable -> Haiku -> 其他 (clean flat rows, no pills/headers).
    /// - Modern (Claude native): Fable -> Opus -> Sonnet -> Haiku -> 其他 (pills + Fable description).
    private var moreEntries: [(family: String, id: String, label: String, count: Int)] {
        let priority: [String: Int] = useModernStyle
            ? ["fable": 0, "opus": 1, "sonnet": 2, "haiku": 3, "custom": 4]
            : ["opus": 0, "sonnet": 1, "fable": 2, "haiku": 3, "custom": 4]
        let orderedFamilies = mergedCatalog.families.sorted {
            (priority[$0.id] ?? 9) < (priority[$1.id] ?? 9)
        }
        return orderedFamilies.flatMap { fam in
            fam.models.map {
                (family: fam.id, id: $0.id, label: $0.label, count: routeCounts[$0.id] ?? 0)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill((detailStyle.usesMacControls ? ink : Color.black).opacity(0.14)).frame(width: 30, height: 3.5).padding(.top, 8).padding(.bottom, 6)
            HStack {
                if showingAllModels {
                    Button {
                        withAnimation(.spring(duration: 0.26, bounce: 0.12)) { showingAllModels = false }
                    } label: {
                        Image(systemName: "arrow.left").font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(ink.opacity(0.84)).frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 24, height: 24)
                }
                Spacer()
                Text(showingAllModels ? (useModernStyle ? L("更多模型", "More models") : "More models") : L("选择模型", "Choose model"))
                    .font(FontPalette.sans(size: 14.5, medium: true)).foregroundStyle(ink)
                Spacer()
                Color.clear.frame(width: 24, height: 24)
            }
            .padding(.horizontal, 14).padding(.bottom, 12)

            if showingAllModels {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(moreEntries.enumerated()), id: \.element.id) { idx, entry in
                            if useModernStyle {
                                nativeMoreRow(entry)
                            } else {
                                ModelPickerRow(
                                    title: entry.label,
                                    selected: selectedFamily != "auto" && selectedModel == entry.id,
                                    highlightSelectedText: true,
                                    ink: ink, blue: blue, badgeKraft: badgeKraft
                                ) {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        selectedFamily = entry.family
                                        selectedModel = entry.id
                                    }
                                    onChanged()
                                }
                            }
                            if idx < moreEntries.count - 1 {
                                Rectangle().fill(divider).frame(height: useModernStyle ? 0.6 : 0.55)
                            }
                        }
                    }
                    .background(card, in: RoundedRectangle(cornerRadius: !detailStyle.usesMacControls && useModernStyle ? 16 : colors.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: !detailStyle.usesMacControls && useModernStyle ? 16 : colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: useModernStyle ? 368 : 278)
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            } else {
                VStack(alignment: .leading, spacing: 11) {
                    VStack(spacing: 0) {
                        ModelPickerRow(title: L("默认（自动）", "Default (auto)"), badge: L("推荐", "Suggested"), selected: selectedFamily == "auto", ink: ink, blue: blue, badgeKraft: badgeKraft) {
                            withAnimation(.snappy(duration: 0.22)) { selectedFamily = "auto" }
                            onChanged()
                        }
                        Rectangle().fill(divider).frame(height: 0.55)
                        ForEach(presets, id: \.id) { preset in
                            ModelPickerRow(
                                title: preset.label,
                                selected: selectedFamily != "auto" && selectedModel == preset.id,
                                ink: ink, blue: blue, badgeKraft: badgeKraft
                            ) {
                                withAnimation(.snappy(duration: 0.22)) {
                                    selectedFamily = preset.family
                                    selectedModel = preset.id
                                }
                                onChanged()
                            }
                            Rectangle().fill(divider).frame(height: 0.55)
                        }
                        ModelPickerRow(
                            title: L("更多模型", "More models"),
                            trailingDetail: selectedFamily != "auto" && !presets.contains(where: { $0.id == selectedModel })
                                ? ModelCatalog.formatDisplayName(selectedModel) : nil,
                            showsChevron: true,
                            ink: ink, blue: blue, badgeKraft: badgeKraft
                        ) {
                            withAnimation(.spring(duration: 0.26, bounce: 0.12)) { showingAllModels = true }
                        }
                    }
                    .background(card, in: RoundedRectangle(cornerRadius: colors.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))

                    Text(L("模型目录来自单一 JSON 与各站点 /v1/models 动态探测；选「默认」沿用各路线原有配置。", "Models come from the catalog and /v1/models. Default keeps each route’s settings."))
                        .font(FontPalette.sans(size: 11.2)).foregroundStyle(ink.opacity(0.56))
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("1M 上下文窗口", "1M context")).font(FontPalette.sans(size: 13.5, medium: true)).foregroundStyle(ink)
                            Text(L("启用 1M 长上下文 beta 请求头", "Enable the 1M context beta header")).font(FontPalette.sans(size: 11)).foregroundStyle(ink.opacity(0.56))
                        }
                        Spacer()
                        PanelToggle(title: L("1M 上下文窗口", "1M context"), isOn: Binding(get: { enable1M }, set: { enable1M = $0; onChanged() }), legacyTint: blue)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(card, in: RoundedRectangle(cornerRadius: colors.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))
                }
                .padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
        .frame(width: 296)
        .background(canvas)
        .environment(\.colorScheme, colors.scheme)
    }

    private func nativeMoreRow(_ entry: (family: String, id: String, label: String, count: Int)) -> some View {
        let isSelected = selectedFamily != "auto" && selectedModel == entry.id
        let isFable = entry.family == "fable"
        let isOpus = entry.family == "opus"
        let hasCounts = !routeCounts.isEmpty
        let pillLabel: String? = {
            if isFable {
                return hasCounts ? (entry.count > 0 ? L("旗舰 · \(entry.count) 站", "Flagship · \(entry.count) sites") : L("旗舰 · 待开放", "Flagship · Soon")) : L("旗舰", "Flagship")
            }
            if isOpus {
                return hasCounts ? (entry.count > 0 ? L("\(entry.count) 站", "\(entry.count) sites") : L("待开放", "Soon")) : "Pro"
            }
            return nil
        }()
        let pillFill = (hasCounts && entry.count == 0) ? (detailStyle.usesMacControls ? ink.opacity(0.08) : Color.black.opacity(0.055)) : nativePillFill
        let pillInk = (hasCounts && entry.count == 0) ? ink.opacity(0.48) : nativePillText

        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                selectedFamily = entry.family
                selectedModel = entry.id
            }
            onChanged()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(entry.label)
                        .font(FontPalette.sans(size: 14.5, medium: isSelected))
                        .foregroundStyle(isSelected ? blue : ink)
                    if let pillLabel {
                        Text(pillLabel)
                            .font(FontPalette.sans(size: 10.5, medium: true))
                            .foregroundStyle(pillInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(pillFill, in: Capsule())
                    }
                    Spacer(minLength: 6)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(blue)
                    }
                }
                if isFable {
                    Text(
                        hasCounts && entry.count == 0
                            ? L("高阶扩展推理系列；当前已检测站点暂未开放，上线后点击「校验」即可自动识别。", "Extended reasoning is unavailable on these routes. Check again when supported.")
                            : L("高阶扩展推理系列；支持与常规线路分开切换，适合复杂长程推理任务。", "Extended reasoning for complex tasks. Switch independently of standard routes.")
                    )
                    .font(FontPalette.sans(size: 11.2))
                    .foregroundStyle(ink.opacity(0.56))
                    .lineSpacing(2.2)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, isFable ? 12 : 12.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RouteContextRow: View {
    let title: String
    var subtitle: String? = nil
    var trailingBadge: String? = nil
    var trailingIcon: String? = nil
    var tint: Color? = nil
    let ink: Color
    let badgeKraft: Color
    let action: () -> Void
    @Environment(\.panelAppearance) private var rowAppearance
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title).font(FontPalette.sans(size: 13, medium: true)).foregroundStyle(tint ?? ink).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(FontPalette.mono(size: 10)).foregroundStyle(ink.opacity(0.48)).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 6)
                if let trailingBadge {
                    Text(trailingBadge).font(FontPalette.mono(size: 10, medium: true)).foregroundStyle(ink.opacity(0.66))
                        .padding(.horizontal, 6.5).padding(.vertical, 2).background(badgeKraft, in: Capsule())
                } else if let trailingIcon {
                    Image(systemName: trailingIcon).font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle((tint ?? ink).opacity(tint == nil ? 0.50 : 0.90))
                }
            }
            .padding(.horizontal, 13).padding(.vertical, subtitle == nil ? 10 : 8.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? (rowAppearance.usesMacControls ? ink.opacity(0.08) : Color.black.opacity(0.035)) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
    }
}

struct RouteContextPopover: View {
    var balance: BalanceSnapshot? = nil
    var onBalance: (() -> Void)? = nil
    let route: RouteEntry
    let ban: RouteBanBadge?
    let recentDirectories: [String]
    let onLaunch: () -> Void
    let onContinue: () -> Void
    let onChooseFolder: () -> Void
    let onLaunchDirectory: (String) -> Void
    let onToggleBan: () -> Void
    let onDeleteManaged: (() -> Void)?
    let dismiss: () -> Void

    @Environment(\.panelAppearance) private var detailStyle
    @Environment(\.colorScheme) private var detailScheme
    private var colors: DetailPalette { DetailPalette(detailStyle, detailScheme) }
    private var ink: Color { !detailStyle.usesMacControls ? Color(red: 0.078, green: 0.078, blue: 0.075) : colors.ink }
    private var canvas: Color { !detailStyle.usesMacControls ? Color(red: 0.933, green: 0.918, blue: 0.882) : colors.canvas }
    private var card: Color { !detailStyle.usesMacControls ? Color(red: 0.969, green: 0.961, blue: 0.941) : colors.card }
    private var border: Color { !detailStyle.usesMacControls ? Color(red: 0.871, green: 0.847, blue: 0.800) : ink.opacity(0.22) }
    private var divider: Color { !detailStyle.usesMacControls ? Color(red: 0.855, green: 0.831, blue: 0.780) : ink.opacity(0.16) }
    private var badgeKraft: Color { !detailStyle.usesMacControls ? Color(red: 0.894, green: 0.871, blue: 0.824) : ink.opacity(0.12) }
    private var blue: Color { !detailStyle.usesMacControls ? Color(red: 0.141, green: 0.388, blue: 0.851) : colors.accent }

    private func tildePath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().fill((detailStyle.usesMacControls ? ink : Color.black).opacity(0.14)).frame(width: 28, height: 3.5).frame(maxWidth: .infinity).padding(.top, 2)
            VStack(spacing: 2) {
                Text(route.name).font(FontPalette.serif(size: 15, display: false, medium: true)).foregroundStyle(ink)
                Text(route.host).font(FontPalette.mono(size: 10.5)).foregroundStyle(ink.opacity(0.52))
                if let check = route.check {
                    Text(check.statusLine).font(FontPalette.sans(size: 11, medium: true))
                        .foregroundStyle(ink.opacity(0.78)).help(check.datedStatus)
                }
            }
            .frame(maxWidth: .infinity).padding(.bottom, 2)

            if let onBalance {
                RouteContextRow(title: L("查询余额", "Check balance"), subtitle: balance?.label,
                                trailingIcon: "creditcard", ink: ink, badgeKraft: badgeKraft) {
                    dismiss()
                    onBalance()
                }
                .background(card, in: RoundedRectangle(cornerRadius: colors.radius))
                .overlay(RoundedRectangle(cornerRadius: colors.radius).strokeBorder(border, lineWidth: 0.6))
            }

            if let ban {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("当前不可用", "Unavailable")).font(FontPalette.sans(size: 12.5, medium: true)).foregroundStyle(ink)
                        Text(ban.detail).font(FontPalette.sans(size: 11)).foregroundStyle(ink.opacity(0.58))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 13).padding(.vertical, 9.5)
                    Rectangle().fill(divider).frame(height: 0.55)
                    RouteContextRow(title: L("打开站点控制台", "Open provider console"), trailingIcon: "arrow.up.right", tint: blue, ink: ink, badgeKraft: badgeKraft) {
                        if let url = URL(string: route.topUpURL) { NSWorkspace.shared.open(url) }
                        dismiss()
                    }
                    if ban.isManual {
                        Rectangle().fill(divider).frame(height: 0.55)
                        RouteContextRow(title: L("恢复启用此路线", "Resume route"), trailingIcon: "checkmark.circle", ink: ink, badgeKraft: badgeKraft) {
                            onToggleBan(); dismiss()
                        }
                    }
                }
                .background(card, in: RoundedRectangle(cornerRadius: colors.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))
            } else {
                VStack(spacing: 0) {
                    RouteContextRow(title: L("启动新会话", "New session"), trailingIcon: "terminal", ink: ink, badgeKraft: badgeKraft) { onLaunch(); dismiss() }
                    Rectangle().fill(divider).frame(height: 0.55)
                    RouteContextRow(title: L("继续上次对话", "Resume last chat"), trailingBadge: "-c", ink: ink, badgeKraft: badgeKraft) { onContinue(); dismiss() }
                    Rectangle().fill(divider).frame(height: 0.55)
                    RouteContextRow(title: L("选择文件夹并启动…", "Choose folder and start…"), trailingIcon: "folder", ink: ink, badgeKraft: badgeKraft) {
                        dismiss(); DispatchQueue.main.async { onChooseFolder() }
                    }
                }
                .background(card, in: RoundedRectangle(cornerRadius: colors.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))

                if !recentDirectories.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("最近工作目录", "Recent folders")).font(FontPalette.sans(size: 10.5, medium: true)).foregroundStyle(ink.opacity(0.55)).padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(recentDirectories.enumerated()), id: \.element) { idx, dir in
                                let name = URL(fileURLWithPath: dir).lastPathComponent
                                RouteContextRow(title: name.isEmpty ? tildePath(dir) : name, subtitle: tildePath(dir), trailingIcon: "arrow.up.right", ink: ink, badgeKraft: badgeKraft) {
                                    onLaunchDirectory(dir); dismiss()
                                }
                                if idx < recentDirectories.count - 1 { Rectangle().fill(divider).frame(height: 0.55) }
                            }
                        }
                        .background(card, in: RoundedRectangle(cornerRadius: colors.radius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))
                    }
                }

                VStack(spacing: 0) {
                    RouteContextRow(title: L("打开站点控制台", "Open provider console"), trailingIcon: "arrow.up.right", tint: blue, ink: ink, badgeKraft: badgeKraft) {
                        if let url = URL(string: route.topUpURL) { NSWorkspace.shared.open(url) }
                        dismiss()
                    }
                    Rectangle().fill(divider).frame(height: 0.55)
                    RouteContextRow(title: L("临时屏蔽此路线", "Pause route"), trailingIcon: "nosign", tint: detailStyle.usesMacControls ? colors.warning : Color(red: 0.788, green: 0.392, blue: 0.259), ink: ink, badgeKraft: badgeKraft) {
                        onToggleBan(); dismiss()
                    }
                    if let onDeleteManaged {
                        Rectangle().fill(divider).frame(height: 0.55)
                        RouteContextRow(title: L("从管家移除此路线", "Remove route"), trailingIcon: "trash", tint: detailStyle.usesMacControls ? colors.danger : Color(red: 0.788, green: 0.392, blue: 0.259), ink: ink, badgeKraft: badgeKraft) {
                            onDeleteManaged(); dismiss()
                        }
                    }
                }
                .background(card, in: RoundedRectangle(cornerRadius: colors.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: colors.radius, style: .continuous).strokeBorder(border, lineWidth: 0.6))
            }
        }
        .padding(.horizontal, 13).padding(.top, 8).padding(.bottom, 13)
        .frame(width: 266)
        .background(canvas)
        .environment(\.colorScheme, colors.scheme)
    }
}

struct RouteSuspensionPopover: View {
    let route: RouteEntry
    let ban: RouteBanBadge
    let dismiss: () -> Void

    @Environment(\.panelAppearance) private var detailStyle
    @Environment(\.colorScheme) private var detailScheme
    private var colors: DetailPalette { DetailPalette(detailStyle, detailScheme) }
    private var ink: Color { !detailStyle.usesMacControls ? Color(red: 0.078, green: 0.078, blue: 0.075) : colors.ink }
    private var paper: Color { !detailStyle.usesMacControls ? Color(red: 0.980, green: 0.976, blue: 0.961) : colors.canvas }
    private var terracotta: Color { !detailStyle.usesMacControls ? Color(red: 0.851, green: 0.467, blue: 0.341) : colors.accent }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 5) {
                Image(systemName: "asterisk").font(.system(size: 13, weight: .bold)).foregroundStyle(terracotta)
                Text(route.name).font(FontPalette.serif(size: 15, display: true, medium: true)).foregroundStyle(ink)
            }
            Text(L("该路线已暂停", "Route paused")).font(FontPalette.sans(size: 17, medium: true)).foregroundStyle(ink)
            SketchPadlock(color: ink, size: 34).padding(.vertical, 2)
            Text(L("由于检测到异常或模型限制，已暂时拦截「\(route.name)」。你的密钥和其他路线不受影响。", "“\(route.name)” was paused due to an error or model restriction. Your key and other routes are unaffected."))
                .font(FontPalette.sans(size: 12)).foregroundStyle(ink.opacity(0.84))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 7) {
                    Text("1").font(FontPalette.mono(size: 11, medium: true)).foregroundStyle(ink.opacity(0.65))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(L("暂停原因", "Reason")).font(FontPalette.sans(size: 11.5, medium: true)).foregroundStyle(ink)
                        Text(ban.detail).font(FontPalette.sans(size: 11)).foregroundStyle(ink.opacity(0.58))
                    }
                }
                HStack(alignment: .top, spacing: 7) {
                    Text("2").font(FontPalette.mono(size: 11, medium: true)).foregroundStyle(ink.opacity(0.65))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(L("如何处理", "Next steps")).font(FontPalette.sans(size: 11.5, medium: true)).foregroundStyle(ink)
                        Text(L("请在上方切换受支持的模型，或改用其他可用路线。", "Select a supported model or another available route.")).font(FontPalette.sans(size: 11)).foregroundStyle(ink.opacity(0.58))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(detailStyle.usesMacControls ? colors.card : Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(detailStyle.usesMacControls ? ink.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.6))

            Button {
                if let url = URL(string: route.topUpURL) { NSWorkspace.shared.open(url) }
                dismiss()
            } label: {
                Text(L("打开控制台", "Open console")).font(FontPalette.sans(size: 12, medium: true)).foregroundStyle(detailStyle.usesMacControls ? colors.accent : Color(red: 0.14, green: 0.39, blue: 0.85))
            }
            .buttonStyle(.plain)

            Button(action: dismiss) {
                Text(L("知道了", "OK")).font(FontPalette.sans(size: 12, medium: true)).foregroundStyle(colors.inverse)
                    .frame(maxWidth: .infinity).padding(.vertical, 8).background(ink, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16).frame(width: 268).background(paper).environment(\.colorScheme, colors.scheme)
    }
}

struct RouteTileButton: View {
    let owner: ButlerViewModel
    @Environment(\.panelAppearance) private var appearance
    let theme: ThemePalette
    let route: RouteEntry
    let modelLabel: String
    let tileIndex: Int
    let shows1M: Bool
    let ban: RouteBanBadge?
    let disabled: Bool
    let onLaunch: () -> Void
    let onContinue: () -> Void
    let onChooseFolder: () -> Void
    let onLaunchDirectory: (String) -> Void
    let recentDirectories: [String]
    let onToggleBan: () -> Void
    let onDeleteManaged: (() -> Void)?

    @State private var arrivalGlint = false
    @State private var showSuspensionPopover = false
    @State private var showContextPopover = false
    @State private var lockHover = false
    @State private var banSweepProgress: CGFloat = 0
    @State private var lockDrawProgress: CGFloat = 0
    @State private var shackleClosed: CGFloat = 0

    private func triggerBanAnimation(active: Bool) {
        let stagger = Double(tileIndex) * 0.03
        if active {
            banSweepProgress = 0; lockDrawProgress = 0; shackleClosed = 0
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.36).delay(stagger)) { banSweepProgress = 1 }
            withAnimation(.easeOut(duration: 0.34).delay(stagger + 0.06)) { lockDrawProgress = 1 }
            withAnimation(.spring(duration: 0.28, bounce: 0.40).delay(stagger + 0.22)) { shackleClosed = 1 }
        } else {
            withAnimation(.easeOut(duration: 0.20)) { banSweepProgress = 0; lockDrawProgress = 0; shackleClosed = 0 }
        }
    }

    var body: some View {
        let isBanned = ban != nil
        let tileButton = Button {
            if isBanned { showSuspensionPopover.toggle(); return }
            guard !disabled else { return }
            onLaunch()
        } label: {
            HStack(spacing: 5) {
                if isBanned {
                    SketchPadlock(color: theme.warmInk.opacity(0.86), size: 12.5, drawProgress: lockDrawProgress, shackleClosed: shackleClosed)
                        .rotationEffect(.degrees(lockHover ? -7 : 0))
                        .animation(.spring(duration: 0.28, bounce: 0.45), value: lockHover)
                }
                Text(route.name)
                    .font(FontPalette.sans(size: appearance == .liquid ? 14 : 13, medium: !isBanned))
                    .foregroundStyle(isBanned ? theme.warmInk : theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 3)
                if isBanned {
                    Text(L("已暂停", "Paused"))
                        .font(FontPalette.serif(size: 11, display: false, medium: true))
                        .foregroundStyle(Color(red: 0.72, green: 0.29, blue: 0.18))
                        .opacity(Double(shackleClosed))
                        .offset(x: (1 - shackleClosed) * 5)
                        .lineLimit(1)
                } else {
                    if !modelLabel.isEmpty {
                        HStack(spacing: 3) {
                            Text(modelLabel)
                                .font(FontPalette.serif(size: 12.5, display: false, medium: false))
                                .id(modelLabel)
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 5)).combined(with: .scale(scale: 0.94, anchor: .trailing)),
                                    removal: .opacity.combined(with: .offset(y: -5)).combined(with: .scale(scale: 0.96, anchor: .trailing))
                                ))
                            if shows1M {
                                Text("· 1M").font(FontPalette.mono(size: 11))
                                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                            }
                        }
                        .foregroundStyle(theme.secondaryText).lineLimit(1).clipped()
                        .animation(.spring(duration: 0.30, bounce: 0.16).delay(Double(tileIndex) * 0.024), value: modelLabel)
                    }
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.tertiaryText)
                }
            }
            .padding(.horizontal, 12).frame(height: appearance.routeHeight).frame(maxWidth: .infinity, alignment: .leading)
            .animation(.spring(duration: 0.22, bounce: 0.12), value: isBanned)
        }

        Group {
            if isBanned {
                tileButton
                    .buttonStyle(ButlerGlassActionStyle(routeTile: true, paused: banSweepProgress))
                    .elasticPull(limit: 10)
                    .onHover { lockHover = $0 }
                    .onAppear { triggerBanAnimation(active: true) }
                    .popover(isPresented: $showSuspensionPopover, arrowEdge: .bottom) {
                        if let ban { RouteSuspensionPopover(route: route, ban: ban) { showSuspensionPopover = false } }
                    }
            } else {
                tileButton
                    .buttonStyle(ButlerGlassActionStyle(routeTile: true, highlight: arrivalGlint))
                    .elasticPull(limit: 10)
                    .onChange(of: modelLabel) { _, _ in
                        let stagger = Double(tileIndex) * 0.024
                        withAnimation(.easeOut(duration: 0.14).delay(stagger)) { arrivalGlint = true }
                        withAnimation(.easeOut(duration: 0.32).delay(stagger + 0.11)) { arrivalGlint = false }
                    }
            }
        }
        .rightClickAction { showContextPopover.toggle() }
        .popover(isPresented: $showContextPopover, arrowEdge: .bottom) {
            RouteContextPopover(
                balance: owner.balances[route.id],
                onBalance: { owner.balanceRoute = route },
                route: route,
                ban: ban,
                recentDirectories: recentDirectories,
                onLaunch: onLaunch,
                onContinue: onContinue,
                onChooseFolder: onChooseFolder,
                onLaunchDirectory: onLaunchDirectory,
                onToggleBan: onToggleBan,
                onDeleteManaged: onDeleteManaged,
                dismiss: { showContextPopover = false }
            )
        }
        .help([ban.map { "\(route.host) · \($0.detail)" } ?? [route.host, modelLabel].filter { !$0.isEmpty }.joined(separator: " · "),
               route.checkSummary, owner.balanceHelp(route)].joined(separator: "\n"))
        .onChange(of: isBanned) { _, newValue in triggerBanAnimation(active: newValue) }
    }
}
