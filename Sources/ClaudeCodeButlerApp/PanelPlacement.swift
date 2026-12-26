import ButlerCore
import AppKit

enum EntryLocation: String, Codable, CaseIterable {
    case menu, dock, both
    var title: String {
        switch self {
        case .menu: L("菜单栏", "Menu Bar")
        case .dock: L("程序坞", "Dock")
        case .both: L("同时显示", "Both")
        }
    }
    var menuVisible: Bool { self != .dock }
    var dockVisible: Bool { self != .menu }
}

enum PanelEdge {
    case top, bottom, left, right

    static var dockPreference: PanelEdge? {
        let values = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")
        switch values?["orientation"] as? String {
        case "left": return .left
        case "right": return .right
        case "bottom": return .bottom
        default: return nil
        }
    }

    var expandSymbol: String {
        switch self {
        case .top: "chevron.down"
        case .bottom: "chevron.up"
        case .left: "chevron.right"
        case .right: "chevron.left"
        }
    }

    var collapseSymbol: String {
        switch self {
        case .top: "chevron.up"
        case .bottom: "chevron.down"
        case .left: "chevron.left"
        case .right: "chevron.right"
        }
    }

    func frame(size: CGSize, anchor: CGRect, bounds: CGRect) -> CGRect {
        let safe = bounds.insetBy(dx: 8, dy: 8)
        var x = anchor.midX - size.width / 2
        var y = anchor.midY - size.height / 2
        switch self {
        case .top: y = min(anchor.minY, bounds.maxY) - size.height - 8
        case .bottom: y = max(anchor.maxY, bounds.minY) + 8
        case .left: x = max(anchor.maxX, bounds.minX) + 8
        case .right: x = min(anchor.minX, bounds.maxX) - size.width - 8
        }
        return CGRect(x: max(safe.minX, min(x, safe.maxX - size.width)),
                      y: max(safe.minY, min(y, safe.maxY - size.height)),
                      width: size.width, height: size.height)
    }
}

/// Dock icon positions are not exposed. Prefer the reserved screen inset,
/// then the nearest edge for auto-hidden Docks. Keyboard opens use the midpoint.
struct DockAnchor {
    let edge: PanelEdge
    let point: CGPoint
    var rect: CGRect { CGRect(origin: point, size: .zero) }

    init(screen: CGRect, visible: CGRect, click: CGPoint?, preferred: PanelEdge? = nil) {
        // A disconnected or rearranged display can leave a stale global point.
        let click = click.flatMap { screen.contains($0) ? $0 : nil }
        let p = click ?? CGPoint(x: screen.midX, y: screen.midY)
        let distances: [(PanelEdge, CGFloat, CGFloat)] = [
            (.bottom, p.y - screen.minY, visible.minY - screen.minY),
            (.left, p.x - screen.minX, visible.minX - screen.minX),
            (.right, screen.maxX - p.x, screen.maxX - visible.maxX)
        ]
        let reserved = distances.max { $0.2 < $1.2 }
        let near = distances.min { $0.1 < $1.1 }
        if let reserved, reserved.2 > 12 {
            edge = reserved.0
        } else if let preferred, preferred != .top {
            edge = preferred
        } else if let near, near.1 <= 128 {
            edge = near.0
        } else {
            edge = .bottom
        }
        let chosenEdge = edge
        let useClick = click != nil && distances.contains { $0.0 == chosenEdge && $0.1 <= max(128, $0.2 + 12) }
        switch edge {
        case .left, .right:
            point = CGPoint(x: edge == .left ? visible.minX : visible.maxX,
                            y: useClick ? p.y : visible.midY)
        default:
            point = CGPoint(x: useClick ? p.x : visible.midX, y: visible.minY)
        }
    }
}
