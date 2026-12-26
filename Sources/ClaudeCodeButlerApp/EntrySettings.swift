import ButlerCore
import SwiftUI
import ButlerDesignSystem

struct EntrySettings: View {
    let model: ButlerViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var location: EntryLocation
    @State private var icon: String
    @State private var failed = false
    @State private var hoveredIcon: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme
    private var style: PanelAppearance { model.preferences.panelAppearance }
    private var palette: DetailPalette { DetailPalette(style, systemScheme) }

    init(model: ButlerViewModel) {
        self.model = model
        _location = State(initialValue: model.preferences.entryLocation)
        _icon = State(initialValue: model.preferences.iconChoice)
    }

    var body: some View {
        let scheme: ColorScheme = style == .classic ? .dark : palette.scheme
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("显示位置", "App location")).font(.headline).fixedSize()
                Spacer()
                Group {
                    if style.usesMacControls {
                        SlidingGlassTrack(theme: ThemePalette(appearance: style), selection: $location,
                            items: EntryLocation.allCases.map { (value: $0, label: $0.title) })
                            .accessibilityLabel(L("显示位置", "App Location"))
                    } else {
                        Picker(L("显示位置", "App Location"), selection: $location) {
                            ForEach(EntryLocation.allCases, id: \.self) { location in
                                Text(location.title).tag(location)
                            }
                        }.pickerStyle(.segmented).labelsHidden()
                    }
                }
                .fixedSize()
                .help(location == .menu ? L("材质工坊打开时，图标会暂时出现在程序坞", "The Dock icon appears while Theme Studio is open") :
                      L("右键程序坞图标可打开材质工坊", "Right-click the Dock icon for Theme Studio"))
            }
            Divider()
            Text(L("应用图标", "App icon")).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 10) {
                ForEach(SeasonalIcon.choices, id: \.0) { id, title in
                    Button { icon = id } label: {
                        VStack(spacing: 4) {
                            if let image = SeasonalIcon.image(id) {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: 54, height: 54)
                            } else {
                                Image(systemName: "app").frame(width: 54, height: 54)
                            }
                            Text(title).font(.callout).lineLimit(2).minimumScaleFactor(0.8)
                                .multilineTextAlignment(.center).frame(height: AppLanguage.shared.english ? 30 : 17, alignment: .top)
                        }.padding(6).frame(maxWidth: .infinity)
                            .background(palette.accent.opacity(id == icon ? 0.15 : hoveredIcon == id ? 0.07 : 0), in: RoundedRectangle(cornerRadius: palette.radius))
                            .overlay(alignment: .topTrailing) {
                                if id == icon { Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent) }
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hoveredIcon = id }
                        else if hoveredIcon == id { hoveredIcon = nil }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hoveredIcon == id)
                    .help(title)
                    .accessibilityAddTraits(id == icon ? .isSelected : [])
                }
            }
            HStack {
                if failed { Text(L("设置未保存，请检查写入权限。", "Could not save settings. Check write permissions.")).foregroundStyle(.red) }
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存", "Save")) {
                    do {
                        try model.applyEntry(location: location, icon: icon)
                        dismiss()
                    } catch { failed = true }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 528).fixedSize(horizontal: false, vertical: true)
        .background(palette.canvas)
        .tint(palette.accent)
        .environment(\.colorScheme, scheme)
        .preferredColorScheme(scheme)
        .environment(\.panelAppearance, style)
        .environment(\.panelPalette, ThemePalette(appearance: style))
    }
}
