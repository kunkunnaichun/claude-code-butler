import ButlerCore
import Foundation

enum SeasonalIcon {
    // Local Gregorian dates, inclusive. Review lunar holidays before each year's release.
    static let schedule: [(days: ClosedRange<Int>, icon: String)] = [
        (20261224...20261225, "Clawd-Christmas"),
        (20261231...20270103, "Clawd-2027"),
        (20270115...20270115, "Laba"),
        (20270130...20270130, "LittleYearNorth"),
        (20270131...20270131, "LittleYearSouth"),
        (20270201...20270204, "SpringCleaning"),
        (20270205...20270207, "Clawd-Spring"),
        (20270208...20270209, "WanderingEarth3"),
        (20270210...20270210, "GodOfWealth"),
        (20270211...20270211, "SleepIn"),
        (20270212...20270213, "BackToWork"),
        (20270214...20270214, "Valentine"),
        (20270220...20270220, "Lantern")
    ]

    static func name(at date: Date, zone: TimeZone = .current) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = parts.year, let m = parts.month, let d = parts.day else { return nil }
        let day = y * 10000 + m * 100 + d
        return schedule.first { $0.days.contains(day) }?.icon
    }
}

import AppKit

extension SeasonalIcon {
    static var choices: [(String, String)] { [
        ("auto", L("跟随节日", "Seasonal")), ("Clawd-Classic", L("经典", "Classic")), ("Clawd-Christmas", L("圣诞", "Christmas")),
        ("Clawd-2027", L("元旦", "New Year")), ("Laba", L("腊八", "Laba")), ("LittleYearNorth", L("北方小年", "Little New Year (North)")),
        ("LittleYearSouth", L("南方小年", "Little New Year (South)")), ("SpringCleaning", L("扫尘", "Spring Cleaning")), ("Clawd-Spring", L("春节", "Lunar New Year")),
        ("WanderingEarth3", L("流浪地球", "Wandering Earth")), ("GodOfWealth", L("迎财神", "God of Wealth")), ("SleepIn", L("睡懒觉", "Sleep In")),
        ("BackToWork", L("开工", "Back to Work")), ("Valentine", L("情人节", "Valentine’s Day")), ("Lantern", L("元宵", "Lantern Festival"))
    ] }

    static func resource(_ choice: String, date: Date = .now) -> String {
        if choice != "auto", choices.contains(where: { $0.0 == choice }) { return choice }
        return name(at: date) ?? "Clawd-Classic"
    }

    @MainActor static func image(_ choice: String) -> NSImage? {
        let name = resource(choice)
        if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "SeasonalIcons") {
            return NSImage(contentsOf: url)
        }
        #if DEBUG
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return NSImage(contentsOf: project.appendingPathComponent("Artwork/Clawd-Icons/\(name).png"))
        #else
        return nil
        #endif
    }
}
