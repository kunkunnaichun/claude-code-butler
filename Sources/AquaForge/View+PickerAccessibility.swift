import SwiftUI

extension View {
	/// Presents a row of option buttons to accessibility as a standard `Picker` of `style`, so VoiceOver announces
	/// a radio group or segmented control with its options and selection, and can change it. The Aqua artwork is
	/// only drawn.
	/// - Parameters:
	///   - values: the value of each option, in display order.
	///   - labels: one label per option, matching `values`.
	@_spi(Bitmap) public func pickerAccessibility<Value: Hashable, Style: PickerStyle>(
		values: [Value],
		labels: [Text],
		selection: Binding<Value>,
		style: Style
	) -> some View {
		accessibilityRepresentation {
			Picker(selection: selection) {
				ForEach(values.indices, id: \.self) { i in
					labels[i].tag(values[i])
				}
			} label: {
				EmptyView()
			}
			.pickerStyle(style)
			.labelsHidden()
		}
	}
}
