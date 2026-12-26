import SwiftUI

extension Aqua {
	/// Adapts an Aqua control's light artwork to a dark window. Aqua had no dark appearance, so this is invented.
	///
	/// The artwork keeps its look but is dimmed, so white glass does not glare against the dark window. Disabled
	/// artwork, already drawn at reduced opacity by its control, is dimmed further, so it fades into the window rather
	/// than turning a light, muddy grey. In a light window the artwork is drawn untouched, pixel for pixel.
	struct DarkArtwork: ViewModifier {
		/// Brightness kept by enabled artwork in a dark window: white glass becomes a light grey.
		static let dim = 0.82
		/// Brightness kept by disabled artwork in a dark window.
		static let disabledDim = 0.6

		/// Whether the artwork is drawn enabled, for a glyph told so directly; `nil` follows the environment.
		var isEnabled: Bool?

		@Environment(\.colorScheme) private var colorScheme
		@Environment(\.isEnabled) private var environmentIsEnabled

		func body(content: Content) -> some View {
			if colorScheme == .dark {
				content.colorMultiply(Color(white: isEnabled ?? environmentIsEnabled ? Self.dim : Self.disabledDim))
			} else {
				content
			}
		}
	}
}
