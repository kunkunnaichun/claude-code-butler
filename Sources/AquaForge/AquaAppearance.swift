/// The Aqua colour variant, as in Snow Leopard's System Preferences › Appearance.
///
/// The `Aqua` controls recolour their blue glass to match Snow Leopard's Graphite artwork; the demo's `Bitmap`
/// family follows it too, drawing that artwork itself.
public enum AquaAppearance: Sendable {
	/// The default blue glass.
	case blue
	/// Graphite: the coloured glass (default buttons, checked boxes, selected segments, knobs, progress, window
	/// buttons) turns a cool grey.
	case graphite
}
