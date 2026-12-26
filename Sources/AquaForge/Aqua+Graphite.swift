import SwiftUI

extension Aqua {
	/// Turns blue Aqua glass into Graphite glass.
	///
	/// Rather than a second set of palettes, a colour matrix per control maps what the control draws in blue to
	/// Snow Leopard's Graphite artwork. Each matrix is a least-squares fit over the opaque pixels of the vector
	/// control rendered in blue and the Graphite bitmap of the same state, so it also absorbs that control's own
	/// small differences from the artwork. The fits use the resting states (plus the pulse for push buttons), which
	/// sit side by side for long; pressed states stay within a few levels.
	enum Graphite {
		/// Which control's fit to use.
		enum Source {
			case pushButton
			case segment
			/// The determinate fill.
			case progress
			/// The indeterminate barber pole.
			case barber
		}

		/// Adds the Graphite colour filter for `source` to `ctx` when `active`, so everything drawn into it afterwards
		/// is graphite. `isPressed` picks the fit made on the pressed artwork, whose blue and Graphite differ differently.
		static func apply(to ctx: inout GraphicsContext, when active: Bool, source: Source, isPressed: Bool = false) {
			guard active else {
				return
			}

			ctx.addFilter(.colorMatrix(matrix(rows: isPressed ? pressedRows(for: source) ?? rows(for: source) : rows(for: source))))
		}

		/// Rows are output red, green and blue; columns weigh input red, green, blue, then add a bias.
		private static func rows(for source: Source) -> [[Float]] {
			switch source {
				case .pushButton:
					[[-0.0418, 1.1264, -0.4375, 0.3288], [-0.1027, 1.1440, -0.4018, 0.3457], [-0.0312, 0.9416, -0.3660, 0.4584]]

				case .segment:
					[[0.1628, 0.6843, -0.2141, 0.2496], [0.0459, 0.8012, -0.2389, 0.2882], [-0.0676, 0.9177, -0.2736, 0.3346]]

				case .progress:
					[[0.1460, 1.1041, -0.3519, 0.1836], [-0.0677, 1.3436, -0.5007, 0.2973], [-0.1424, 1.3182, -0.4519, 0.3564]]

				case .barber:
					[[0.1331, 0.6548, 0.5321, -0.3418], [-0.0548, 0.8508, 0.4293, -0.2440], [-0.0835, 0.7942, 0.4573, -0.1740]]
			}
		}

		/// Fits on the pressed artwork, where it differs enough from the resting fit to show; `nil` uses `rows(for:)`.
		private static func pressedRows(for source: Source) -> [[Float]]? {
			switch source {
				case .pushButton:
					[[0.0243, 0.7977, -0.0042, 0.1575], [-0.0166, 0.7813, 0.0512, 0.1658], [0.1050, 0.4485, 0.2589, 0.1814]]

				case .segment:
					[[0.1713, 0.6961, -0.2771, 0.2708], [0.0898, 0.7437, -0.2422, 0.2847], [0.0069, 0.7989, -0.2261, 0.3103]]

				case .progress, .barber:
					nil
			}
		}

		private static func matrix(rows r: [[Float]]) -> ColorMatrix {
			var m = ColorMatrix()
			(m.r1, m.r2, m.r3, m.r5) = (r[0][0], r[0][1], r[0][2], r[0][3])
			(m.g1, m.g2, m.g3, m.g5) = (r[1][0], r[1][1], r[1][2], r[1][3])
			(m.b1, m.b2, m.b3, m.b5) = (r[2][0], r[2][1], r[2][2], r[2][3])
			return m
		}
	}
}
