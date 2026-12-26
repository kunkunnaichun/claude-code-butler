import SwiftUI

// Source revisions and licenses for all ports are in ThirdPartyNotices.txt.
extension Color {
    init(note: StickyColor) {
        self.init(.sRGB, red: note.red, green: note.green, blue: note.blue, opacity: note.alpha)
    }
}

enum Stationery {
    // Pizzinu's Bianco carta and Seppia.
    static let sheet = NotePalette.make(base: StickyColor(hex: "#FBFAF4")!, mode: .realistic,
                                        ink: StickyColor(hex: "#4E3219")!)
    static let leather = Color(red: 0.31, green: 0.18, blue: 0.115)
}

struct RuledPaper: View {
    var body: some View {
        let sheet = Stationery.sheet
        let shape = RoundedRectangle(cornerRadius: 4)
        shape.fill(LinearGradient(colors: [Color(note: sheet.surfaceTop), Color(note: sheet.surfaceBottom)],
                                  startPoint: .top, endPoint: .bottom))
            .overlay {
                Canvas { context, size in
                    for y in stride(from: 12.0, to: size.height, by: 21) {
                        context.fill(Path(CGRect(x: 1, y: y, width: size.width - 2, height: 0.6)),
                                     with: .color(.blue.opacity(0.14)))
                    }
                    context.fill(Path(CGRect(x: 8, y: 0, width: 0.8, height: size.height)),
                                 with: .color(.red.opacity(0.33)))
                }
            }
            .overlay(shape.strokeBorder(Color(note: sheet.edge), lineWidth: 0.7))
            .shadow(color: Color(note: sheet.shadow), radius: 1, y: 2)
    }
}

// SwiftUI port of RetroAMP's bevel and platinum-ui's two inset border pairs.
struct Bezel: View {
    var metal: Bool
    var recessed: Bool
    var body: some View {
        Canvas { context, size in
            func edge(_ inset: CGFloat, _ thickness: CGFloat, _ light: Double, _ dark: Double) {
                let box = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
                guard min(box.width, box.height) > thickness * 2 else { return }
                for side in [CGRectEdge.minYEdge, .minXEdge, .maxYEdge, .maxXEdge] {
                    let lit = (side == .minXEdge || side == .minYEdge) != recessed
                    context.fill(Path(box.divided(atDistance: thickness, from: side).slice),
                                 with: .color(Color(white: lit ? light : dark)))
                }
            }
            if metal {
                edge(0, 2, 0.55, 0.04)
            } else {
                edge(0, 1, 238/255, 119/255)
                edge(1, 1, 1, 170/255)
            }
        }
        .allowsHitTesting(false)
    }
}

struct MacCard: View {
    let style: PanelAppearance
    var body: some View {
        switch style {
        case .paper:
            RuledPaper()
        case .platinum:
            Color(white: 0.8).overlay(Bezel(metal: false, recessed: true))
        case .graphite:
            Color(red: 0.075, green: 0.085, blue: 0.105).overlay(Bezel(metal: true, recessed: true))
        default:
            let shape = RoundedRectangle(cornerRadius: style == .aqua ? 6 : 12)
            shape.fill(style == .aqua ? Color(white: 0.93) : Color.primary.opacity(0.055))
                .overlay(shape.strokeBorder(.primary.opacity(0.14), lineWidth: 0.6))
        }
    }
}

struct PeriodSegments<Value: Hashable>: View {
    let items: [(value: Value, label: String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.value) { item in
                let selected = item.value == selection
                Button { selection = item.value } label: {
                    Text(item.label).font(.system(size: 12, weight: selected ? .bold : .regular))
                        .frame(minWidth: 46, minHeight: 26)
                }
                .buttonStyle(ButlerGlassActionStyle(highlight: selected))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
