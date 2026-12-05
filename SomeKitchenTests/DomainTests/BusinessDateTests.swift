import Foundation
import Testing
@testable import SomeKitchen

@Suite("BusinessDate")
struct BusinessDateTests {
    @Test("Valid dates construct cleanly and format ISO keys")
    func validConstructionAndKey() throws {
        let date = try #require(BusinessDate(year: 2026, month: 12, day: 5))
        #expect(date.year == 2026)
        #expect(date.month == 12)
        #expect(date.day == 5)
        #expect(date.key == "2026-12-05")
        #expect(date.id == "2026-12-05")
        #expect(BusinessDate(key: "2026-12-05") == date)
    }

    @Test("Leap years are validated strictly against the Gregorian calendar", arguments: [
        ("2024-02-29", true),
        ("2000-02-29", true),
        ("2026-02-29", false),
        ("1900-02-29", false),
        ("2026-04-31", false),
        ("2026-06-30", true)
    ])
    func leapYearAndCalendarBounds(key: String, expectedValid: Bool) {
        let parsed = BusinessDate(key: key)
        #expect((parsed != nil) == expectedValid)
    }

    @Test("Strict YYYY-MM-DD key parsing rejects malformed strings", arguments: [
        "",
        "2026-1-5",
        "2026-12-5",
        "2026/12/05",
        "26-12-05",
        "2026-00-10",
        "2026-13-01",
        "2026-12-00",
        "2026-12-32",
        "2026-12-05T00:00:00Z",
        "２０２６-１２-０５",
        "abcd-ef-gh",
        " 2026-12-05"
    ])
    func invalidKeysRejected(rawKey: String) {
        #expect(BusinessDate(key: rawKey) == nil)
    }

    @Test("T17: Asia/Tokyo business date stays invariant across device time zones")
    func timezoneInvariance() throws {
        // 2026-12-05 00:30:00+09:00 is 2026-12-04 15:30:00 UTC and 2026-12-04 10:30:00 America/New_York
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let tokyoMidnightPlus30 = try #require(formatter.date(from: "2026-12-05T00:30:00+09:00"))

        let tokyoDate = BusinessDate.today(now: tokyoMidnightPlus30, timeZone: BusinessDate.storeTimeZone)
        let utcDate = BusinessDate.from(date: tokyoMidnightPlus30, timeZone: TimeZone(secondsFromGMT: 0)!)
        let nyZone = try #require(TimeZone(identifier: "America/New_York"))
        let nyDate = BusinessDate.from(date: tokyoMidnightPlus30, timeZone: nyZone)

        #expect(tokyoDate.key == "2026-12-05")
        #expect(utcDate.key == "2026-12-04")
        #expect(nyDate.key == "2026-12-04")

        // Round-tripping toDate() uses 12:00 noon in Asia/Tokyo and never shifts date
        let noonInstant = tokyoDate.toDate()
        #expect(BusinessDate.from(date: noonInstant) == tokyoDate)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BusinessDate.storeTimeZone
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: noonInstant)
        #expect(comps.year == 2026)
        #expect(comps.month == 12)
        #expect(comps.day == 5)
        #expect(comps.hour == 12)
        #expect(comps.minute == 0)
    }

    @Test("adding(days:) crosses month, year, and leap-day boundaries accurately")
    func addingDays() throws {
        let dec31 = try #require(BusinessDate(key: "2026-12-31"))
        #expect(dec31.adding(days: 1).key == "2027-01-01")
        #expect(dec31.adding(days: -31).key == "2026-11-30")

        let leapEve = try #require(BusinessDate(key: "2024-02-28"))
        #expect(leapEve.adding(days: 1).key == "2024-02-29")
        #expect(leapEve.adding(days: 2).key == "2024-03-01")

        let nonLeapEve = try #require(BusinessDate(key: "2026-02-28"))
        #expect(nonLeapEve.adding(days: 1).key == "2026-03-01")
    }

    @Test("formattedJapanese() renders Japanese date and weekday symbol")
    func formattedJapanese() throws {
        let saturday = try #require(BusinessDate(key: "2026-12-05"))
        let sunday = try #require(BusinessDate(key: "2026-12-06"))
        let monday = try #require(BusinessDate(key: "2026-12-07"))

        #expect(saturday.formattedJapanese() == "2026年12月5日（土）")
        #expect(sunday.formattedJapanese() == "2026年12月6日（日）")
        #expect(monday.formattedJapanese() == "2026年12月7日（月）")
    }

    @Test("relativeLabel returns 今日 / 明日 / 昨日 or nil")
    func relativeLabels() throws {
        let today = try #require(BusinessDate(key: "2026-12-05"))
        #expect(today.relativeLabel(today: today) == "今日")
        #expect(today.adding(days: 1).relativeLabel(today: today) == "明日")
        #expect(today.adding(days: -1).relativeLabel(today: today) == "昨日")
        #expect(today.adding(days: 2).relativeLabel(today: today) == nil)
        #expect(today.adding(days: -2).relativeLabel(today: today) == nil)
    }

    @Test("Comparable orders chronologically and Codable encodes as single ISO string")
    func comparableAndCodable() throws {
        let d1 = try #require(BusinessDate(key: "2025-12-31"))
        let d2 = try #require(BusinessDate(key: "2026-01-01"))
        let d3 = try #require(BusinessDate(key: "2026-01-02"))
        #expect(d1 < d2)
        #expect(d2 < d3)
        #expect(!(d3 < d1))

        let encoded = try JSONEncoder().encode(d2)
        let jsonString = try #require(String(data: encoded, encoding: .utf8))
        #expect(jsonString == "\"2026-01-01\"")

        let decoded = try JSONDecoder().decode(BusinessDate.self, from: encoded)
        #expect(decoded == d2)

        let badData = Data("\"2026-02-29\"".utf8)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(BusinessDate.self, from: badData)
        }
    }
}
