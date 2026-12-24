import Foundation
import Testing
@testable import ClaudeCodeButlerApp

struct SeasonalIconTests {
    @Test func localMidnight() throws {
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        let china = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let date = try #require(ISO8601DateFormatter().date(from: "2027-02-09T16:00:00Z"))
        #expect(SeasonalIcon.name(at: date, zone: utc) == "WanderingEarth3")
        #expect(SeasonalIcon.name(at: date, zone: china) == "GodOfWealth")
        #expect(SeasonalIcon.name(at: date.addingTimeInterval(86400), zone: china) == "SleepIn")
    }

    @Test func schedule() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 0))
        for (day, expected) in [("2026-12-31","Clawd-2027"), ("2027-01-01","Clawd-2027"),
                                ("2027-01-30","LittleYearNorth"), ("2027-01-31","LittleYearSouth"),
                                ("2027-02-08","WanderingEarth3"), ("2027-02-12","BackToWork"),
                                ("2027-02-13","BackToWork"), ("2027-02-14","Valentine"),
                                ("2027-02-01","SpringCleaning"), ("2027-02-04","SpringCleaning"),
                                ("2027-02-05","Clawd-Spring"), ("2027-02-20","Lantern")] {
            let date = try #require(ISO8601DateFormatter().date(from: day + "T12:00:00Z"))
            #expect(SeasonalIcon.name(at: date, zone: zone) == expected)
        }
    }
}
