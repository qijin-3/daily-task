import Foundation

/// 一天的键，形如 `2026-12-01`。只表示日历上的一天，不带时刻。
///
/// 一天从「边界小时」开始算（默认 4 点），所以凌晨 3:59 记的事还算前一天。
public struct DayKey: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let rawValue: String

    /// 从 `YYYY-MM-DD` 字符串建。格式或日期不合法时返回 nil。
    public init?(rawValue: String) {
        guard DayKey.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    /// 用某个时刻所在的日历日建。
    public init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 1970
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        self.rawValue = String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func isValid(_ raw: String) -> Bool {
        guard let date = parse(raw) else { return false }
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        let numbers = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard numbers.count == 3,
              let year = Int(numbers[0]), let month = Int(numbers[1]), let day = Int(numbers[2])
        else { return false }
        return parts.year == year && parts.month == month && parts.day == day
    }

    /// 当天中午 12 点，只用来做日期运算，不表示真实时刻。
    private static func parse(_ raw: String) -> Date? {
        let numbers = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard numbers.count == 3,
              numbers[0].count == 4, numbers[1].count == 2, numbers[2].count == 2,
              let year = Int(numbers[0]), let month = Int(numbers[1]), let day = Int(numbers[2])
        else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return calendar.date(from: components)
    }

    private var noon: Date {
        DayKey.parse(rawValue) ?? Date()
    }

    public func adding(days: Int, calendar: Calendar = .current) -> DayKey {
        guard days != 0, let moved = calendar.date(byAdding: .day, value: days, to: noon) else { return self }
        return DayKey(date: moved, calendar: calendar)
    }

    /// 两个日期差几天（self 早于 other 时为正）。
    public func days(until other: DayKey, calendar: Calendar = .current) -> Int {
        let from = calendar.startOfDay(for: noon)
        let to = calendar.startOfDay(for: other.noon)
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    /// 现在属于哪一天（按边界小时判断）。
    public static func today(
        now: Date = Date(),
        boundaryHour: Int = 4,
        boundaryMinute: Int = 0,
        calendar: Calendar = .current
    ) -> DayKey {
        let startOfToday = calendar.startOfDay(for: now)
        let offset = boundaryHour * 60 + boundaryMinute
        let dayStart = calendar.date(byAdding: .minute, value: offset, to: startOfToday) ?? startOfToday
        if now < dayStart,
           let previous = calendar.date(byAdding: .day, value: -1, to: startOfToday) {
            return DayKey(date: previous, calendar: calendar)
        }
        return DayKey(date: startOfToday, calendar: calendar)
    }

    // MARK: - 显示

    private var parts: (year: Int, month: Int, day: Int, weekday: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let components = calendar.dateComponents([.year, .month, .day, .weekday], from: noon)
        return (components.year ?? 0, components.month ?? 1, components.day ?? 1, components.weekday ?? 1)
    }

    /// `12月1日 周一`
    public var displayTitle: String {
        let p = parts
        return "\(p.month)月\(p.day)日 周\(DayKey.weekdayCharacter(p.weekday))"
    }

    /// `12月1日`（不带星期）
    public var monthDayTitle: String {
        let p = parts
        return "\(p.month)月\(p.day)日"
    }

    /// `周一`
    public var weekdayTitle: String {
        "周\(DayKey.weekdayCharacter(parts.weekday))"
    }

    /// `12-01`，记录列表用。
    public var shortTitle: String {
        let p = parts
        return String(format: "%02d-%02d", p.month, p.day)
    }

    /// 相对今天：今天 / 明天 / 昨天 / 3 天后 / 3 天前
    public func relativeTitle(to today: DayKey, calendar: Calendar = .current) -> String {
        let delta = today.days(until: self, calendar: calendar)
        switch delta {
        case 0: return "今天"
        case 1: return "明天"
        case -1: return "昨天"
        default: return delta > 0 ? "\(delta) 天后" : "\(-delta) 天前"
        }
    }

    private static func weekdayCharacter(_ weekday: Int) -> String {
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        let index = (weekday - 1) % 7
        return names[max(0, min(names.count - 1, index))]
    }

    public var description: String { rawValue }

    // MARK: - Comparable / Codable

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let key = DayKey(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: try decoder.singleValueContainer(),
                debugDescription: "不是合法的日期：\(raw)"
            )
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
