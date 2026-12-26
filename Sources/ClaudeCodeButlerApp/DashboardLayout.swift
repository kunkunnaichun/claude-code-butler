import ButlerCore
import SwiftUI

enum PanelBlock: String, Codable, Sendable, CaseIterable {
    case routes, quota, usage, models, sessions, controls

    var title: String {
        switch self {
        case .routes: L("线路", "Routes")
        case .quota: L("额度", "Quota")
        case .usage: L("用量", "Usage")
        case .models: L("模型", "Models")
        case .sessions: L("会话", "Sessions")
        case .controls: L("桌面控制", "Controls")
        }
    }
    var symbol: String {
        switch self {
        case .routes: "point.3.connected.trianglepath.dotted"
        case .quota: "gauge.with.dots.needle.50percent"
        case .usage: "chart.bar.fill"
        case .models: "cube"
        case .sessions: "terminal"
        case .controls: "macwindow"
        }
    }
}

struct DashboardLayout: Codable, Equatable, Sendable {
    var terminal: [PanelBlock] = [.routes, .quota, .usage, .models, .sessions]
    var desktop: [PanelBlock] = [.routes, .controls, .quota]
    var paired = true
    var gap = 9
    var native = false

    func validate() throws {
        let defaults = DashboardLayout()
        guard (4...16).contains(gap),
              terminal.contains(where: { $0 != .quota }), desktop.contains(.controls),
              Set(terminal).isSubset(of: defaults.terminal), Set(desktop).isSubset(of: defaults.desktop),
              Set(terminal).count == terminal.count, Set(desktop).count == desktop.count else {
            throw ThemeIssue.invalid
        }
    }

    struct Row: Identifiable, Equatable {
        let id: PanelBlock
        var second: PanelBlock?
    }

    func rows(showQuota: Bool) -> [Row] {
        var result: [Row] = []
        for block in terminal where block != .quota || showQuota {
            if paired, let last = result.last,
               (last.id == .models && block == .sessions || last.id == .sessions && block == .models) {
                result[result.count - 1].second = block
            } else { result.append(Row(id: block)) }
        }
        return result
    }
}

extension ThemePackage {
    var arrangement: DashboardLayout {
        get { layout ?? DashboardLayout() }
        set {
            schemaVersion = 2
            layout = newValue
        }
    }
}

extension ButlerViewModel {
    var dashboardTheme: ThemePackage? { previewTheme ?? preferences.activeTheme?.package }
}

extension ThemePackage {
    static var examples: [ThemePackage] {
        [
            ThemePackage(name: L("月港", "Moon Harbor"), author: "Butler", base: .liquid,
                         tint: "#173652", accent: "#8FD6F8", strength: 58, radius: 18, border: 24),
            ThemePackage(name: L("松烟", "Pine Ink"), author: "Butler", base: .classic,
                         tint: "#163D37", accent: "#A8DAB3", strength: 55, radius: 11, border: 18, texture: .stripes),
            ThemePackage(name: L("杏笺", "Apricot"), author: "Butler", base: .paper,
                         tint: "#F2D6AE", accent: "#984126", strength: 42, radius: 8, border: 15, texture: .linen),
            ThemePackage(name: L("紫电", "Violet"), author: "Butler", base: .graphite,
                         tint: "#352355", accent: "#DBBBFF", strength: 61, radius: 14, border: 28, texture: .dots)
        ]
    }
}
