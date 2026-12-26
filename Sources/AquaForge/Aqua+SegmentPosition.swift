extension Aqua {
	/// Where a segment sits in its control, which decides which of its ends are rounded.
	public enum SegmentPosition: Sendable {
		/// Rounded on the leading end.
		case first
		/// Square on both ends.
		case middle
		/// Rounded on the trailing end.
		case last
		/// The only segment: rounded on both ends.
		case only
	}
}
