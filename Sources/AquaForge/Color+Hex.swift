import Foundation
import SwiftUI

extension Color {
	/// An sRGB colour from 0xRRGGBB. A value read straight from an Aqua PNG's pixels draws at that value: the PNGs
	/// carry no colour profile and load as sRGB, like this colour.
	init(hex: UInt32, opacity: Double = 1) {
		self.init(
			.sRGB,
			red: Double((hex >> 16) & 0xFF) / 255,
			green: Double((hex >> 8) & 0xFF) / 255,
			blue: Double(hex & 0xFF) / 255,
			opacity: opacity
		)
	}

	/// A colour from a palette fitted to the Aqua artwork, darkened by raising each channel to the power 1.25.
	///
	/// These palettes hold values lighter than the PNGs' own pixels, roughly `value^0.8` per channel; the
	/// darkening brings them back onto the PNGs' values. It is not a colour-profile correction: the PNGs and SwiftUI
	/// colours are both drawn as sRGB, so a value read straight from a PNG's pixels comes out too dark through this
	/// initializer and belongs in `init(hex:opacity:)`.
	init(artworkHex hex: UInt32, opacity: Double = 1) {
		func channel(_ shift: UInt32) -> Double {
			pow(Double((hex >> shift) & 0xFF) / 255, 1.25)
		}

		self.init(.sRGB, red: channel(16), green: channel(8), blue: channel(0), opacity: opacity)
	}

	/// A grey from the Aqua artwork; see `init(artworkHex:opacity:)`.
	init(artworkWhite white: Double, opacity: Double = 1) {
		self.init(white: pow(white, 1.25), opacity: opacity)
	}
}
