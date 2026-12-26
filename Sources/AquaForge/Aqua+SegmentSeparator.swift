import SwiftUI

extension Aqua {
	/// Vector redraw of the 1-point divider between two segments (seg_sep). Fills its frame, 24 points tall at 1x.
	public struct SegmentSeparator: View {
		public init() {}

		public var body: some View {
			Canvas { ctx, canvasSize in
				// Nothing to draw at zero height, where the scale would be 0 and the width infinite.
				guard canvasSize.height > 0 else { return }

				let s = canvasSize.height / 24
				ctx.scaleBy(x: s, y: s)
				SegmentGlyph.draw(width: canvasSize.width / s, leading: false, trailing: false, palette: .separator, context: &ctx)
			}
			.modifier(DarkArtwork())
			// Decorative: the control drawing this glyph describes itself to VoiceOver.
			.accessibilityHidden(true)
		}
	}
}
