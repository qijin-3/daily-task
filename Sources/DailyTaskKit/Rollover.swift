import Foundation

/// 跨天顺延 + 补每日快照。纯函数，输入旧状态，输出新状态和要落盘的快照。
///
/// 规则（ARCHITECTURE.md §3）：
/// 1. `lastRollover == today` 直接返回，幂等。
/// 2. 所有「没做完、日期在今天之前」的任务：`carried += 天数差`，`date = today`。
/// 3. 为 `lastRollover..<today` 之间每个缺快照的日期补一份。
/// 4. `lastRollover = today`。
public enum Rollover {
    public struct Outcome: Equatable {
        public var state: AppState
        public var snapshots: [DaySnapshot]
        public var didRollover: Bool
        /// 这次被顺延的任务条数。
        public var carriedTaskCount: Int
    }

    /// 补快照的上限，防止 lastRollover 被写坏时无限循环。
    private static let maxBackfillDays = 400

    public static func apply(
        state: AppState,
        today: DayKey,
        existingSnapshotDays: Set<DayKey>,
        calendar: Calendar = .current
    ) -> Outcome {
        guard state.lastRollover < today else {
            return Outcome(state: state, snapshots: [], didRollover: false, carriedTaskCount: 0)
        }

        let before = state.tasks
        var carriedCount = 0
        var tasks = before
        for index in tasks.indices {
            let task = tasks[index]
            guard task.status == .open, task.date < today else { continue }
            let delta = task.date.days(until: today, calendar: calendar)
            guard delta > 0 else { continue }
            tasks[index].carried = task.carried + delta
            tasks[index].date = today
            carriedCount += 1
        }

        var snapshots: [DaySnapshot] = []
        var day = state.lastRollover
        var guardCounter = 0
        while day < today, guardCounter < maxBackfillDays {
            if !existingSnapshotDays.contains(day) {
                snapshots.append(
                    SnapshotBuilder.snapshot(
                        day: day,
                        tasks: before,
                        today: today,
                        estimated: true,
                        calendar: calendar
                    )
                )
            }
            day = day.adding(days: 1, calendar: calendar)
            guardCounter += 1
        }

        var newState = state
        newState.tasks = tasks
        newState.lastRollover = today

        return Outcome(
            state: newState,
            snapshots: snapshots,
            didRollover: true,
            carriedTaskCount: carriedCount
        )
    }
}

/// 把某一天的任务算成一份快照。
///
/// 补历史快照时只能反推，`estimated` 标 true，不当成事实（ARCHITECTURE.md §3）。
public enum SnapshotBuilder {
    public static func snapshot(
        day: DayKey,
        tasks: [Task],
        today: DayKey,
        estimated: Bool,
        calendar: Calendar = .current
    ) -> DaySnapshot {
        var items: [DaySnapshot.Item] = []

        for task in tasks {
            guard task.date <= day else { continue }

            switch task.status {
            case .deleted:
                guard task.date == day else { continue }
                items.append(
                    DaySnapshot.Item(
                        taskId: task.id,
                        title: task.title,
                        group: task.group,
                        projectId: task.projectId,
                        result: .deleted
                    )
                )
            case .done:
                // 做完的任务留在它被做完的那一天。
                guard task.date == day else { continue }
                items.append(
                    DaySnapshot.Item(
                        taskId: task.id,
                        title: task.title,
                        group: task.group,
                        projectId: task.projectId,
                        result: .done
                    )
                )
            case .open:
                // 当天没做完 → 顺延走了。累计天数 = 之前顺延过的 + 从这天到今天的差。
                let carriedDays = task.carried + day.days(until: today, calendar: calendar)
                items.append(
                    DaySnapshot.Item(
                        taskId: task.id,
                        title: task.title,
                        group: task.group,
                        projectId: task.projectId,
                        result: .carried,
                        carriedTo: day.adding(days: 1, calendar: calendar),
                        carriedDays: carriedDays
                    )
                )
            }
        }

        items.sort { lhs, rhs in
            if lhs.group != rhs.group { return lhs.group == .important }
            let leftDays = lhs.carriedDays ?? 0
            let rightDays = rhs.carriedDays ?? 0
            if leftDays != rightDays { return leftDays > rightDays }
            return lhs.title < rhs.title
        }

        let done = items.filter { $0.result == .done }.count
        return DaySnapshot(
            date: day,
            planned: items.count,
            done: done,
            items: items,
            estimated: estimated ? true : nil
        )
    }
}
