import SwiftUI

extension Aqua {
	/// Colours of one segment look, sampled from the 14×24 / 6×24 `seg_*` slices and the 1×24 `seg_sep`.
	struct SegmentPalette: Sendable {
		/// Vertical body gradient, one stop per pixel row of the original (rows 2…20 below the rim).
		var fill: [Gradient.Stop]
		/// Rim colour along the top edge.
		var rimTop: Color
		/// Rim colour at the top of the rounded ends.
		var rimSideTop: Color
		/// Rim colour low on the rounded ends, before it darkens into the bottom curve.
		var rimSideBottom: Color
		/// Shading just inside the rounded ends, strongest at the rim.
		var endShade: Color

		init(fill: [Gradient.Stop], rimTop: Color, rimSideTop: Color, rimSideBottom: Color, endShade: Color = .clear) {
			self.fill = fill
			self.rimTop = rimTop
			self.rimSideTop = rimSideTop
			self.rimSideBottom = rimSideBottom
			self.endShade = endShade
		}

		/// Builds the body gradient from the sampled rows 2…20 of the 24-point frame.
		static func rows(_ colors: [UInt32]) -> [Gradient.Stop] {
			colors.enumerated().map { index, hex in
				let y = 2.5 + CGFloat(index) - SegmentGlyph.glassTop
				return .init(color: Color(artworkHex: hex), location: y / SegmentGlyph.glassHeight)
			}
		}

		/// Unselected segment, from seg_clear.
		static let clear = SegmentPalette(
			fill: rows([
				0xFAFAFA,
				0xFBFBFB,
				0xF7F7F7,
				0xF6F6F6,
				0xF4F4F4,
				0xF2F2F2,
				0xF0F0F0,
				0xEFEFEF,
				0xE9E9E9,
				0xE4E4E4,
				0xE6E6E6,
				0xE8E8E8,
				0xECECEC,
				0xEFEFEF,
				0xF3F3F3,
				0xF8F8F8,
				0xFEFEFE,
				0xFFFEFF,
				0xFFFEFF
			]),
			rimTop: Color(artworkHex: 0x6B6B6B),
			rimSideTop: Color(artworkHex: 0x7B7B7B),
			rimSideBottom: Color(artworkHex: 0xC2C2C2),
			endShade: Color.black.opacity(0.07)
		)

		/// Unselected segment while pressed, from seg_clear_pressed.
		static let clearPressed = SegmentPalette(
			fill: rows([
				0xE0E0E0,
				0xE0DFE0,
				0xDCDCDB,
				0xD8D8D8,
				0xD6D6D6,
				0xD4D3D4,
				0xD2D2D2,
				0xCECFCE,
				0xC8C8C8,
				0xC2C2C2,
				0xC4C4C4,
				0xC6C6C6,
				0xC9C9C9,
				0xCDCDCD,
				0xD1D1D1,
				0xD6D6D6,
				0xDBDBDB,
				0xDFDFDF,
				0xE1E1E1
			]),
			rimTop: Color(artworkHex: 0x5F5F5F),
			rimSideTop: Color(artworkHex: 0x666666),
			rimSideBottom: Color(artworkHex: 0xA4A4A4),
			endShade: Color.black.opacity(0.07)
		)

		/// Selected segment, from seg_blue.
		static let blue = SegmentPalette(
			fill: rows([
				0xEFF4FC,
				0xE1EDF9,
				0xD0E4F6,
				0xC6DFF4,
				0xBFDAF4,
				0xB9D8F3,
				0xB4D6F3,
				0xAFD2F2,
				0x98C7EF,
				0x78B7EB,
				0x80BCEF,
				0x89C1F2,
				0x92C8F6,
				0x9CCFFC,
				0xA8D8FF,
				0xB6E5FF,
				0xC7F5FF,
				0xD1FEFF,
				0xC5F2FF
			]),
			rimTop: Color(artworkHex: 0x242E8F),
			rimSideTop: Color(artworkHex: 0x043299),
			rimSideBottom: Color(artworkHex: 0x1C77C6),
			endShade: Color(artworkHex: 0x1060C0, opacity: 0.4)
		)

		/// Selected segment while pressed, from seg_blue_pressed.
		static let bluePressed = SegmentPalette(
			fill: rows([
				0xDCE2EB,
				0xC8D8E6,
				0xB2CBE2,
				0xA4C5E1,
				0x9AC0E0,
				0x93BBDF,
				0x8CB8DE,
				0x84B4DD,
				0x75ACDA,
				0x66A4D8,
				0x6EA8DA,
				0x76ADDD,
				0x7FB4E1,
				0x89BBE7,
				0x95C5EF,
				0xA3D1F6,
				0xB4E1F6,
				0xBDECF6,
				0xB1DDF6
			]),
			rimTop: Color(artworkHex: 0x152288),
			rimSideTop: Color(artworkHex: 0x042A90),
			rimSideBottom: Color(artworkHex: 0x0666B5),
			endShade: Color(artworkHex: 0x0050A8, opacity: 0.4)
		)

		/// The 1-point divider between segments, from seg_sep.
		static let separator = SegmentPalette(
			fill: rows([
				0xDDDDDD,
				0xDDDCDD,
				0xD8D8D8,
				0xD4D4D4,
				0xD2D2D2,
				0xD0CFD0,
				0xCDCDCE,
				0xCACBCA,
				0xC5C5C5,
				0xC0C0C0,
				0xC2C2C2,
				0xC5C5C5,
				0xC8C8C8,
				0xCBCBCB,
				0xCFCFCF,
				0xD3D3D3,
				0xD9D9D9,
				0xDEDEDE,
				0xE0E0E0
			]),
			rimTop: Color(artworkHex: 0x5E5E5E),
			rimSideTop: .clear,
			rimSideBottom: .clear
		)
	}
}
