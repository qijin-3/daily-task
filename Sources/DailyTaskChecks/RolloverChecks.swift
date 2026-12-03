import Foundation
import DailyTaskKit

enum RolloverChecks {
    private static func state(_ tasks: [Task], lastRollover: String) -> AppState {
        AppState(lastRollover: Fixtures.day(lastRollover), device: "test-mac", projects: [], tasks: tasks)
    }

    static func run() throws {
        noRolloverWhenAlreadyDone()
        openTaskCarriedOneDay()
        closedTwoDaysCarriesTwice()
        idempotent()
        doneAndDeletedNotCarried()
        futureUntouched()
        backfillIncludesEmptyDay()
        emptyPeriodStillHasSnapshots()
        existingSnapshotsKept()
        carriedDaysMatchesArchitectureExample()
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
        expectFalse(outcome.didRollover, "同一天不该再顺延")
        expectEqual(outcome.state.tasks.first?.carried, 0)
        expect(outcome.snapshots.isEmpty, "没跨天不该写快照")
    }

    private static func openTaskCarriedOneDay() {
        let task = Fixtures.task("交报销单", on: "2026-12-01", group: .important)
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expect(outcome.didRollover, "跨天了应顺延")
        expectEqual(outcome.carriedTaskCount, 1)
        let moved = outcome.state.tasks.first
        expectEqual(moved?.carried, 1)
        expectEqual(moved?.date, Fixtures.day("2026-12-02"))
        expectEqual(moved?.originDate, Fixtures.day("2026-12-01"))
        expectEqual(outcome.state.lastRollover, Fixtures.day("2026-12-02"))
        expectEqual(moved?.carriedLabel, "顺延 1 天")
    }

    // App 关了两天再开：carried 应该是 2，不是 1。
    private static func closedTwoDaysCarriesTwice() {
        let task = Fixtures.task("看那篇文章", on: "2026-12-01")
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-03"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.state.tasks.first?.carried, 2, "关两天应顺延 2 次")
        expectEqual(outcome.state.tasks.first?.date, Fixtures.day("2026-12-03"))
    }

    // 同一天重复触发：lastRollover 生效，不重复加天数。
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
        expectFalse(second.didRollover, "第二次不该再顺延")
        expectEqual(second.state.tasks.first?.carried, 1, "天数不该重复加")
        expect(second.snapshots.isEmpty, "第二次不该再写快照")
    }

    private static func doneAndDeletedNotCarried() {
        let done = Fixtures.task("买牛奶", on: "2026-12-01", status: .done, doneAt: Fixtures.date("2026-12-01"))
        let deleted = Fixtures.task("不做了", on: "2026-12-01", status: .deleted, id: "t_20261201_0002")
        let outcome = Rollover.apply(
            state: state([done, deleted], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.carriedTaskCount, 0, "勾掉的和删掉的不该顺延")
        expectEqual(outcome.state.tasks.first(where: { $0.title == "买牛奶" })?.date, Fixtures.day("2026-12-01"))
        expectEqual(outcome.state.tasks.first(where: { $0.title == "不做了" })?.date, Fixtures.day("2026-12-01"))
    }

    private static func futureUntouched() {
        let future = Fixtures.task("周五交报销", on: "2026-12-05")
        let outcome = Rollover.apply(
            state: state([future], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        expectEqual(outcome.state.tasks.first?.date, Fixtures.day("2026-12-05"))
        expectEqual(outcome.state.tasks.first?.carried, 0)
    }

    // 每一天都要有一份快照（R12）：中间那天也算这条任务还在清单上。
    private static func backfillIncludesEmptyDay() {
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
        expectEqual(first.items.first?.result, .carried)
        expectEqual(first.items.first?.carriedDays, 2, "从 12-01 到 12-03 累计 2 天")
        expectEqual(first.items.first?.carriedTo?.rawValue, "2026-12-02")

        let second = outcome.snapshots[1]
        expectEqual(second.planned, 1, "中间那天这条任务还在清单上")
        expectEqual(second.done, 0)
        expectEqual(second.items.first?.carriedDays, 1)
        expectEqual(second.items.first?.carriedTo?.rawValue, "2026-12-03")
    }

    // 一条任务都没有的那几天，也要各留一份空记录。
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

    // ARCHITECTURE.md §2.3 的例子：12-01 的快照里，顺延到 12-02、累计 3 天。
    private static func carriedDaysMatchesArchitectureExample() {
        let task = Fixtures.task("交报销单", on: "2026-12-01", group: .important, carried: 2)
        let outcome = Rollover.apply(
            state: state([task], lastRollover: "2026-12-01"),
            today: Fixtures.day("2026-12-02"),
            existingSnapshotDays: []
        )
        let item = outcome.snapshots.first?.items.first
        expectEqual(item?.result, .carried)
        expectEqual(item?.carriedTo?.rawValue, "2026-12-02")
        expectEqual(item?.carriedDays, 3, "文档例子：累计 3 天")
        expectEqual(outcome.state.tasks.first?.carried, 3)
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
            today: Fixtures.day("2026-12-02"),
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
        expectEqual(outcome.state.tasks.first?.date, Fixtures.day("2026-12-03"))
    }
}
