import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI

struct ThemeInspector: View {
    @Binding var package: ThemePackage
    @Binding var section: StudioSession.Inspector
    let desktop: Bool
    let quotaEnabled: Bool

    var body: some View {
        VStack(spacing: 12) {
            Picker(L("编辑内容", "Inspector"), selection: $section) {
                ForEach(StudioSession.Inspector.allCases, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented).labelsHidden().frame(height: 28)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch section {
                    case .layout:
                        LayoutInspector(layout: $package.arrangement, desktop: desktop, quotaEnabled: quotaEnabled)
                    case .material:
                        material
                    case .info:
                        information
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4).padding(.vertical, 5)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .id(section)
        }
    }

    @ViewBuilder private var information: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("材质名称", "Theme name")).font(.headline)
            TextField(L("名称", "Name"), text: $package.name).labelsHidden()
            Text(L("作者（选填）", "Author (optional)")).font(.headline).padding(.top, 6)
            TextField(L("作者", "Author"), text: $package.author).labelsHidden()
            Text(L("名称和作者各限 48 个字符。", "Up to 48 characters per field."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var material: some View {
        Picker(L("基础材质", "Base theme"), selection: $package.base) {
            ForEach(PanelAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Divider()
        Toggle(L("自定义配色与纹理", "Custom colors & texture"), isOn: Binding(
            get: { !package.arrangement.native }, set: { package.arrangement.native = !$0 }
        )).toggleStyle(.switch).controlSize(.small)
        if package.arrangement.native {
            Text(L("目前沿用基础材质。打开上方开关可调整颜色、纹理和圆角。",
                   "Using the original finish. Turn this on to adjust colors, texture and corners."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(spacing: 12) {
                HStack {
                    ColorPicker(L("底色", "Tint"), selection: color($package.tint), supportsOpacity: false)
                    Spacer()
                    ColorPicker(L("强调色", "Accent"), selection: color($package.accent), supportsOpacity: false)
                }
                Picker(L("纹理", "Texture"), selection: $package.texture) {
                    Text(L("素面", "Plain")).tag(MaterialFinish.Texture.plain)
                    Text(L("亚麻", "Linen")).tag(MaterialFinish.Texture.linen)
                    Text(L("点阵", "Dots")).tag(MaterialFinish.Texture.dots)
                    Text(L("条纹", "Stripes")).tag(MaterialFinish.Texture.stripes)
                }
            }
            Divider()
            slider(L("底色浓度", "Tint strength"), $package.strength, 80, "%")
            slider(L("圆角", "Corner radius"), $package.radius, 24, " pt")
            slider(L("描边强度", "Border strength"), $package.border, 100, "%")
        }
    }

    private func color(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { ThemePackage.color(hex.wrappedValue) }, set: { value in
            guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
            let rgb = [c.redComponent, c.greenComponent, c.blueComponent]
            hex.wrappedValue = "#" + rgb.map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
        })
    }

    private func slider(_ title: String, _ value: Binding<Int>, _ max: Double, _ unit: String) -> some View {
        VStack(spacing: 2) {
            HStack { Text(title); Spacer(); Text(String(value.wrappedValue) + unit).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: 0...max).accessibilityLabel(title)
        }
    }
}

struct ThemePromptSheet: View {
    let seed: ThemePackage
    let preview: (ThemePackage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var idea = ""
    @State private var result = ""
    @State private var copied = false
    @State private var issue = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L("AI 创作", "Design with AI"), systemImage: "sparkles").font(.title2)
            TextField(L("例如，雨夜里透着暖光的磨砂玻璃", "Warm frosted glass on a rainy night"), text: $idea)
                .onChange(of: idea) { copied = false }
            HStack {
                Text(L("复制到你常用的 AI，带回 JSON。", "Send the prompt to your AI and bring back JSON.")).foregroundStyle(.secondary)
                Spacer()
                Button(copied ? L("已复制", "Copied") : L("复制提示词", "Copy prompt")) {
                    do {
                        let json = String(decoding: try seed.encoded(), as: UTF8.self)
                        let prompt = """
                        Design a Butler theme. Return only a single JSON object with the same keys as this example:
                        \(json)
                        Keep schemaVersion unchanged. New name (1–48 characters), author may be empty (max 48). No paths, URLs or code.
                        base: liquid/classic/aqua/platinum/paper/graphite/sequoia. tint and accent: #RRGGBB.
                        Integers: strength 0–80, radius 0–24, border 0–100. texture: plain/linen/dots/stripes.
                        For version 2 only: layout.terminal = unique cards from routes/quota/usage/models/sessions, at least one non-quota card.
                        layout.desktop = unique cards from routes/controls/quota including controls. gap = integer 4–16.
                        paired = boolean for adjacent models and sessions. native = false for custom colors, true to keep original material.
                        Brief: \(idea)
                        """
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(prompt, forType: .string)
                        issue = ""
                    } catch { issue = error.localizedDescription }
                }
            }
            TextEditor(text: $result).font(.system(.body, design: .monospaced)).padding(6)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            HStack {
                Button(L("粘贴结果", "Paste JSON")) { result = NSPasteboard.general.string(forType: .string) ?? "" }
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("预览", "Preview")) {
                    do {
                        var json = result.trimmingCharacters(in: .whitespacesAndNewlines)
                        if json.hasPrefix("```"), json.hasSuffix("```"), let line = json.firstIndex(of: "\n") {
                            json = String(json[line...].dropLast(3))
                        }
                        let theme = try ThemePackage.decode(Data(json.utf8))
                        dismiss()
                        preview(theme)
                    } catch { issue = error.localizedDescription }
                }.buttonStyle(.borderedProminent).disabled(result.isEmpty)
            }
        }.padding(22).frame(width: 510, height: 420)
    }
}
