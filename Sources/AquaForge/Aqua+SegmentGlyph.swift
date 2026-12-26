import SwiftUI

extension Aqua {
	/// Vector redraw of one segment's artwork, without its label.
	///
	/// Fills its frame (24 points tall at 1x): drawn in the original 24-point-tall design space and scaled
	/// by `height / 24`. Square ends run to the frame's edge, so segments and separators butt together.
	public struct SegmentGlyph: View {
		var position: SegmentPosition
		var isSelected: Bool
		var isPressed: Bool

		/// Top and height of the glass body in the 24-point design space.
		nonisolated static let glassTop: CGFloat = 1
		nonisolated static let glassHeight: CGFloat = 20
		@Environment(\.aquaAppearance) private var appearance

		/// - Parameters:
		///   - position: where the segment sits in its control, which decides its rounded ends.
		///   - isSelected: draws the blue selected glass.
		///   - isPressed: draws the darker pressed glass.
		public init(position: SegmentPosition, isSelected: Bool = false, isPressed: Bool = false) {
			self.position = position
			self.isSelected = isSelected
			self.isPressed = isPressed
		}

		public var body: some View {
			Canvas { ctx, canvasSize in
				// Nothing to draw at zero height, where the scale would be 0 and the width infinite.
				guard canvasSize.height > 0 else { return }

				let s = canvasSize.height / 24
				ctx.scaleBy(x: s, y: s)
				Graphite.apply(to: &ctx, when: appearance == .graphite && isSelected, source: .segment, isPressed: isPressed)
				let palette: SegmentPalette = switch (isSelected, isPressed) {
					case (true, true):
						.bluePressed

					case (true, false):
						.blue

					case (false, true):
						.clearPressed

					case (false, false):
						.clear
				}
				Self.draw(
					width: canvasSize.width / s,
					leading: position == .first || position == .only,
					trailing: position == .last || position == .only,
					palette: palette,
					context: &ctx
				)
			}
			.modifier(DarkArtwork())
			// Decorative: the control drawing this glyph describes itself to VoiceOver.
			.accessibilityHidden(true)
		}

		/// Draws a segment `width` design points wide; `leading` and `trailing` round that end.
		static func draw(width: CGFloat, leading: Bool, trailing: Bool, palette p: SegmentPalette, context ctx: inout GraphicsContext) {
			// Square ends overshoot the frame so the blurred shadow stays even up to the edge; the clip keeps
			// that overshoot off the neighbouring segment (a Canvas draws outside its bounds otherwise).
			ctx.clip(to: Path(CGRect(x: 0, y: 0, width: width, height: 24)))
			let minX: CGFloat = leading ? 2 : -3
			let maxX: CGFloat = trailing ? width - 2 : width + 3
			let rect = CGRect(x: minX, y: glassTop, width: maxX - minX, height: glassHeight)
			let radius: CGFloat = 4
			// The rim stops partway round the bottom curve, short of where it meets the flat bottom.
			let rimEnd: CGFloat = 3.3
			let shape = UnevenRoundedRectangle(
				topLeadingRadius: leading ? radius : 0,
				bottomLeadingRadius: leading ? radius : 0,
				bottomTrailingRadius: trailing ? radius : 0,
				topTrailingRadius: trailing ? radius : 0
			)

			// 1. Crisp drop shadow: a dark line under the bottom edge and around the lower curve of each
			// rounded end, but only a faint halo up the ends.
			ctx.drawLayer { layer in
				layer.addFilter(.blur(radius: 0.5))
				layer.translateBy(x: 0, y: 1.3)
				layer.fill(shape.path(in: rect), with: .color(.black.opacity(0.64)))
			}

			// 2. Glass body: the sampled vertical gradient, shaded just inside the rounded ends.
			ctx.drawLayer { g in
				g.clip(to: shape.path(in: rect))
				g.fill(shape.path(in: rect), with: .linearGradient(
					Gradient(stops: p.fill),
					startPoint: CGPoint(x: rect.midX, y: rect.minY),
					endPoint: CGPoint(x: rect.midX, y: rect.maxY)
				))
				let shade = Gradient(colors: [p.endShade, p.endShade.opacity(0)])
				let reach: CGFloat = 3.5
				if leading {
					g.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: reach, height: rect.height)), with: .linearGradient(
						shade,
						startPoint: CGPoint(x: rect.minX, y: rect.midY),
						endPoint: CGPoint(x: rect.minX + reach, y: rect.midY)
					))
				}
				if trailing {
					g.fill(Path(CGRect(x: rect.maxX - reach, y: rect.minY, width: reach, height: rect.height)), with: .linearGradient(
						shade,
						startPoint: CGPoint(x: rect.maxX, y: rect.midY),
						endPoint: CGPoint(x: rect.maxX - reach, y: rect.midY)
					))
				}
			}

			// 3. Rim: dark along the top, lightening down the rounded ends, darker again round the bottom
			// curve. It stops partway round the
			// bottom curve; the flat bottom edge has no rim of its own, only the shadow line under it.
			ctx.drawLayer { r in
				let flatMinX = leading ? rect.minX + rimEnd : rect.minX
				let flatMaxX = trailing ? rect.maxX - rimEnd : rect.maxX
				r.clip(to: Path(CGRect(x: flatMinX, y: rect.maxY - 1, width: flatMaxX - flatMinX, height: 1)), options: .inverse)
				r.stroke(
					shape.inset(by: 0.5).path(in: rect),
					with: .linearGradient(
						Gradient(stops: [
							.init(color: p.rimTop, location: 0),
							.init(color: p.rimTop, location: 0.05),
							.init(color: p.rimSideTop, location: 0.2),
							.init(color: p.rimSideBottom, location: 0.82),
							.init(color: p.rimSideBottom, location: 0.93),
							.init(color: p.rimSideBottom.mix(with: .black, by: 0.4), location: 1)
						]),
						startPoint: CGPoint(x: rect.midX, y: rect.minY),
						endPoint: CGPoint(x: rect.midX, y: rect.maxY)
					),
					lineWidth: 1
				)
			}

			// 4. Just above the bottom curve, the outermost column of each rounded end turns dark. Kept to
			// that one column so the curve itself stays a clean one-pixel diagonal.
			ctx.drawLayer { d in
				d.clip(to: shape.path(in: rect))
				let dark = p.rimSideBottom.mix(with: .black, by: 0.45)
				let darkening = GraphicsContext.Shading.linearGradient(
					Gradient(stops: [
						.init(color: p.rimSideBottom.opacity(0), location: 0),
						.init(color: dark, location: 0.55),
						.init(color: dark.opacity(0.4), location: 1)
					]),
					startPoint: CGPoint(x: 0, y: rect.maxY - 4),
					endPoint: CGPoint(x: 0, y: rect.maxY - 1)
				)
				if leading {
					d.fill(Path(CGRect(x: rect.minX, y: rect.maxY - 5, width: 1, height: 5)), with: darkening)
				}
				if trailing {
					d.fill(Path(CGRect(x: rect.maxX - 1, y: rect.maxY - 5, width: 1, height: 5)), with: darkening)
				}
			}
		}
	}
}
