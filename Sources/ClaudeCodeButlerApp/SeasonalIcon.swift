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
