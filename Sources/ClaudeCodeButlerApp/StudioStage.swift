import SwiftUI
import ButlerCore
import ButlerDesignSystem

private enum StudioBackground: CaseIterable {
    case landscape, light, dark

    var title: String {
        switch self {
        case .landscape: L("墙纸", "Wallpaper")
        case .light: L("浅色", "Light")
        case .dark: L("深色", "Dark")
        }
    }
}

/// Controls in the stage affect the sample only. The inspector owns the draft.
struct StudioStage: View {
    let session: StudioSession
    @Binding var scene: StudioScene
    @Binding var enlarged: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var backdrop: StudioBackground = .landscape
    @State private var height: CGFloat = 520
    @State private var detailSize = CGSize(width: 542, height: 460)

    private var tone: ColorScheme {
        backdrop == .landscape ? scheme : backdrop == .light ? .light : .dark
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                if scene == .dashboard {
                    Picker(L("预览客户端", "Preview client"), selection: Binding(
                        get: { session.model.desktopSelected }, set: { session.model.preferences.useDesktop = $0 })) {
                        Text(L("终端", "Terminal")).tag(false)
                        Text(L("桌面", "Desktop")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                } else {
                    Text(localizedTitle(scene.rawValue)).font(.callout.weight(.medium)).lineLimit(1)
                }
                Spacer(minLength: 0)
                if enlarged {
                    Button(L("恢复大小", "Restore Size")) { enlarged = false }
                } else {
                    previewOptions
                }
            }
            .frame(height: 28)
            GeometryReader { area in
                let width = max(1, area.size.width - 24)
                let available = max(1, area.size.height - 24)
                ZStack {
                    if backdrop == .landscape {
                        SettingsWallpaper()
                    } else {
                        LinearGradient(colors: backdrop == .light ? [.white, Color(white: 0.81)] : [Color(white: 0.23), .black],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    if scene == .dashboard {
                        StudioPanel(session: session, style: session.style, scheme: tone, height: $height)
                            .id("\(session.style.rawValue)-\(session.model.desktopSelected)-\(tone)")
                            .frame(width: DashboardMetrics.width, height: height)
                            .shadow(color: .black.opacity(0.22), radius: 16, y: 7)
                            .scaleEffect(min(1, width / DashboardMetrics.width, available / max(height, 1)))
                    } else {
                        StudioDetail(session: session, scene: scene)
                            .panelTheme(session.style, system: tone)
                            .environment(\.controlActiveState, .key)
                            .environment(\.previewDesktopHome, session.home)
                            .fixedSize()
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { detailSize = $0 }
                            .shadow(color: .black.opacity(0.2), radius: 14, y: 5)
                            .scaleEffect(min(1, width / max(detailSize.width, 1), available / max(detailSize.height, 1)))
                    }
                }
                .frame(width: area.size.width, height: area.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("预览", "Preview") + " · " + session.title + " · " + localizedTitle(scene.rawValue))
            }
        }
    }
    private var previewOptions: some View {
        Menu {
            Button(L("放大预览", "Enlarge Preview")) { enlarged = true }
            if session.package == nil {
                Section(L("预览场景", "Scene")) {
                    Picker(L("预览场景", "Scene"), selection: $scene) {
                        ForEach(StudioScene.allCases, id: \.self) { item in
                            Text(localizedTitle(item.rawValue)).tag(item)
                        }
                    }.pickerStyle(.inline).labelsHidden()
                }
            }
            Section(L("背景", "Background")) {
                Picker(L("背景", "Background"), selection: $backdrop) {
                    ForEach(StudioBackground.allCases, id: \.self) { bg in Text(bg.title).tag(bg) }
                }.pickerStyle(.inline).labelsHidden()
            }
        } label: { Text(L("预览选项", "Preview Options")) }
        .fixedSize()
    }
}
