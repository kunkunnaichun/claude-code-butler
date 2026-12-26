import SwiftUI

/// Rendering parameters only. Document parsing and the user's library live in the app.
public struct MaterialFinish: Sendable {
    public enum Texture: String, Codable, CaseIterable, Sendable {
        case plain, linen, dots, stripes
    }

    public let tint: Color
    public let accent: Color
    public let strength: Double
    public let radius: CGFloat
    public let border: Double
    public let texture: Texture

    public init(tint: Color, accent: Color, strength: Double, radius: CGFloat, border: Double, texture: Texture) {
        self.tint = tint
        self.accent = accent
        self.strength = strength
        self.radius = radius
        self.border = border
        self.texture = texture
    }
}

struct MaterialCard: View {
    let style: PanelAppearance
    let finish: MaterialFinish
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: finish.radius, style: .continuous)
        ZStack {
            if style.usesMacControls {
                MacCard(style: style)
            } else if opaque {
                Color(white: 0.12)
            } else if style == .classic {
                Color.black.opacity(contrast == .increased ? 0.82 : 0.60)
            } else {
                Color.black.opacity(contrast == .increased ? 0.65 : 0.36)
            }
            finish.tint.opacity(finish.strength)
            if finish.texture != .plain {
                Canvas { context, size in
                    let w = size.width, h = size.height
                    var path = Path()
                    switch finish.texture {
                    case .plain: return
                    case .dots:
                        for x in stride(from: 4.0, to: w, by: 8) {
                            for y in stride(from: 4.0, to: h, by: 8) {
                                path.addEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
                            }
                        }
                    case .linen, .stripes:
                        for y in stride(from: 0.0, to: h, by: finish.texture == .linen ? 4 : 7) {
                            path.addRect(CGRect(x: 0, y: y, width: w, height: 0.7))
                        }
                        if finish.texture == .linen {
                            for x in stride(from: 0.0, to: w, by: 4) {
                                path.addRect(CGRect(x: x, y: 0, width: 0.7, height: h))
                            }
                        }
                    }
                    context.fill(path, with: .color(.primary.opacity(finish.texture == .dots ? 0.14 : 0.065)))
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(finish.accent.opacity(finish.border), lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
