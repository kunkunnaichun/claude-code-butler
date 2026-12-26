import SwiftUI
import ButlerDesignSystem

struct StudioLandscape: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let sky = Path(CGRect(origin: .zero, size: size))
            context.fill(sky, with: .linearGradient(Gradient(colors: [
                Color(red: 0.29, green: 0.48, blue: 0.61),
                Color(red: 1, green: 0.78, blue: 0.56),
                Color(red: 0.87, green: 0.48, blue: 0.35)
            ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.72)))
            let sun = CGPoint(x: w * 0.92, y: h * 0.24)
            let radius = min(w, h) * 0.041
            context.fill(sky, with: .radialGradient(Gradient(colors: [.orange.opacity(0.6), .clear]),
                center: sun, startRadius: 0, endRadius: radius * 6))
            context.fill(Path(ellipseIn: CGRect(x: sun.x-radius, y: sun.y-radius, width: radius*2, height: radius*2)),
                         with: .color(Color(red: 1, green: 0.95, blue: 0.79)))
            func ridge(_ levels: [CGFloat], _ color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for (i, level) in levels.enumerated() {
                    path.addLine(to: CGPoint(x: w * CGFloat(i) / CGFloat(levels.count-1), y: h * level))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge([0.34,0.29,0.38,0.36,0.48,0.51,0.43,0.53,0.44,0.38,0.4,0.31,0.36],
                  Color(red: 0.68, green: 0.48, blue: 0.45))
            ridge([0.44,0.49,0.47,0.56,0.58,0.65,0.62,0.59,0.52,0.53,0.45],
                  Color(red: 0.39, green: 0.4, blue: 0.49))
            ridge([0.69,0.65,0.71,0.7,0.76,0.74,0.66,0.59,0.56],
                  Color(red: 0.16, green: 0.32, blue: 0.39))
            ridge([0.73,0.8,0.84,0.87,0.91,0.84,0.81,0.78,0.69],
                  Color(red: 0.075, green: 0.2, blue: 0.25))
        }
        .accessibilityHidden(true)
    }
}

struct StudioSwatch: View {
    let style: PanelAppearance
    let colors: [Color]

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            switch style {
            case .paper:
                Color(red: 1, green: 0.96, blue: 0.83)
                VStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { _ in Color.blue.opacity(0.32).frame(height: 1) }
                }
                Color.brown.frame(width: 6).frame(maxWidth: .infinity, alignment: .leading)
                Color.red.opacity(0.45).frame(width: 1).offset(x: -7)
            case .aqua:
                Color(white: 0.84)
                Capsule().fill(LinearGradient(colors: [.cyan, .blue, .cyan], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.72)).frame(height: 5).padding(2) }
                    .frame(width: 25, height: 15).shadow(radius: 1, y: 1)
            case .platinum:
                Color(white: 0.8)
                VStack(spacing: 2) {
                    ForEach(0..<6, id: \.self) { _ in Color.gray.frame(height: 1).shadow(color: .white, radius: 0, y: 1) }
                }.padding(5)
                Rectangle().fill(Color(white: 0.8)).frame(width: 11, height: 11)
                    .border(.black).shadow(color: .white, radius: 0, x: 1, y: 1)
            case .graphite:
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach([6,12,9,16,11], id: \.self) { n in
                        Color(red: 0.65, green: 0.95, blue: 0.24).frame(width: 2, height: CGFloat(n))
                    }
                }.padding(4).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 3))
            case .liquid:
                Circle().fill(.white.opacity(0.17)).overlay(Circle().stroke(.white.gradient, lineWidth: 1))
                    .padding(5).shadow(radius: 2)
            case .classic:
                VStack(alignment: .leading, spacing: 4) {
                    ForEach([18,12,15], id: \.self) { w in Capsule().fill(.white).frame(width: CGFloat(w), height: 2) }
                }
            case .sequoia:
                RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.76))
                    .overlay(alignment: .leading) { Color.white.opacity(0.6).frame(width: 7) }
                    .clipShape(RoundedRectangle(cornerRadius: 4)).padding(4)
            }
        }
        .frame(width: 34, height: 34)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.16)))
        .accessibilityHidden(true)
    }
}
