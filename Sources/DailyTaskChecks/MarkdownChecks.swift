import Foundation
import DailyTaskKit

enum MarkdownChecks {
    static func run() throws {
        todayDocument()
        emptyTodayDocument()
        dayDocumentFromSnapshot()
        emptyDayDocument()
        projectDocument()
        schemaDocument()
    }

    private static func todayDocument() {
        let done = Fixtures.task("回邮件给张总", on: "2026-12-01", group: .important, status: .done, doneAt: Fixtures.date("2026-12-01"))
        let carried = Fixtures.task("交报销单", on: "2026-12-01", group: .important, carried: 2, projectId: "p_daily", id: "t_20261201_0002")
        let plain = Fixtures.task("买牛奶", on: "2026-12-01", group: .normal, id: "t_20261201_0003")
        let watching = Fixtures.task("看看新框架", on: "2026-12-01", group: .watching, id: "t_20261201_0005")
        let deleted = Fixtures.task("不做了", on: "2026-12-01", status: .deleted, id: "t_20261201_0004")
        let tomorrow = Fixtures.task("明天的事", on: "2026-12-02", id: "t_20261202_0001")

        let text = MarkdownRenderer.todayDocument(
            day: Fixtures.day("2026-12-01"),
            tasks: [done, carried, plain, watching, deleted, tomorrow],
            projectNames: ["p_daily": "日常"]
        )

        expect(text.contains("# 2026-12-01 周二 · 完成 1/4"), "today.md 标题要带完成数，实际：\(text.prefix(60))")
        expect(text.contains("## 重点"), "要分组")
        expect(text.contains("## 正常"))
        expect(text.contains("## 关注"), "关注也要有分组")
        expect(text.contains("- [x] 回邮件给张总"), "做完的用 [x]")
        expect(text.contains("- [ ] 交报销单 #日常"), "项目名要写出来")
        expectFalse(text.contains("顺延"), "新版不再写顺延天数")
        expect(text.contains("- [ ] 买牛奶"))
        expectFalse(text.contains("不做了"), "删掉的不该出现在 today.md")
        expectFalse(text.contains("明天的事"), "别的日子的任务不该混进来")

        // 顺序：重点 → 正常 → 关注。
        let importantIndex = text.range(of: "## 重点")?.lowerBound
        let normalIndex = text.range(of: "## 正常")?.lowerBound
        let watchingIndex = text.range(of: "## 关注")?.lowerBound
        expect(importantIndex != nil && normalIndex != nil && watchingIndex != nil
            && importantIndex! < normalIndex! && normalIndex! < watchingIndex!, "分组要按重点、正常、关注排")
    }

    private static func emptyTodayDocument() {
        let text = MarkdownRenderer.todayDocument(
            day: Fixtures.day("2026-12-01"),
            tasks: [],
            projectNames: [:]
        )
        expect(text.contains("# 2026-12-01 周二 · 完成 0/0"))
        expect(text.contains("这天没有任务。"))
    }

    private static func dayDocumentFromSnapshot() {
        let snapshot = DaySnapshot(
            date: Fixtures.day("2026-12-01"),
            planned: 3,
            done: 1,
            items: [
                .init(taskId: "a", title: "回邮件", group: .important, result: .done),
                .init(taskId: "b", title: "交报销单", group: .important, projectId: "p_daily", result: .carried,
                      carriedTo: Fixtures.day("2026-12-02"), carriedDays: 3),
                .init(taskId: "c", title: "不做了", group: .normal, result: .deleted),
            ],
            estimated: true
        )
        let text = MarkdownRenderer.dayDocument(snapshot: snapshot, projectNames: ["p_daily": "日常"])
        expect(text.contains("# 2026-12-01 周二 · 排了 3 条 · 做完 1 条"))
        expect(text.contains("- [x] 回邮件"))
        expect(text.contains("- [ ] 交报销单 #日常"))
        expectFalse(text.contains("顺延"), "新版的日子记录不再写顺延到哪天")
        expect(text.contains("（已删除）"))
        expect(text.contains("事后按任务反推"), "补出来的快照要标出来")
    }

    private static func emptyDayDocument() {
        let snapshot = DaySnapshot(date: Fixtures.day("2026-12-02"), planned: 0, done: 0, items: [])
        let text = MarkdownRenderer.dayDocument(snapshot: snapshot, projectNames: [:])
        expect(text.contains("# 2026-12-02 周三 · 排了 0 条 · 做完 0 条"), "空的那天也要有一份")
        expect(text.contains("这天没有任务。"))
        expectFalse(text.contains("事后按任务反推"), "不是补出来的就不用标")
    }

    private static func projectDocument() {
        let project = Project(id: "p_daily", name: "日常", createdAt: Fixtures.date("2026-11-28"))
        let open = Fixtures.task("交报销单", on: "2026-12-01", carried: 2, projectId: "p_daily")
        let done = Fixtures.task("写周报", on: "2026-11-28", status: .done, projectId: "p_daily", doneAt: Fixtures.date("2026-11-28"), id: "t_20261128_0001")
        let other = Fixtures.task("别的项目", on: "2026-12-01", projectId: "p_other", id: "t_20261201_0009")

        let text = MarkdownRenderer.projectDocument(project: project, tasks: [open, done, other])
        expect(text.contains("# 日常 · 2 条任务 · 1 条完成"))
        expect(text.contains("- [ ] 交报销单（排期 2026-12-01）"))
        expect(text.contains("- [x] 写周报（排期 2026-11-28）"))
        expectFalse(text.contains("别的项目"), "别的项目的任务不该混进来")
    }

    private static func schemaDocument() {
        let text = MarkdownRenderer.schemaDocument()
        for key in ["state.json", "today.md", "days/", "inbox/", "projectId", "focusDate", "carried", "status", "source"] {
            expect(text.contains(key), "SCHEMA.md 要说明 \(key)")
        }
        expect(text.contains("[重点]"), "要写清 agent 怎么加重点任务")
        expect(text.contains("99"), "要写清总清单上限")
        expect(text.contains("3"), "要写清每天重点最多 3 个")
    }
}

enum InboxChecks {
    static func run() throws {
        let files = [
            InboxFile(name: "agent-20261201-2130-8f2a.txt", content: """
            - [重要] 周五前交报销 #日常
            - 回复王工的邮件
            # 这是标题行，不是任务

            - 看那篇文章 #学习
            """),
            InboxFile(name: "agent-20261201-2140-1a2b.txt", content: """
            - 买牛奶
            - #只有项目名
            """),
            InboxFile(name: "note.md", content: "- 不该被处理"),
        ]

        let result = InboxProcessor.parse(files: files)
        expectEqual(result.processedFiles, ["agent-20261201-2130-8f2a.txt", "agent-20261201-2140-1a2b.txt"], "只收 .txt")
        expectEqual(result.tasks.count, 4, "四行能变成任务")
        expectEqual(result.tasks.first?.title, "周五前交报销")
        expectEqual(result.tasks.first?.group, .important)
        expectEqual(result.tasks.first?.projectName, "日常")
        expectEqual(result.tasks.last?.title, "买牛奶")
        expectEqual(result.taskFiles.count, 4, "每条任务都要记得自己来自哪份 inbox 文件")
        expectEqual(result.taskFiles.first, "agent-20261201-2130-8f2a.txt")
        expectEqual(result.rejected.count, 1, "去掉标记和项目名后没内容，才算看不懂")
        expectEqual(result.rejected.first?.line, "- #只有项目名")
        expectEqual(result.rejected.first?.file, "agent-20261201-2140-1a2b.txt")

        expectEqual(
            InboxProcessor.archiveDestination(forFile: "agent-20261201-2130-8f2a.txt", rejected: result.rejected),
            .done
        )
        expectEqual(
            InboxProcessor.archiveDestination(forFile: "agent-20261201-2140-1a2b.txt", rejected: result.rejected),
            .rejected,
            "有看不懂的行就整份挪到 rejected/"
        )

        expectEqual(InboxProcessor.summary(for: result), "agent 加了 4 条，有 1 行没看懂")
        expectEqual(
            InboxProcessor.summary(for: result, added: 3, failed: 1),
            "agent 加了 3 条，有 1 条没加进去，先存到一边了，有 1 行没看懂"
        )
        expectEqual(
            InboxProcessor.archiveDestination(
                forFile: "agent-20261201-2130-8f2a.txt",
                rejected: result.rejected,
                failedFiles: ["agent-20261201-2130-8f2a.txt"]
            ),
            .rejected,
            "因为清单满了没加进去的，也要留在 rejected"
        )
        expectNil(InboxProcessor.summary(for: InboxResult()), "没东西就别提示")

        // 全是标题行、空文件：不报错，也不产生任务。
        let empty = InboxProcessor.parse(files: [InboxFile(name: "empty.txt", content: "\n\n# 标题\n")])
        expect(empty.tasks.isEmpty, "没有任务")
        expect(empty.rejected.isEmpty, "标题行不算看不懂")
        expectEqual(empty.processedFiles, ["empty.txt"], "空文件也要挪走，不然会一直读")
    }
}
