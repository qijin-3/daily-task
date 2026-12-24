import Foundation

/// 跨天补每日快照。纯函数，输入旧状态，输出新状态和要落盘的快照。
///
/// 规则（ARCHITECTURE.md §3）：
/// 1. `lastRollover == today` 直接返回，幂等。
/// 2. 没做完的任务原样留在总清单里，不搬进今天。
/// 3. 为 `lastRollover..<today` 之间每个缺快照的日期补一份。
/// 4. `lastRollover = today`。
public enum Rollover {
    public struct Outcome: Equatable {
        public var state: AppState
        public var snapshots: [DaySnapshot]
        public var didRollover: Bool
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
            return Outcome(state: state, snapshots: [], didRollover: false)
        }

        var snapshots: [DaySnapshot] = []
        var day = state.lastRollover
        var guardCounter = 0
        while day < today, guardCounter < maxBackfillDays {
            if !existingSnapshotDays.contains(day) {
                snapshots.append(
                    SnapshotBuilder.snapshot(
                        day: day,
                        tasks: state.tasks,
                        estimated: true,
                        calendar: calendar
                    )
                )
            }
            day = day.adding(days: 1, calendar: calendar)
            guardCounter += 1
        }

        var newState = state
        newState.lastRollover = today

        return Outcome(
            state: newState,
            snapshots: snapshots,
            didRollover: true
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
        estimated: Bool,
        calendar: Calendar = .current
    ) -> DaySnapshot {
        var items: [DaySnapshot.Item] = []

        for task in tasks {
            guard task.focusDate == day else { continue }

            switch task.status {
            case .deleted:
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
                // 当天没做完 → 留在总清单，不再自动排进后面的日子。
                items.append(
                    DaySnapshot.Item(
                        taskId: task.id,
                        title: task.title,
                        group: task.group,
                        projectId: task.projectId,
                        result: .carried
                    )
                )
            }
        }

        items.sort { lhs, rhs in
            if lhs.group != rhs.group { return lhs.group.sortOrder < rhs.group.sortOrder }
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
