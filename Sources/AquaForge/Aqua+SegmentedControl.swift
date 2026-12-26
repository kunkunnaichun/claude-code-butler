import SwiftUI

extension Aqua {
	/// An Aqua segmented control: one selected segment out of several.
	///
	/// `selection` can be any `Hashable` value, such as an enum, as with SwiftUI's `Picker`. The `segments:`
	/// initializers bind the index of the selected segment instead.
	public struct SegmentedControl<Value: Hashable>: View {
		/// The value of each segment, left to right.
		let values: [Value]
		/// One label per segment, matching `values`.
		let labels: [Text]
		@Binding var selection: Value
		@Environment(\.isEnabled) private var isEnabled

		/// Creates a control with one segment per element of `values`, labelled by `title`.
		public init(values: [Value], selection: Binding<Value>, title: (Value) -> Text) {
			self.values = values
			self.labels = values.map(title)
			self._selection = selection
		}

		/// Creates a control with one segment per case of `Value`, in declaration order, labelled by `title`.
		public init(selection: Binding<Value>, title: (Value) -> Text) where Value: CaseIterable {
			self.init(values: Array(Value.allCases), selection: selection, title: title)
		}

		public var body: some View {
			HStack(spacing: 0) {
				ForEach(values.indices, id: \.self) { i in
					if i > 0 {
						SegmentSeparator().frame(width: 1, height: 24).opacity(isEnabled ? 1 : 0.5)
					}
					Button { selection = values[i] } label: {
						labels[i].font(.system(size: 13))
					}
					.buttonStyle(SegmentStyle(position: position(of: i), isSelected: selection == values[i]))
				}
			}
			.fixedSize()
			.pickerAccessibility(values: values, labels: labels, selection: $selection, style: .segmented)
		}

		private func position(of i: Int) -> SegmentPosition {
			if values.count == 1 {
				return .only
			}
			if i == 0 {
				return .first
			}
			return i == values.count - 1 ? .last : .middle
		}
	}
}

extension Aqua.SegmentedControl where Value == Int {
	/// Creates a control whose segment titles are looked up in the app's string table; `selection` is the index
	/// of the selected segment.
	public init(segments: [LocalizedStringKey], selection: Binding<Int>) {
		self.init(values: Array(segments.indices), selection: selection) { Text(segments[$0]) }
	}

	/// Creates a control that shows `segments` as is, without localization; `selection` is the index of the
	/// selected segment.
	public init<S: StringProtocol>(segments: [S], selection: Binding<Int>) {
		self.init(values: Array(segments.indices), selection: selection) { Text(segments[$0]) }
	}
}
