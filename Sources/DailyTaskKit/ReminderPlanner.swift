import Foundation

/// 一条待排的晚间提醒。
public struct ReminderPlan: Equatable, Sendable {
    public var day: DayKey
    public var hour: Int
    public var minute: Int
    /// 通知正文（数量是排的时候算好的，不是响的时候算的）。
    public var text: String

    public init(day: DayKey, hour: Int, minute: Int, text: String) {
        self.day = day
        self.hour = hour
        self.minute = minute
        self.text = text
    }
}

/// 算未来几天各排一条什么通知。
///
/// 数量是「排通知时」算的（ARCHITECTURE.md §6）：算不出来就不带数字，只说要不要更新清单。
public enum ReminderPlanner {
    public static let subtitle = "要不要更新一下清单？"
    public static let defaultDays = 7

    public static func plans(
        today: DayKey,
        openCounts: [DayKey: Int],
        hour: Int,
        minute: Int,
        days: Int = defaultDays,
        plannedToday: Bool = true,
        calendar: Calendar = .current
    ) -> [ReminderPlan] {
        guard days > 0 else { return [] }
        return (0..<days).map { offset in
            let day = today.adding(days: offset, calendar: calendar)
            let count = openCounts[day] ?? 0
            return ReminderPlan(
                day: day,
                hour: hour,
                minute: minute,
                text: text(
                    for: day,
                    offset: offset,
                    count: count,
                    today: today,
                    plannedToday: plannedToday,
                    calendar: calendar
                )
            )
        }
    }

    static func text(
        for day: DayKey,
        offset: Int,
        count: Int,
        today: DayKey,
        plannedToday: Bool,
        calendar: Calendar = .current
    ) -> String {
        let head: String
        switch offset {
        case 0:
            if count > 0 {
                head = "今天还有 \(count) 件事没做完"
            } else {
                head = plannedToday ? "今天没有剩下的事" : "今天还没有安排"
            }
        case 1:
            head = count > 0 ? "明天有 \(count) 件事排着" : "明天还没有安排"
        default:
            let name = day.displayTitle
            head = count > 0 ? "\(name)有 \(count) 件事排着" : "\(name)还没有安排"
        }
        return "\(head) · \(subtitle)"
    }

    /// 某天还没做完的条数（排通知用）。
    public static func openCount(on day: DayKey, tasks: [Task]) -> Int {
        tasks.filter { $0.focusDate == day && $0.status == .open }.count
    }
}
