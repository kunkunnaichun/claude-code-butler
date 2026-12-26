import AppKit
import ButlerCore
import Testing
@testable import ClaudeCodeButlerApp

struct EntryTests {
    @Test func migration() throws {
        #expect(AppPreferences().entryLocation == .both)
        let data = Data(#"{"selectedModel":"kept","iconChoice":"../bad","entryLocation":"other"}"#.utf8)
        let old = try JSONDecoder().decode(AppPreferences.self, from: data)
        #expect(old.entryLocation == .menu)
        #expect(old.iconChoice == "auto")
        #expect(old.selectedModel == "kept")
        #expect(try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8)).entryLocation == .menu)
        for mode in EntryLocation.allCases {
            #expect(mode.menuVisible || mode.dockVisible)
        }
    }

    @Test @MainActor func relaunch() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let model = ButlerViewModel(storagePaths: paths)
        var events = 0
        model.entryChanged = { events += 1 }
        for mode in EntryLocation.allCases {
            try model.applyEntry(location: mode, icon: "Lantern")
            let saved = ButlerViewModel(storagePaths: paths).preferences
            #expect(saved.entryLocation == mode)
            #expect(saved.iconChoice == "Lantern")
        }
        #expect(events == 3)
    }

    @Test @MainActor func seasonalRefreshRespectsManualChoice() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = ButlerViewModel(storagePaths: StoragePaths(homeDirectory: home))
        let calendar = Calendar(identifier: .gregorian)
        let christmas = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25)))
        let nextDay = try #require(calendar.date(byAdding: .day, value: 1, to: christmas))
        try model.applyEntry(location: .menu, icon: "auto")
        model.refreshSeasonalIcon(at: christmas)
        #expect(model.activeIcon == "Clawd-Christmas")
        model.refreshSeasonalIcon(at: nextDay)
        #expect(model.activeIcon == "Clawd-Classic")
        try model.applyEntry(location: .menu, icon: "Lantern")
        model.refreshSeasonalIcon(at: christmas)
        #expect(model.activeIcon == "Lantern")
        try model.applyEntry(location: .menu, icon: "auto")
        #expect(model.activeIcon == "Clawd-Christmas")
    }

    @Test func galleryMatchesSchedule() throws {
        let choices = Set(SeasonalIcon.choices.map(\.0))
        #expect(choices.count == 15)
        #expect(Set(SeasonalIcon.schedule.map(\.icon)).union(["auto", "Clawd-Classic"]) == choices)
        let christmas = try #require(ISO8601DateFormatter().date(from: "2026-12-24T12:00:00Z"))
        #expect(SeasonalIcon.resource("auto", date: christmas) == "Clawd-Christmas")
        #expect(SeasonalIcon.resource("Clawd-Classic", date: christmas) == "Clawd-Classic")
        #expect(SeasonalIcon.resource("Lantern", date: christmas) == "Lantern")
    }

    @Test func disconnectedDisplayDiscardsOldClick() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 870)
        let stale = CGPoint(x: -800, y: 25)
        for edge in [PanelEdge.left, .right, .bottom] {
            let anchor = DockAnchor(screen: screen, visible: visible, click: stale, preferred: edge)
            let fallback = DockAnchor(screen: screen, visible: visible, click: nil, preferred: edge)
            #expect(anchor.point == fallback.point)
            #expect(anchor.edge == edge)
        }
        #expect(DockAnchor(screen: screen, visible: visible, click: stale).edge == .bottom)
    }

    @Test func dockGeometry() {
        let screen = CGRect(x: -1440, y: -100, width: 1440, height: 900)
        let frames: [(PanelEdge, CGRect, CGPoint)] = [
            (.bottom, CGRect(x: -1440, y: -30, width: 1440, height: 800), CGPoint(x: -1410, y: -60)),
            (.left, CGRect(x: -1370, y: -100, width: 1370, height: 870), CGPoint(x: -1400, y: 650)),
            (.right, CGRect(x: -1440, y: -100, width: 1370, height: 870), CGPoint(x: -10, y: -80))
        ]
        let bottom = DockAnchor(screen: screen, visible: screen, click: CGPoint(x: -600, y: -92))
        #expect(bottom.edge == .bottom)
        #expect(bottom.point.x == -600)
        for (edge, usable, click) in frames {
            let anchor = DockAnchor(screen: screen, visible: usable, click: click)
            #expect(anchor.edge == edge)
            #expect(DockAnchor(screen: screen, visible: screen, click: click, preferred: edge).edge == edge)
            for size in [CGSize(width: 326, height: 40), CGSize(width: 560, height: 672)] {
                let frame = edge.frame(size: size, anchor: anchor.rect, bounds: usable)
                #expect(usable.insetBy(dx: 8, dy: 8).contains(frame))
                switch edge {
                case .bottom: #expect(frame.minY == usable.minY + 8)
                case .left: #expect(frame.minX == usable.minX + 8)
                case .right: #expect(frame.maxX == usable.maxX - 8)
                case .top: Issue.record("Unexpected edge")
                }
            }
        }
    }
}
