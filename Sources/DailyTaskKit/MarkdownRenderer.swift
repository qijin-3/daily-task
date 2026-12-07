import Foundation

/// 生成给人和 agent 看的纯文本文件。
///
/// 格式见 ARCHITECTURE.md §5 和 PRD 的「数据长什么样」：
/// `today.md`、`days/YYYY-MM-DD.md`、`projects/项目名.md`、`SCHEMA.md`。
public enum MarkdownRenderer {
    // MARK: - today.md

    public static func todayDocument(
        day: DayKey,
        tasks: [Task],
        projectNames: [String: String]
    ) -> String {
        let visible = tasks.filter { $0.date == day && $0.status != .deleted }
        let done = visible.filter(\.isDone).count
        var lines: [String] = []
        lines.append("# \(day.rawValue) \(day.weekdayTitle) · 完成 \(done)/\(visible.count)")
        lines.append("")

        for group in TaskGroup.allCases {
            let list = visible
                .filter { $0.group == group }
                .sorted(by: sortRule)
            guard !list.isEmpty else { continue }
            lines.append("## \(group.displayName)")
            for task in list {
                lines.append(line(for: task, projectNames: projectNames))
            }
            lines.append("")
        }

        if visible.isEmpty {
            lines.append("这天没有任务。")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - days/YYYY-MM-DD.md

    public static func dayDocument(snapshot: DaySnapshot, projectNames: [String: String]) -> String {
        var lines: [String] = []
        lines.append("# \(snapshot.date.rawValue) \(snapshot.date.weekdayTitle) · 排了 \(snapshot.planned) 条 · 做完 \(snapshot.done) 条")
        lines.append("")

        if snapshot.items.isEmpty {
            lines.append("这天没有任务。")
            lines.append("")
            return lines.joined(separator: "\n")
        }

        for item in snapshot.items {
            var line = item.result == .done ? "- [x] " : "- [ ] "
            line += item.title
            if let projectId = item.projectId, let name = projectNames[projectId] {
                line += " #\(name)"
            }
            switch item.result {
            case .done:
                break
            case .carried:
                if let to = item.carriedTo {
                    line += " 顺延到 \(to.rawValue)"
                }
                if let days = item.carriedDays, days > 0 {
                    line += "（累计 \(days) 天）"
                }
            case .deleted:
                line += "（已删除）"
            }
            lines.append(line)
        }
        lines.append("")
        if snapshot.estimated == true {
            lines.append("> 这份记录是事后按任务反推的，不是当天的实时状态。")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - projects/项目名.md

    public static func projectDocument(project: Project, tasks: [Task]) -> String {
        let visible = tasks.filter { $0.projectId == project.id && $0.status != .deleted }
        let done = visible.filter(\.isDone).count
        var lines: [String] = []
        lines.append("# \(project.name) · \(visible.count) 条任务 · \(done) 条完成")
        lines.append("")
        if visible.isEmpty {
            lines.append("这个项目下还没有任务。")
            lines.append("")
            return lines.joined(separator: "\n")
        }
        for task in visible.sorted(by: sortRule) {
            var line = task.isDone ? "- [x] " : "- [ ] "
            line += task.title
            line += "（\(task.date.rawValue)）"
            if let carried = task.carriedLabel {
                line += " \(carried)"
            }
            lines.append(line)
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    // MARK: - SCHEMA.md

    public static func schemaDocument() -> String {
        """
        # 今日清单（ZenDay）· 文件说明

        这个目录是「今日清单 ZenDay」同步上来的镜像。本机是唯一正式写入方，agent 只读、只往 `inbox/` 丢新文件。

        ## 文件

        - `state.json`：全部任务和状态，机器读。
        - `today.md`：今天的清单，人和 agent 都方便读。
        - `days/YYYY-MM-DD.md`：那天的计划和完成，只读。
        - `projects/项目名.md`：每个项目一份。
        - `inbox/`：往这里放新任务；App 处理完会移到 `inbox/done/`。

        ## state.json 字段

        - `version`：格式版本，现在是 1。
        - `updatedAt`：最后更新时间，带时区。
        - `lastRollover`：顺延算到哪一天。
        - `device`：哪台机器写的。
        - `projects[]`：`id`、`name`、`createdAt`。
        - `tasks[]`：
          - `id`：固定编号，不会变，指代某一条用它。
          - `title`：标题。
          - `group`：`important`、`normal` 或 `watching`（旧数据里的 `other` 按 `normal` 读）。
          - `projectId`：可空，空表示收集箱。
          - `date`：任务当前所在的那一天；顺延时改这个字段。
          - `originDate`：第一次出现的那一天。
          - `carried`：已经顺延过几次。
          - `status`：`open`、`done`、`deleted`（软删，界面上不显示）。
          - `createdAt` / `doneAt`：时间，带时区；没完成时 `doneAt` 是 null。
          - `source`：`me` 或 `agent`。

        ## 往 inbox 加任务

        文件名带时间戳，避免撞车：`inbox/agent-20261201-2130-8f2a.txt`。

        一行一条：

        ```
        - [重要] 周五前交报销 #日常
        - 回复王工的邮件
        ```

        - `[重要]` / `[关注]` 可选，缺省归「正常」。
        - `#项目名` 可选，项目不存在就自动建。
        - 其余是标题。

        不要直接改 `state.json`：两边同时写会互相覆盖。
        """
    }

    // MARK: - 工具

    static func line(for task: Task, projectNames: [String: String]) -> String {
        var text = task.isDone ? "- [x] " : "- [ ] "
        text += task.title
        if let projectId = task.projectId, let name = projectNames[projectId] {
            text += " #\(name)"
        }
        if let carried = task.carriedLabel {
            text += " \(carried)"
        }
        return text
    }

    static func sortRule(_ lhs: Task, _ rhs: Task) -> Bool {
        if lhs.isDone != rhs.isDone { return !lhs.isDone }
        if lhs.carried != rhs.carried { return lhs.carried > rhs.carried }
        return lhs.createdAt < rhs.createdAt
    }
}
