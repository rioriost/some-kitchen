import Foundation

/// A calendar date in the store's local time zone (`Asia/Tokyo`), represented by an ISO `"YYYY-MM-DD"` key.
///
/// Storing business dates as calendar components instead of timestamps prevents date drift
/// when the device changes time zones (T17).
public struct BusinessDate: Hashable, Codable, Sendable, Comparable, Identifiable, CustomStringConvertible {
    public static let storeTimeZone: TimeZone = {
        if let tokyo = TimeZone(identifier: "Asia/Tokyo") {
            return tokyo
        }
        // Fallback to UTC+9 if identifier lookup were ever unavailable.
        return TimeZone(secondsFromGMT: 9 * 3600) ?? .gmt
    }()

    public let year: Int
    public let month: Int
    public let day: Int

    public var key: String {
        let y = String(format: "%04d", year)
        let m = String(format: "%02d", month)
        let d = String(format: "%02d", day)
        return "\(y)-\(m)-\(d)"
    }

    public var id: String { key }
    public var description: String { key }

    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }

        let calendar = Self.gregorianCalendar(timeZone: Self.storeTimeZone)
        let components = DateComponents(
            calendar: calendar,
            timeZone: Self.storeTimeZone,
            year: year,
            month: month,
            day: day,
            hour: 12,
            minute: 0,
            second: 0
        )

        guard let date = calendar.date(from: components) else {
            return nil
        }

        let resolved = calendar.dateComponents([.year, .month, .day], from: date)
        guard resolved.year == year, resolved.month == month, resolved.day == day else {
            return nil
        }

        self.year = year
        self.month = month
        self.day = day
    }

    public init?(key: String) {
        let bytes = Array(key.utf8)
        guard bytes.count == 10,
              bytes[4] == UInt8(ascii: "-"),
              bytes[7] == UInt8(ascii: "-") else {
            return nil
        }

        guard let parsedYear = Self.parseASCIIDigits(bytes[0..<4]),
              let parsedMonth = Self.parseASCIIDigits(bytes[5..<7]),
              let parsedDay = Self.parseASCIIDigits(bytes[8..<10]) else {
            return nil
        }

        self.init(year: parsedYear, month: parsedMonth, day: parsedDay)
    }

    private init(uncheckedYear: Int, month: Int, day: Int) {
        self.year = uncheckedYear
        self.month = month
        self.day = day
    }

    public static func today(now: Date = .now, timeZone: TimeZone = storeTimeZone) -> BusinessDate {
        from(date: now, timeZone: timeZone)
    }

    public static func from(date: Date, timeZone: TimeZone = storeTimeZone) -> BusinessDate {
        let calendar = gregorianCalendar(timeZone: timeZone)
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return BusinessDate(uncheckedYear: year, month: month, day: day)
    }

    public func toDate(timeZone: TimeZone = storeTimeZone) -> Date {
        let calendar = Self.gregorianCalendar(timeZone: timeZone)
        let components = DateComponents(
            calendar: calendar,
            timeZone: timeZone,
            year: year,
            month: month,
            day: day,
            hour: 12,
            minute: 0,
            second: 0
        )
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    public func adding(days: Int) -> BusinessDate {
        let calendar = Self.gregorianCalendar(timeZone: Self.storeTimeZone)
        let noon = toDate(timeZone: Self.storeTimeZone)
        guard let shifted = calendar.date(byAdding: .day, value: days, to: noon) else {
            return self
        }
        return Self.from(date: shifted, timeZone: Self.storeTimeZone)
    }

    public func formattedJapanese() -> String {
        let calendar = Self.gregorianCalendar(timeZone: Self.storeTimeZone)
        let noon = toDate(timeZone: Self.storeTimeZone)
        let weekday = calendar.component(.weekday, from: noon)
        let symbol = Self.japaneseWeekdaySymbol(for: weekday)
        return "\(year)年\(month)月\(day)日（\(symbol)）"
    }

    public func relativeLabel(today: BusinessDate) -> String? {
        if self == today {
            return "今日"
        }
        if self == today.adding(days: 1) {
            return "明日"
        }
        if self == today.adding(days: -1) {
            return "昨日"
        }
        return nil
    }

    public static func < (lhs: BusinessDate, rhs: BusinessDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawKey = try container.decode(String.self)
        guard let parsed = BusinessDate(key: rawKey) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "無効な営業日キーです: \(rawKey)"
            )
        }
        self = parsed
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }

    private static func gregorianCalendar(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static func parseASCIIDigits(_ slice: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in slice {
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else {
                return nil
            }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }

    private static func japaneseWeekdaySymbol(for weekday: Int) -> String {
        switch weekday {
        case 1: return "日"
        case 2: return "月"
        case 3: return "火"
        case 4: return "水"
        case 5: return "木"
        case 6: return "金"
        case 7: return "土"
        default: return ""
        }
    }
}
