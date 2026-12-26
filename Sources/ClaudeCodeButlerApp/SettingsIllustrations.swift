import ImageIO
import SwiftUI
import ButlerCore
import ButlerDesignSystem

// Illustrations receive presentation values only. Never attach a live dashboard or launch action.
private let clay = ThemePalette.default.terracotta

private struct SettingsScene<Content: View>: View {
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            SettingsWallpaper()
            content()
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09), lineWidth: 0.5))
    }
}

struct LocationPreview: View {
    let mode: EntryLocation
    let icon: NSImage?
    let style: PanelAppearance
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hoveringMenu = false
    @State private var fromDock = false
    @State private var replay = 0
    @State private var expanded = true

    // The demo may change the point of origin, never the visible entries.
    private var dock: Bool { mode == .dock || (mode == .both && fromDock) }
    private func show(dock: Bool) {
        fromDock = dock
        expanded = true
        replay += 1
    }

    var body: some View {
        SettingsScene(height: 198) {
            VStack(spacing: 0) {
                menuBar
                Spacer()
                IllustratedDock(icon: icon, visible: mode.dockVisible, side: 36) {
                    show(dock: true)
                }
                .padding(.bottom, 10)
            }
            if expanded {
                CapsuleFace(title: L("Claude Code 管家", "Claude Code Butler"),
                            statusText: L("查看用量", "View usage"), hasUpdate: false,
                            edge: dock ? .bottom : .top, style: style, onOpen: {})
                    .frame(width: 326, height: 40)
                    .background(.regularMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.46), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.23), radius: 9, y: 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .id(replay)
                    .transition(.asymmetric(insertion: .scale(scale: 0.08, anchor: dock ? .bottom : UnitPoint(x: 0.69, y: 0))
                        .combined(with: .offset(y: dock ? 22 : -20)).combined(with: .opacity), removal: .identity))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dock ? .bottom : .topTrailing)
                    .padding(.top, 40).padding(.bottom, 79).padding(.trailing, dock ? 0 : 12)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                if reduced { expanded.toggle() } else { show(dock: dock) }
            } label: {
                Group {
                    if reduced {
                        Text(expanded ? L("收起", "Hide") : L("展开", "Show"))
                    } else {
                        Label(L("演示", "Play demo"), systemImage: "play.fill")
                    }
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).padding(12)
        }
        .animation(reduced ? nil : LiquidMotion.settle, value: replay)
        .onChange(of: mode) { show(dock: mode == .dock) }
        .onChange(of: reduced) { expanded = true }
    }

    private var menuBar: some View {
        HStack(spacing: 11) {
            Image(systemName: "apple.logo").accessibilityHidden(true)
            Spacer()
            if mode.menuVisible {
                Button { show(dock: false) } label: {
                    Image(systemName: "asterisk").bold()
                        .rotationEffect(.degrees(hoveringMenu && !reduced ? 30 : 0))
                        .frame(width: 21, height: 21)
                        .background(clay.opacity(expanded && !dock ? 0.36 : 0.12), in: Circle())
                        .overlay(Circle().strokeBorder(.primary.opacity(0.24), lineWidth: 0.6))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                        .animation(reduced ? nil : LiquidMotion.settle, value: hoveringMenu)
                }
                .buttonStyle(.plain)
                .onHover { hoveringMenu = $0 }
                .accessibilityLabel(L("演示从菜单栏打开", "Preview opening from the menu bar"))
                .help(L("从菜单栏打开快捷胶囊", "Open the capsule from the menu bar"))
            }
            Image(systemName: "wifi").accessibilityHidden(true)
            Image(systemName: "battery.75percent").accessibilityHidden(true)
            Text("9:41").font(.callout.weight(.medium)).accessibilityHidden(true)
        }
        .padding(.horizontal, 15).frame(height: 28).background(.regularMaterial)
    }
}

struct IconPreview: View {
    let id: String
    let icon: NSImage?
    let hovering: Bool
    let applied: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let name = SeasonalIcon.choices.first { $0.0 == id }?.1 ?? ""
        SettingsScene(height: 166) {
            VStack(spacing: 18) {
                Label(name, systemImage: applied ? "checkmark.circle.fill" : "eye")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(applied ? L("正在使用：\(name)", "Current icon: \(name)") : L("预览：\(name)", "Preview: \(name)"))
                IllustratedDock(icon: icon, lift: hovering && !reduced, side: 55)
            }
            .animation(reduced ? nil : LiquidMotion.settle, value: hovering)
            .animation(reduced ? nil : .easeOut(duration: 0.15), value: id)
        }
    }
}

private struct IllustratedDock: View {
    let icon: NSImage?
    var visible = true
    var lift = false
    let side: CGFloat
    var onPreview: (() -> Void)? = nil
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovering = false

    var body: some View {
        HStack(spacing: side * 0.23) {
            app(0)
            app(1)
            if visible {
                if let onPreview {
                    Button(action: onPreview) { butlerIcon }
                        .buttonStyle(.plain)
                        .onHover { hovering = $0 }
                        .accessibilityLabel(L("演示从程序坞打开", "Preview opening from the Dock"))
                        .help(L("从程序坞打开快捷胶囊", "Open the capsule from the Dock"))
                } else {
                    butlerIcon.accessibilityHidden(true)
                }
            }
            app(2)
            app(3)
        }
        .padding(side * 0.24)
        .background(opaque ? Color(nsColor: .windowBackgroundColor) : .white.opacity(0.46),
                    in: RoundedRectangle(cornerRadius: side * 0.45))
        .overlay(RoundedRectangle(cornerRadius: side * 0.45).strokeBorder(.white.opacity(0.55), lineWidth: 0.7))
    }

    private var butlerIcon: some View {
        let raised = lift || (hovering && !reduced)
        return Group {
            if let icon {
                Image(nsImage: icon).resizable().scaledToFit()
                    .frame(width: side * 1.31, height: side * 1.31)
                    .id(ObjectIdentifier(icon))
            } else {
                tile("asterisk", clay)
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(raised ? 1.2 : 1, anchor: .bottom)
        .offset(y: raised ? -side * 0.06 : 0)
        .shadow(color: .black.opacity(0.22), radius: side * 0.07, y: 1)
        .animation(reduced ? nil : LiquidMotion.settle, value: hovering)
        .contentShape(Rectangle())
    }

    private static let systemIcons = [
        "/System/Library/CoreServices/Finder.app", "/System/Applications/Utilities/Terminal.app",
        "/System/Applications/Messages.app", "/System/Applications/System Settings.app"
    ].map { NSWorkspace.shared.icon(forFile: $0) }

    private func app(_ index: Int) -> some View {
        Image(nsImage: Self.systemIcons[index]).resizable().scaledToFit()
            .frame(width: side * 1.28, height: side * 1.28)
            .frame(width: side, height: side).accessibilityHidden(true)
    }

    private func tile(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: side * 0.56, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: side, height: side).accessibilityHidden(true)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: side * 0.25))
    }
}

enum PanelIllustration: Equatable {
    case quota(QuotaDisplay, Bool)
    case activity(Bool)
    case models(Bool)
}

struct PreferenceSample: View {
    let illustration: PanelIllustration
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        sample
            .frame(width: 144, height: 60)
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.1), lineWidth: 0.7))
            .animation(reduced ? nil : .easeInOut(duration: 0.22), value: illustration)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var sample: some View {
        switch illustration {
        case let .quota(mode, visible):
            if visible {
                let values = SubscriptionPreview.Scenario.normal.percentages
                VStack(spacing: 8) {
                    meter("5h", mode.value(used: values.0))
                    meter("7d", mode.value(used: values.1))
                }
            } else {
                Label(L("已隐藏", "Hidden"), systemImage: "eye.slash")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case let .activity(calendar):
            if calendar {
                HStack(spacing: 3) {
                    ForEach(0..<ActivityGrid.columns, id: \.self) { x in
                        VStack(spacing: 2) {
                            ForEach(0..<ActivityGrid.rows, id: \.self) { y in
                                let level = (x * x + 7 * y + x * y) % 5
                                RoundedRectangle(cornerRadius: 1.4)
                                    .fill(clay.opacity(0.14 + Double(level) * 0.21))
                                    .frame(width: 12, height: 5)
                            }
                        }
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array([9,18,13,24,16,30,21,11,18,32,23,14,19].enumerated()), id: \.offset) { _, height in
                        RoundedRectangle(cornerRadius: 1.5).fill(clay)
                            .frame(width: 6, height: CGFloat(height) * 1.25)
                    }
                }
            }
        case let .models(modern):
            VStack(alignment: .leading, spacing: 2) {
                ForEach(modern ? ["Fable", "Opus", "Sonnet"] : ["Opus", "Sonnet", "Fable"], id: \.self) { name in
                    HStack(spacing: 6) {
                        Text(name)
                        if modern && name != "Sonnet" {
                            Text(name == "Fable" ? L("旗舰", "Flagship") : "Pro")
                                .font(.system(size: 9)).padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.2), in: Capsule())
                        }
                        Spacer()
                        if name == "Opus" { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .frame(width: 114, height: 15)
                }
            }.font(.system(size: 10.5, weight: .medium))
        }
    }

    private func meter(_ label: String, _ percent: Int) -> some View {
        HStack(spacing: 5) {
            Text(label)
            Capsule().fill(.primary.opacity(0.12)).frame(width: 68, height: 6)
                .overlay(alignment: .leading) {
                    Capsule().fill(clay).frame(width: 68 * CGFloat(percent) / 100)
                }
            Text("\(percent)%").frame(width: 29, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
    }
}

struct SessionPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible = false
    @State private var replay = 0
    @State private var step = 3

    var body: some View {
        SettingsScene(height: 174) {
            HStack(spacing: 16) {
                VStack(spacing: 11) {
                    Label(L("示例线路", "Sample route"), systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.callout.weight(.semibold))
                    Text(L("启动", "Start"))
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 22).padding(.vertical, 5)
                        .foregroundStyle(.white).background(Color.blue, in: Capsule())
                        .scaleEffect(step == 1 ? 0.9 : 1)
                }
                .frame(width: 145, height: 90)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
                .onTapGesture { if !reduced { replay += 1 } }
                .help(L("启动演示不会打开终端", "This demo does not open Terminal"))
                Image(systemName: "arrow.right").font(.title3.bold()).foregroundStyle(.white)
                    .shadow(radius: 3).opacity(step < 2 ? 0.4 : 1)
                terminal
                    .opacity(step < 2 ? 0.65 : 1)
                    .scaleEffect(step < 2 ? 0.92 : 1, anchor: .leading)
            }
            .shadow(color: .black.opacity(0.2), radius: 9, y: 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("演示：点击线路旁的启动按钮，在终端打开 Claude Code。",
                                  "Demo: Start a route to open Claude Code in Terminal."))
        }
        .overlay(alignment: .bottomTrailing) {
            if !reduced {
                Button { replay += 1 } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 28, height: 28)
                        .background(.regularMaterial, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).padding(10)
                .accessibilityLabel(L("重播启动演示", "Replay launch demo"))
                .help(L("重播演示，不会启动终端", "Replay without opening Terminal"))
            }
        }
        .onScrollVisibilityChange(threshold: 0.5) { visible = $0 }
        .task(id: visible && !reduced ? replay : nil) {
            guard visible, !reduced else { step = 3; return }
            step = 0
            for (index, delay) in [550, 180, 650].enumerated() {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                withAnimation(.easeOut(duration: 0.17)) { step = index + 1 }
            }
        }
    }

    private var terminal: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                ForEach([Color.red, .yellow, .green], id: \.self) { color in
                    Circle().fill(color).frame(width: 9, height: 9)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay { Text("Terminal").font(.caption).foregroundStyle(.white.opacity(0.85)) }
            Divider().overlay(.white.opacity(0.16))
            HStack(spacing: 7) {
                Text("❯").foregroundStyle(clay)
                Text(step >= 2 ? "claude" : "")
                if step < 3 { Rectangle().fill(clay).frame(width: 7, height: 14) }
            }
            if step == 3 {
                HStack(spacing: 7) {
                    Image(systemName: "asterisk").foregroundStyle(clay)
                    Text("Claude Code")
                }
            }
        }
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .foregroundStyle(.white)
        .padding(14).frame(width: 230, height: 113, alignment: .topLeading)
        .background(Color(white: 0.105), in: RoundedRectangle(cornerRadius: 13))
    }
}

struct BalanceNoticePreview: View {
    let route: String
    let limit: String?
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            if let image = SeasonalIcon.image(icon) {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 34, height: 34)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(L("线路余额提醒", "Low route balance")).font(.callout.weight(.semibold))
                    Spacer()
                    Text(L("预览", "Preview")).font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    Text(route).truncationMode(.middle)
                    if let limit { Text("· " + limit).layoutPriority(1) }
                }.font(.caption).lineLimit(1)
            }
        }
        .padding(10)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct SettingsWallpaper: View {
    private static let wallpaper: CGImage? = {
        let url = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Sonoma.heic")
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1440
        ] as CFDictionary)
    }()

    var body: some View {
        GeometryReader { area in
            if let wallpaper = Self.wallpaper {
                Image(decorative: wallpaper, scale: 1).resizable().scaledToFill()
                    .frame(width: area.size.width, height: area.size.height)
            } else { StudioLandscape() }
        }
        .clipped()
    }
}
