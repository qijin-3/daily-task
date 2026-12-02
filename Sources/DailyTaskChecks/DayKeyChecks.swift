import Foundation
import DailyTaskKit

enum DayKeyChecks {
    static func run() throws {
        // 一天从凌晨 4 点算起：3:59 还算前一天，4:01 算新的一天。
        expectEqual(
            DayKey.today(now: Fixtures.date("2026-12-02", hour: 3), boundaryHour: 4),
            Fixtures.day("2026-12-01"),
            "3:59 应算前一天"
        )
        expectEqual(
            DayKey.today(now: Fixtures.date("2026-12-02", hour: 4), boundaryHour: 4),
            Fixtures.day("2026-12-02"),
            "4:01 应算新的一天"
        )
        expectEqual(
            DayKey.today(now: Fixtures.date("2026-12-02", hour: 23), boundaryHour: 4),
            Fixtures.day("2026-12-02")
        )

        let start = Fixtures.day("2026-12-01")
        expectEqual(start.adding(days: 1).rawValue, "2026-12-02")
        expectEqual(start.adding(days: -1).rawValue, "2026-11-30")
        expectEqual(start.adding(days: 31).rawValue, "2027-01-01")
        expectEqual(start.days(until: Fixtures.day("2026-12-03")), 2)
        expectEqual(Fixtures.day("2026-12-03").days(until: start), -2)
        expectEqual(start.days(until: start), 0)

        expectEqual(Fixtures.day("2026-02-28").adding(days: 1).rawValue, "2026-03-01")
        expectEqual(Fixtures.day("2024-02-28").adding(days: 1).rawValue, "2024-02-29")
        expectEqual(Fixtures.day("2026-12-31").adding(days: 1).rawValue, "2027-01-01")

        expectNil(DayKey(rawValue: "2026-13-01"), "13 月不是合法日期")
        expectNil(DayKey(rawValue: "2026-02-30"), "2 月 30 日不是合法日期")
        expectNil(DayKey(rawValue: "26-12-01"), "年份要四位")
        expectNil(DayKey(rawValue: "2026/12/01"), "分隔符要短横线")
        expectNil(DayKey(rawValue: ""), "空字符串不是日期")
        expectNotNil(DayKey(rawValue: "2026-12-01"), "2026-12-01 是合法日期")

        // 2026-12-01 是周二。
        expectEqual(start.displayTitle, "12月1日 周二")
        expectEqual(start.weekdayTitle, "周二")
        expectEqual(start.shortTitle, "12-01")
        expectEqual(start.relativeTitle(to: start), "今天")
        expectEqual(start.adding(days: 1).relativeTitle(to: start), "明天")
        expectEqual(start.adding(days: -1).relativeTitle(to: start), "昨天")
        expectEqual(start.adding(days: 3).relativeTitle(to: start), "3 天后")
        expectEqual(start.adding(days: -4).relativeTitle(to: start), "4 天前")

        let data = try JSONCoding.encode(start)
        expectEqual(String(decoding: data, as: UTF8.self), "\"2026-12-01\"")
        expectEqual(try JSONCoding.decode(DayKey.self, from: data), start)
    }
}
