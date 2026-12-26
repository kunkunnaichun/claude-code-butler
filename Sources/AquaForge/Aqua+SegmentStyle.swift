import SwiftUI

extension Aqua {
	struct SegmentStyle: ButtonStyle {
		let position: SegmentPosition
		let isSelected: Bool
		@Environment(\.isEnabled) private var isEnabled
		@Environment(\.controlActiveState) private var activeState

		func makeBody(configuration: Configuration) -> some View {
			// Disabled segments are untinted, like every disabled Aqua control: dark text on clear glass at half
			// opacity, with a selected segment drawn as the darker pressed clear glass so the selection still shows.
			// In an inactive window a selected segment is that same clear glass at full opacity, as with the original artwork.
			let active = activeState != .inactive
			let tinted = isSelected && isEnabled && active
			return configuration.label
				.foregroundStyle(tinted ? Color.white : Color.black.opacity(isEnabled ? 1 : 0.35))
				.shadow(color: tinted ? .black.opacity(0.35) : .white.opacity(0.7), radius: 0, y: tinted ? -1 : 1)
				.padding(.horizontal, 14)
				.offset(y: -1)
				.frame(minWidth: 64)
				.frame(height: 24)
				.background {
					if !isEnabled {
						SegmentGlyph(position: position, isSelected: false, isPressed: isSelected).opacity(0.5)
					} else if !active {
						SegmentGlyph(position: position, isSelected: false, isPressed: isSelected)
					} else {
						SegmentGlyph(position: position, isSelected: isSelected, isPressed: configuration.isPressed)
					}
				}
		}
	}
}
