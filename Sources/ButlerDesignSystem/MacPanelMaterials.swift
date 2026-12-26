import AppKit
import AquaForge
import SwiftUI

// Based on Stats' PopupWindow (MIT; see ThirdPartyNotices.txt).
private struct PopupMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let foreground = NSVisualEffectView()
        foreground.material = .titlebar
        foreground.blendingMode = .behindWindow
        foreground.state = .active
        foreground.wantsLayer = true
        return foreground
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

public struct MacPanelBackdrop: View {
    @Environment(\.panelAppearance) private var style
    @Environment(\.accessibilityReduceTransparency) private var opaque
    public init() {}

    public var body: some View {
        ZStack {
            if style == .paper {
                Stationery.leather
                RoundedRectangle(cornerRadius: 25).inset(by: 7)
                    .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            } else if style == .platinum {
                Color(white: 0.80)
                VStack(spacing: 2) {
                    ForEach(0..<6, id: \.self) { _ in
                        Color(white: 119/255).frame(height: 1).shadow(color: .white, radius: 0, y: 1)
                    }
                }.padding(.leading, 198).padding(.trailing, 140).padding(.top, 17)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else if style == .graphite {
                LinearGradient(colors: [Color(white: 0.32), Color(red: 0.17, green: 0.18, blue: 0.25),
                                        Color(white: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    // Stable grain avoids shimmering as the panel moves.
                    for row in 0..<Int(size.height) {
                        let shade = (row * 37 % 97) < 49 ? Color.black : Color.white
                        let alpha = 0.012 + Double(row * 17 % 13) * 0.003
                        context.fill(Path(CGRect(x: 0, y: CGFloat(row), width: size.width, height: 0.6)),
                                     with: .color(shade.opacity(alpha)))
                    }
                }
            } else if style == .aqua {
                LinearGradient(colors: [Color(white: 0.92), Color(white: 0.73), Color(white: 0.86)],
                               startPoint: .top, endPoint: .bottom)
                Canvas { context, size in
                    for row in stride(from: 0.0, to: size.height, by: 3) {
                        context.fill(Path(CGRect(x: 0, y: row, width: size.width, height: 1)),
                                     with: .color(.white.opacity(0.20)))
                    }
                }
            } else {
                if !opaque { PopupMaterial() }
                Color(nsColor: .windowBackgroundColor).opacity(opaque ? 1 : 0.78)
            }
        }
        .allowsHitTesting(false)
    }
}

public struct MacControlFace: View {
    let selected: Bool
    let pressed: Bool
    @Environment(\.panelAppearance) private var style
    @Environment(\.colorScheme) private var scheme

    public init(selected: Bool = false, pressed: Bool = false) {
        self.selected = selected
        self.pressed = pressed
    }

    public var body: some View {
        if style == .platinum || style == .graphite {
            let metal = style == .graphite
            let down = pressed || selected
            let fill = metal ? Color(white: down ? 0.17 : 0.28) : Color(white: down ? 184/255 : 221/255)
            fill.overlay(Bezel(metal: metal, recessed: down))
                .overlay(Rectangle().strokeBorder(selected && metal ? Color.green : .black, lineWidth: selected ? 1.4 : 0.55))
        } else if style == .paper {
            RoundedRectangle(cornerRadius: 4)
                .fill(selected || pressed ? Color(red: 1, green: 0.85, blue: 0.49) : Color(note: Stationery.sheet.base))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color(note: Stationery.sheet.edge)).frame(height: 1)
                }
                .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
        } else if style == .aqua {
            Aqua.SegmentGlyph(position: .only, isSelected: selected, isPressed: pressed)
        } else {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            shape.fill(selected ? Color.accentColor.opacity(0.22) :
                Color.white.opacity(scheme == .light ? 0.94 : 0.13))
                .overlay(shape.fill(.primary.opacity(pressed ? 0.12 : 0)))
                .overlay(shape.strokeBorder(selected ? Color.accentColor : .primary.opacity(0.15),
                                            lineWidth: selected ? 1.5 : 0.5))
                .shadow(color: .black.opacity(0.09), radius: 1, y: 1)
        }
    }
}

private struct PanelPaletteKey: EnvironmentKey {
    static let defaultValue = ThemePalette.default
}

public extension EnvironmentValues {
    var panelPalette: ThemePalette {
        get { self[PanelPaletteKey.self] }
        set { self[PanelPaletteKey.self] = newValue }
    }
}
