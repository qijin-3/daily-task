import Foundation
import DailyTaskKit

enum ReminderChecks {
    static func run() throws {
        let today = Fixtures.day("2026-12-01")
        let counts: [DayKey: Int] = [
            today: 3,
            today.adding(days: 1): 2,
            today.adding(days: 2): 0,
        ]
        let plans = ReminderPlanner.plans(today: today, openCounts: counts, hour: 21, minute: 0)

        expectEqual(plans.count, 7, "默认排未来 7 天")
        expectEqual(plans.first?.day, today)
        expectEqual(plans.first?.hour, 21)
        expectEqual(plans.first?.minute, 0)
        expectEqual(plans.first?.text, "今天还有 3 件事没做完 · 要不要更新一下清单？")
        expectEqual(plans[1].text, "明天有 2 件事排着 · 要不要更新一下清单？")
        expectEqual(plans[2].text, "12月3日 周四还没有安排 · 要不要更新一下清单？")

        // 数量是排的时候算好的；哪天算不出来就不带数字。
        let none = ReminderPlanner.plans(today: today, openCounts: [:], hour: 20, minute: 30)
        expectEqual(none.first?.text, "今天没有剩下的事 · 要不要更新一下清单？")
        expectEqual(none.first?.hour, 20)
        expectEqual(none.first?.minute, 30)
        expectEqual(none.map(\.day.rawValue), (0..<7).map { today.adding(days: $0).rawValue })

        // 新版：还没进入今天时，不把「没安排」说成「都做完了」。
        let unplanned = ReminderPlanner.plans(
            today: today,
            openCounts: [:],
            hour: 21,
            minute: 0,
            plannedToday: false
        )
        expectEqual(unplanned.first?.text, "今天还没有安排 · 要不要更新一下清单？")

        // 一天的边界：0 点排到 23:59 也不跨天。
        let late = ReminderPlanner.plans(today: today, openCounts: counts, hour: 23, minute: 59)
        expectEqual(late.first?.hour, 23)
        expectEqual(late.first?.minute, 59)

        expectEqual(ReminderPlanner.plans(today: today, openCounts: counts, hour: 21, minute: 0, days: 0).count, 0)

        // 只数还没做完的。
        let open = Fixtures.task("没做完", on: "2026-12-01")
        let done = Fixtures.task("做完了", on: "2026-12-01", status: .done, doneAt: Fixtures.date("2026-12-01"), id: "t_20261201_0002")
        let deleted = Fixtures.task("删了", on: "2026-12-01", status: .deleted, id: "t_20261201_0003")
        let otherDay = Fixtures.task("明天", on: "2026-12-02", id: "t_20261202_0001")
        expectEqual(ReminderPlanner.openCount(on: today, tasks: [open, done, deleted, otherDay]), 1)
    }
}
