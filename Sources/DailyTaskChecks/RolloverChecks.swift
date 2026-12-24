import Foundation
import DailyTaskKit

enum RolloverChecks {
    private static func state(_ tasks: [Task], lastRollover: String) -> AppState {
        AppState(lastRollover: Fixtures.day(lastRollover), device: "test-mac", projects: [], tasks: tasks)
    }

    static func run() throws {
        noRolloverWhenAlreadyDone()
        unfinishedStaysInBacklog()
        unfocusedNotInSnapshot()
        idempotent()
        doneAndDeletedKeepTheirStatus()
        futureUntouched()
        backfillOnlyOnThePlannedDay()
        emptyPeriodStillHasSnapshots()
        existingSnapshotsKept()
        snapshotHasNoCarryFields()
        snapshotCounts()
        importantGroupFirst()
        clockBackwardsDoesNothing()
    }

    private static func noRolloverWhenAlreadyDone() {
        let task = Fixtures.task("买牛奶", on: "2026-12-01")
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-01"),
            existingSnapshotDays: []
        )
        expectFalse(outcome.didRollover, "同一天不该再算一次")
        expect(outcome.snapshots.isEmpty, "没跨天不该写快照")
    }

    /// 新版：没做完的不搬进今天，也不改它的天数。
    private static func unfinishedStaysInBacklog() {
        let task = Fixtures.task("交报销单", on: "2026-12-01", group: .important)
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expect(outcome.didRollover, "跨天了要补快照")
        let kept = outcome.state.tasks.first
        expectEqual(kept?.date, Fixtures.day("2026-12-01"), "加入清单的日子不变")
        expectEqual(kept?.focusDate, Fixtures.day("2026-12-01"), "不再自动排进今天")
        expectEqual(kept?.carried, 0, "不再累计顺延天数")
        expectEqual(kept?.status, .open, "还没做完")
        expectEqual(outcome.state.lastRollover, Fixtures.day("2026-12-02"))
    }

    /// 只在总清单里、没排进某天的，不该出现在任何一天的记录里。
    private static func unfocusedNotInSnapshot() {
        let task = Fixtures.task("只在总清单", on: "2026-12-01", focused: false)
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.snapshots.first?.planned, 0, "没排进那天就不算那天的事")
        expect(outcome.snapshots.first?.items.isEmpty == true, "记录里不该有它")
    }

    private static func idempotent() {
        let task = Fixtures.task("买牛奶", on: "2026-12-01")
        let first = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        let second = Rollover.apply(
            state: first.state,
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: Set(first.snapshots.map(\.date))
        )
        expectFalse(second.didRollover, "第二次不该再补")
        expectEqual(second.state.tasks.first?.focusDate, Fixtures.day("2026-12-01"))
        expect(second.snapshots.isEmpty, "第二次不该再写快照")
    }

    private static func doneAndDeletedKeepTheirStatus() {
        let done = Fixtures.task("买牛奶", on: "2026-12-01", status: .done, doneAt: Fixtures.date("2026-12-01"))
        let deleted = Fixtures.task("不做了", on: "2026-12-01", status: .deleted, id: "t_20261201_0002")
        let outcome = Rollover.apply(
            state: state([done, deleted], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.state.tasks.first(where: { $0.title == "买牛奶" })?.status, .done)
        expectEqual(outcome.state.tasks.first(where: { $0.title == "不做了" })?.status, .deleted)
        expectEqual(outcome.snapshots.first?.done, 1, "做完的照常记一笔")
    }

    private static func futureUntouched() {
        let future = Fixtures.task("周五交报销", on: "2026-12-05")
        let outcome = Rollover.apply(
            state: state([future], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.state.tasks.first?.focusDate, Fixtures.day("2026-12-05"))
        expectEqual(outcome.state.tasks.first?.carried, 0)
    }

    /// 关了两天再开：每一天都留一份空记录，任务只在它排过的那一天出现。
    private static func backfillOnlyOnThePlannedDay() {
        let task = Fixtures.task("交报销单", on: "2026-12-01")
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-03"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.snapshots.map(\.date.rawValue), ["2026-12-01", "2026-12-02"])

        let first = outcome.snapshots[0]
        expectEqual(first.planned, 1)
        expectEqual(first.done, 0)
        expectEqual(first.estimated, true, "补出来的快照要标 estimated")
        expectEqual(first.items.first?.result, .carried, "没做完")
        expectNil(first.items.first?.carriedTo, "不再写顺延去了哪天")
        expectNil(first.items.first?.carriedDays, "不再累计顺延天数")

        let second = outcome.snapshots[1]
        expectEqual(second.planned, 0, "第二天它没被自动排进来")
        expect(second.items.isEmpty, "不在第二天的记录里")
    }

    private static func emptyPeriodStillHasSnapshots() {
        let outcome = Rollover.apply(
            state: state([], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-03"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.snapshots.map(\.date.rawValue), ["2026-12-01", "2026-12-02"])
        for snapshot in outcome.snapshots {
            expectEqual(snapshot.planned, 0, "没任务的那天计划 0")
            expectEqual(snapshot.done, 0)
            expect(snapshot.items.isEmpty, "没任务的那天没有条目")
            expectEqual(snapshot.estimated, true)
        }
    }

    private static func existingSnapshotsKept() {
        let task = Fixtures.task("买牛奶", on: "2026-12-01")
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-03"),
            existingSnapshotDays: [Fixtures.day("2026-12-01")]
        )
        expectEqual(outcome.snapshots.map(\.date.rawValue), ["2026-12-02"], "已有快照不该被覆盖")
    }

    private static func snapshotHasNoCarryFields() {
        let task = Fixtures.task("交报销单", on: "2026-12-01", group: .important, carried: 2)
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        let item = outcome.snapshots.first?.items.first
        expectEqual(item?.result, .carried)
        expectNil(item?.carriedTo, "新版快照不写 carriedTo")
        expectNil(item?.carriedDays, "新版快照不写 carriedDays")
        expectEqual(outcome.state.tasks.first?.carried, 2, "旧数据里的 carried 原样保留")
    }

    private static func snapshotCounts() {
        let done = Fixtures.task("回邮件", on: "2026-12-01", status: .done, doneAt: Fixtures.date("2026-12-01"))
        let second = Fixtures.task("买牛奶", on: "2026-12-01", status: .done, doneAt: Fixtures.date("2026-12-01"), id: "t_20261201_0002")
        let open = Fixtures.task("交报销单", on: "2026-12-01", id: "t_20261201_0003")
        let outcome = Rollover.apply(
            state: state([done, second, open], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        let snapshot = outcome.snapshots[0]
        expectEqual(snapshot.planned, 3, "排了 3 条")
        expectEqual(snapshot.done, 2, "做完 2 条")
        expectEqual(snapshot.items.filter { $0.result == .done }.count, 2)
        expectEqual(snapshot.items.filter { $0.result == .carried }.count, 1)
    }

    private static func importantGroupFirst() {
        let other = Fixtures.task("买牛奶", on: "2026-12-01", group: .normal)
        let important = Fixtures.task("交报销单", on: "2026-12-01", group: .important, id: "t_20261201_0002")
        let snapshot = SnapshotBuilder.snapshot(
            day: Fixtures.day("2026-12-01"),
            tasks: [other, important],
            estimated: false
        )
        expectEqual(snapshot.items.first?.group, .important)
        expectNil(snapshot.estimated, "不是补出来的快照不该标 estimated")
    }

    private static func clockBackwardsDoesNothing() {
        let task = Fixtures.task("买牛奶", on: "2026-12-03")
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-03"),
            today: Fixtures.day("2026-12-01"),
            existingSnapshotDays: []
        )
        expectFalse(outcome.didRollover, "系统时间往回调不该乱动数据")
        expectEqual(outcome.state.tasks.first?.focusDate, Fixtures.day("2026-12-03"))
    }
}
