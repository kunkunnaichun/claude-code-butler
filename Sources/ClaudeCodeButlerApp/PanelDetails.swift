import ButlerCore
import SwiftUI
import ButlerDesignSystem

/// Opaque surfaces for popovers and sheets. The original glass panel uses
/// light stationery in its popovers even when the surrounding panel is dark.
struct DetailPalette {
    let style: PanelAppearance
    let scheme: ColorScheme

    init(_ style: PanelAppearance, _ system: ColorScheme) {
        self.style = style
        scheme = !style.usesMacControls ? .light : style.scheme(system: system)
    }

    var ink: Color { style == .paper ? ThemePalette(appearance: style).primaryText : .primary }
    var accent: Color {
        switch style {
        case .classic: .orange
        case .liquid: Color(red: 0.141, green: 0.388, blue: 0.851)
        case .paper: Color(red: 0.55, green: 0.24, blue: 0.09)
        default: ThemePalette(appearance: style).terracotta
        }
    }
    var canvas: Color {
        switch style {
        case .classic: Color(white: 0.085)
        case .graphite: Color(red: 0.16, green: 0.17, blue: 0.20)
        case .platinum: Color(white: 0.80)
        case .aqua: Color(white: 0.86)
        case .paper: Color(red: 0.92, green: 0.86, blue: 0.74)
        case .sequoia: Color(nsColor: .windowBackgroundColor)
        case .liquid: Color(red: 0.933, green: 0.918, blue: 0.882)
        }
    }
    var card: Color {
        switch style {
        case .classic: Color(white: 0.16)
        case .graphite: Color(red: 0.075, green: 0.085, blue: 0.105)
        case .platinum: Color(white: 0.89)
        case .aqua: Color(white: 0.97)
        case .paper: Color(red: 0.995, green: 0.98, blue: 0.92)
        case .sequoia: Color(nsColor: .controlBackgroundColor)
        case .liquid: Color(red: 0.969, green: 0.961, blue: 0.941)
        }
    }
    var radius: CGFloat {
        switch style {
        case .platinum, .graphite: 2
        case .paper, .aqua: 6
        default: 13
        }
    }
    var danger: Color {
        scheme == .dark ? Color(red: 1, green: 0.51, blue: 0.47) : Color(red: 0.68, green: 0.10, blue: 0.09)
    }
    var warning: Color {
        scheme == .dark ? Color(red: 1, green: 0.74, blue: 0.32) : Color(red: 0.56, green: 0.28, blue: 0.02)
    }
    var inverse: Color { scheme == .dark ? .black : .white }
}

extension View {
    /// Apply at presentation boundaries as well as the main panel. Sheets
    /// presented outside its environment chain otherwise use the default style.
    func panelTheme(_ style: PanelAppearance, system: ColorScheme) -> some View {
        environment(\.panelAppearance, style)
            .environment(\.panelPalette, ThemePalette(appearance: style))
            .environment(\.colorScheme, style.scheme(system: system))
    }

    func panelSurface<S: Shape>(_ glass: Glass, in shape: S, control: Bool = false) -> some View {
        modifier(PanelSurface(glass: glass, shape: shape, control: control))
    }
}

private struct PanelSurface<S: Shape>: ViewModifier {
    @Environment(\.panelAppearance) private var style
    let glass: Glass
    let shape: S
    let control: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if !style.usesMacControls {
            content.glassEffect(glass, in: shape)
        } else if style.usesMacControls && control {
            content.background { MacControlFace().allowsHitTesting(false) }
        } else {
            content.background { PanelInset() }
        }
    }
}

struct PanelInset: View {
    @Environment(\.panelAppearance) private var style
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette = DetailPalette(style, scheme)
        let shape = RoundedRectangle(cornerRadius: palette.radius)
        if style.usesMacControls {
            shape.fill(palette.card)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.7))
                .overlay {
                    if style == .platinum || style == .graphite {
                        shape.inset(by: 1).strokeBorder(.white.opacity(0.36), lineWidth: 1)
                    }
                }
                .allowsHitTesting(false)
        } else {
            shape.fill(Color(white: 0.16)).allowsHitTesting(false)
        }
    }
}

struct PanelToggle: View {
    let title: String
    @Binding var isOn: Bool
    var legacyTint: Color? = nil
    @Environment(\.panelAppearance) private var style
    @Environment(\.panelPalette) private var theme

    var body: some View {
        Group {
            switch style {
            case .paper, .platinum, .graphite, .aqua:
                Button { isOn.toggle() } label: {
                    Image(systemName: isOn ? "checkmark" : "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isOn && style == .aqua ? Color.white :
                            (isOn ? theme.terracotta : theme.tertiaryText))
                        .frame(width: 26, height: 21)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ButlerGlassActionStyle(highlight: isOn))
                .accessibilityAddTraits(.isToggle)
                .accessibilityValue(isOn ? L("已开启", "On") : L("已关闭", "Off"))
            default:
                if let legacyTint, !style.usesMacControls {
                    KraftToggle(isOn: $isOn, activeColor: legacyTint)
                } else {
                    Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
            }
        }
        .accessibilityLabel(title)
    }
}
