import SwiftUI
import ButlerCore
import ButlerDesignSystem

private extension PanelAppearance {
    var sample: [Color] {
        switch self {
        case .liquid: [.orange, .brown, .black]
        case .classic: [.gray, .black]
        case .aqua: [.white, .blue, .cyan]
        case .platinum: [.white, .gray, .white]
        case .paper: [.brown, .yellow.opacity(0.4), .white]
        case .graphite: [.black, .gray, .black]
        case .sequoia: [.mint, .indigo]
        }
    }

    var caption: String {
        switch self {
        case .liquid: L("通透折射与暖橙色高光", "Clear glass with amber highlights")
        case .classic: L("紧凑排列与深色衬底", "Compact layout on black")
        case .aqua: L("银色底板与水晶按钮", "Silver panels and crystal buttons")
        case .platinum: L("灰阶浮雕与双线边框", "Embossed grayscale with double borders")
        case .paper: L("皮革装订与横线纸", "Leather binding and lined paper")
        case .graphite: L("机械按键与荧光读数", "Mechanical keys and glowing displays")
        case .sequoia: L("系统磨砂与原生控件", "Native controls and frosted glass")
        }
    }
}

struct StudioLibrary: View {
    let owner: ButlerViewModel
    @Bindable var session: StudioSession
    @Binding var scene: StudioScene
    let customize: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Picker(L("材质库", "Library"), selection: Binding(
                get: { session.collection },
                set: { group in scene = .dashboard; session.browse(group, owner: owner) }
            )) {
                ForEach(StudioSession.Collection.allCases, id: \.self) { group in
                    Text(group.title).tag(group)
                }
            }
            .pickerStyle(.segmented).labelsHidden().frame(height: 28)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        switch session.collection {
                        case .builtIn:
                            presets
                        case .featured:
                            ForEach(ThemePackage.examples, id: \.name) { item in
                                if item != ThemePackage.examples.first { Divider().padding(.leading, 54) }
                                let entry = session.featured(item, owner: owner)
                                theme(entry.package, selected: session.package == entry.package, applied: entry.id != nil && entry.id == owner.preferences.activeThemeID) {
                                    scene = .dashboard
                                    session.previewFeatured(item, owner: owner)
                                }
                            }
                        case .saved:
                            if owner.preferences.themes.isEmpty {
                                VStack(spacing: 9) {
                                    Image(systemName: "paintpalette").font(.largeTitle).foregroundStyle(.secondary)
                                    Text(L("还没有保存的材质", "No saved themes")).font(.headline)
                                    Text(L("选一款内置材质，点「自定义」后保存，或从文件导入。",
                                           "Customize a built-in theme and save it here, or import a file."))
                                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }.multilineTextAlignment(.center).padding(.horizontal, 8).padding(.top, 32)
                            }
                            ForEach(owner.preferences.themes) { item in
                                if item.id != owner.preferences.themes.first?.id { Divider().padding(.leading, 54) }
                                theme(item.package, selected: item.id == session.selectedID, applied: item.id == owner.preferences.activeThemeID) {
                                    scene = .dashboard
                                    session.select(item.package.base, package: item.package, id: item.id)
                                }
                            }
                        }
                    }
                    .background(.primary.opacity(session.collection == .saved && owner.preferences.themes.isEmpty ? 0 : 0.035),
                                in: RoundedRectangle(cornerRadius: 12))
                    .padding(1)
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
                .onChange(of: session.title, initial: true) { _, title in
                    proxy.scrollTo(title)
                }
            }
            .id(session.collection)
        }
    }

    private var presets: some View {
        ForEach(Array(PanelAppearance.allCases.enumerated()), id: \.element) { index, item in
            if index != 0 { Divider().padding(.leading, 54) }
            let selected = session.package == nil && session.style == item
            let applied = owner.preferences.activeTheme == nil && owner.preferences.panelAppearance == item
            row(item.title, caption: item.caption, selected: selected, applied: applied,
                shortcut: KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)) {
                StudioSwatch(style: item, colors: item.sample)
            } action: {
                session.select(item)
            }
            .help("\(item.title) · \(item.caption)  ⌘\(index + 1)")
        }
    }

    private func theme(_ item: ThemePackage, selected: Bool, applied: Bool, action: @escaping () -> Void) -> some View {
        let caption = item.base.title + (item.author.isEmpty ? "" : " · " + item.author)
        return row(item.name, caption: caption, selected: selected, applied: applied) {
            if item.arrangement.native {
                StudioSwatch(style: item.base, colors: item.base.sample)
            } else {
                RoundedRectangle(cornerRadius: 8).fill(ThemePackage.color(item.tint).gradient)
                    .frame(width: 34, height: 34)
                    .overlay {
                        VStack(alignment: .leading, spacing: 3) {
                            Capsule().frame(width: 13, height: 4)
                            Capsule().frame(width: 20, height: 3).opacity(0.78)
                            Capsule().frame(width: 16, height: 3).opacity(0.6)
                        }.foregroundStyle(ThemePackage.color(item.accent))
                    }
            }
        } action: { action() }
        .help(item.name + " · " + caption)
    }

    private func row<Icon: View>(_ title: String, caption: String, selected: Bool, applied: Bool,
                                 shortcut: KeyboardShortcut? = nil, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            Button(action: action) {
                HStack(spacing: 9) {
                    icon().accessibilityHidden(true)
                        .overlay(alignment: .bottomTrailing) {
                            if applied {
                                Image(systemName: "checkmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, Color.accentColor)
                                    .background(.background, in: Circle())
                                    .offset(x: 4, y: 3)
                                    .accessibilityLabel(L("正在使用", "Active"))
                            }
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.body.weight(selected ? .semibold : .medium)).lineLimit(1)
                            .minimumScaleFactor(0.9).truncationMode(.middle)
                        Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(shortcut)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if selected {
                Button(session.selectedID == nil ? L("自定义", "Customize") : L("编辑", "Edit"), action: customize)
                    .controlSize(.small).fixedSize().padding(.trailing, 8)
            }
        }
        .containerRelativeFrame(.vertical) { height, _ in
            // Keep all built-ins visible at the minimum window height, allowing for dividers.
            let count = CGFloat(PanelAppearance.allCases.count)
            return min(58, max(52, floor((height - 2) / count) - 1))
        }
        .background(selected ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.2)
            .allowsHitTesting(false))
        .id(title)
    }
}
