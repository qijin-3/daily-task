import Foundation
import DailyTaskKit

/// 新版「每天先安排」的业务规则：总清单、当天清单、每日重点上限、模糊匹配。
enum PlanChecks {
    private static let root = URL(fileURLWithPath: "/tmp/dailytask-checks-plan")

    private static func makeStore(_ now: String, storage: MemoryStorage = MemoryStorage()) -> TaskStore {
        TaskStore(
            paths: StorePaths(root: root),
            storage: storage,
            now: { Fixtures.date(now, hour: 9) }
        )
    }

    static func run() throws {
        try focusDateMigration()
        try legacyUpgradeKeepsHistoryThenStartsFresh()
        try legacyUpgradeBackfillsBeforeClearing()
        try focusMovesBetweenTodayAndBacklog()
        try todayCommandRoutesToToday()
        try dailyImportantCap()
        try importantUnlimitedOutsideToday()
        try totalOpenLimit()
        try continueYesterdayBringsUnfinished()
        try continueYesterdayCapsImportant()
        try fuzzyMatching()
    }

    private static func focusDateMigration() throws {
        let old = Fixtures.task("旧任务", on: "2026-12-01")
        let encoded = try JSONCoding.encode(old)
        var object = try require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "focusDate")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONCoding.decode(Task.self, from: legacy)
        expectEqual(decoded.focusDate, Fixtures.day("2026-12-01"), "旧数据按它当时所在的那天排进清单")

        var unfocused = Fixtures.task("只在总清单", on: "2026-12-01", focused: false)
        unfocused.focusDate = nil
        let roundTrip = try JSONCoding.decode(Task.self, from: try JSONCoding.encode(unfocused))
        expectNil(roundTrip.focusDate, "focusDate 是 null 时，只在总清单里")
    }

    /// 0.7 及以前：没做完的都被挪到了今天。升级后先把昨天的账补好，
    /// 再把今天没做完的放回总清单，并让今天重新走一次「每天先安排」。
    private static func legacyUpgradeKeepsHistoryThenStartsFresh() throws {
        let storage = MemoryStorage()
        let paths = StorePaths(root: root)
        let openToday = Fixtures.task("今天还挂着的", on: "2026-12-02", id: "t_20261202_0001")
        let doneToday = Fixtures.task(
            "今天做完的", on: "2026-12-02", status: .done,
            doneAt: Fixtures.date("2026-12-02"), id: "t_20261202_0002"
        )
        let future = Fixtures.task("提前排的", on: "2026-12-04", id: "t_20261204_0001")
        let legacy = AppState(
            version: 1,
            lastRollover: Fixtures.day("2026-12-02"),
            tasks: [openToday, doneToday, future]
        )
        var settings = AppSettings()
        settings.lastPlanDay = "2026-12-02"
        try storage.write(try JSONCoding.encode(legacy), to: paths.stateURL)
        try storage.write(try JSONCoding.encode(settings), to: paths.settingsURL)

        let store = makeStore("2026-12-02", storage: storage)
        expectEqual(store.state.version, AppState.currentVersion, "升级后写新版本")
        expectNil(store.task(withID: openToday.id)?.focusDate, "旧版挪到今天的，放回总清单")
        expectEqual(store.task(withID: doneToday.id)?.focusDate, Fixtures.day("2026-12-02"), "今天做完的仍属于今天")
        expectEqual(store.task(withID: future.id)?.focusDate, Fixtures.day("2026-12-04"), "提前排好的不动")
        expectNil(store.settings.lastPlanDay, "今天重新走第一次安排")
        expectEqual(store.tasks(on: Fixtures.day("2026-12-02")).map(\.title), ["今天做完的"])
        expectEqual(store.totalOpenCount, 2, "没做完的还在总清单")
    }

    /// 关着 App 跨天升级：补昨天的快照时，旧任务还在昨天的清单里，不能被先清掉。
    private static func legacyUpgradeBackfillsBeforeClearing() throws {
        let storage = MemoryStorage()
        let paths = StorePaths(root: root)
        let open = Fixtures.task("昨天没做完的", on: "2026-12-01", group: .important, id: "t_20261201_0001")
        let done = Fixtures.task(
            "昨天做完的", on: "2026-12-01", status: .done,
            doneAt: Fixtures.date("2026-12-01"), id: "t_20261201_0002"
        )
        let legacy = AppState(version: 1, lastRollover: Fixtures.day("2026-12-01"), tasks: [open, done])
        try storage.write(try JSONCoding.encode(legacy), to: paths.stateURL)
        let store = makeStore("2026-12-02", storage: storage)

        let snapshot = try require(store.snapshot(for: Fixtures.day("2026-12-01")), "升级时也要补昨天的快照")
        expectEqual(snapshot.planned, 2, "补快照时昨天的未完成项还在")
        expectEqual(snapshot.done, 1)
        expectNil(store.task(withID: open.id)?.focusDate, "补完快照再放回总清单")
    }

    private static func focusMovesBetweenTodayAndBacklog() throws {
        let store = makeStore("2026-12-01")
        let first = try require(store.addTask(text: "交报销单"))
        let second = try require(store.addTask(text: "买牛奶"))
        expectNil(first.focusDate, "新任务只进总清单，不自动排进今天")
        expect(store.tasks(on: Fixtures.day("2026-12-01")).isEmpty, "今天的清单还是空的")

        expect(store.setFocus(first.id, on: Fixtures.day("2026-12-01")), "明确排进今天")
        expectEqual(store.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["交报销单"])

        expect(store.setFocus(second.id, on: nil), "从今天拿掉后还在总清单")
        expectEqual(store.totalOpenCount, 2, "总清单条数不变")

        expect(store.setFocus(second.id, on: Fixtures.day("2026-12-01")), "能再排回今天")
        expectEqual(store.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["交报销单", "买牛奶"])
        expectFalse(store.setFocus(second.id, on: Fixtures.day("2026-11-30")), "过去的日子只读")

        expect(store.setFocus(second.id, on: nil), "再拿掉")
        expectEqual(store.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["交报销单"])
        expectEqual(store.openTasks().count, 2, "拿掉的还在总清单")
    }

    private static func todayCommandRoutesToToday() throws {
        let store = makeStore("2026-12-01")
        let plain = try require(store.addTask(text: "买牛奶"))
        expectNil(plain.focusDate, "没写 @today 仍只进总清单")

        let todayTask = try require(store.addTask(text: "@today 交报销单"))
        expectEqual(todayTask.title, "交报销单", "标题里不能带 @today")
        expectEqual(todayTask.focusDate, Fixtures.day("2026-12-01"), "带了 @today 才直接进今天")
        expectEqual(store.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["交报销单"])
        expectEqual(store.totalOpenCount, 2)

        let future = try require(store.addPlannedTask(text: "@Today 回邮件", on: Fixtures.day("2026-12-03")))
        expectEqual(future.title, "回邮件")
        expectEqual(future.focusDate, Fixtures.day("2026-12-01"), "@today 覆盖提前排的日期")
        expectEqual(future.date, Fixtures.day("2026-12-01"), "加入总清单的日期也按今天算")
        expectNil(
            store.tasks(on: Fixtures.day("2026-12-03")).first { $0.id == future.id },
            "@today 不该提前排到未来那天"
        )

        let important = try require(store.addTask(text: "[重要] 写周报 @today", defaultGroup: .normal))
        expectEqual(important.title, "写周报")
        expectEqual(important.group, .important)
        expectEqual(important.focusDate, Fixtures.day("2026-12-01"))

        expectNil(store.addTask(text: "@today"), "只有命令没有标题就不建")
        expectEqual(store.totalOpenCount, 4)

        let agentParsed = try require(TaskTextParser.parse(line: "@today agent 任务"))
        let agentTask = try require(store.addTask(parsed: agentParsed, source: .agent))
        expectEqual(agentTask.title, "agent 任务", "agent 投递的标题也不带 @today")
        expectEqual(agentTask.focusDate, Fixtures.day("2026-12-01"), "agent 文本写了 @today 也直接进今天")
        expectEqual(store.totalOpenCount, 5)

        expectFalse(
            store.openTasks().contains { $0.title.lowercased().contains("@today") || $0.title.lowercased().contains("＠today") },
            "所有 @today 命令都不能留在标题里"
        )
    }

    /// 每天排进清单的重点最多 3 个；做完一个才腾出位置。
    private static func dailyImportantCap() throws {
        let store = makeStore("2026-12-01")
        let a = try require(store.addPlannedTask(text: "重点 A", defaultGroup: .important, on: Fixtures.day("2026-12-01")))
        _ = try require(store.addPlannedTask(text: "重点 B", defaultGroup: .important, on: Fixtures.day("2026-12-01")))
        _ = try require(store.addPlannedTask(text: "重点 C", defaultGroup: .important, on: Fixtures.day("2026-12-01")))
        expectEqual(store.openImportantCount(on: Fixtures.day("2026-12-01")), 3)

        expectNil(store.addPlannedTask(text: "重点 D", defaultGroup: .important, on: Fixtures.day("2026-12-01")), "今天的第 4 个重点不该排进去")
        expect(store.lastErrorMessage?.contains("最多 3 个") == true, "要说清是每天最多 3 个重点")
        expectNotNil(store.addTask(text: "重点 E", defaultGroup: .important), "只在总清单里的重点不限数量")

        let normal = try require(store.addPlannedTask(text: "正常一条", on: Fixtures.day("2026-12-01")))
        expectFalse(store.setGroup(normal.id, to: .important), "改成重点也要守住上限")
        expectEqual(store.task(withID: normal.id)?.group, .normal)
        expectFalse(store.moveTask(normal.id, toGroup: .important, at: 0), "拖进重点组也要守住上限")
        expectEqual(store.task(withID: normal.id)?.group, .normal)

        store.toggleDone(a.id)
        expect(store.setGroup(normal.id, to: .important), "做完一个重点，就能补一个")
    }

    /// 总清单里的重点不限数量：不同天各 3 个没问题；只在总清单里的也能是重点。
    private static func importantUnlimitedOutsideToday() throws {
        let store = makeStore("2026-12-01")
        for day in ["2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"] {
            expectNotNil(store.addTask(text: "\(day) 重点", defaultGroup: .important, date: Fixtures.day(day)), "不同天可以各排重点")
        }
        for index in 0..<3 {
            _ = try require(store.addTask(text: "今天重点 \(index)", defaultGroup: .important))
        }
        expectEqual(store.state.tasks.filter { $0.group == .important && $0.status == .open }.count, 7, "总清单里的重点不止 3 个")

        let backlog = try require(store.addTask(text: "只在总清单"))
        store.setFocus(backlog.id, on: nil)
        expect(store.setGroup(backlog.id, to: .important), "没排进某天的重点不占每天的 3 个名额")
    }

    /// 总清单最多 99 条未完成；完成一条后能再加。
    private static func totalOpenLimit() throws {
        let store = makeStore("2026-12-01")
        for index in 0..<TaskStore.totalOpenLimit {
            guard store.addTask(text: "事 \(index)") != nil else {
                expect(false, "第 \(index + 1) 条以前都该放得下")
                break
            }
        }
        expectEqual(store.totalOpenCount, TaskStore.totalOpenLimit)
        expectNil(store.addTask(text: "第 100 条"), "到 99 条后不该再加")
        expect(store.lastErrorMessage?.contains("99") == true, "要告诉用户最多 99 条")

        let first = try require(store.state.tasks.first)
        store.deleteTask(first.id)
        expectEqual(store.totalOpenCount, TaskStore.totalOpenLimit - 1)
        expectNotNil(store.addTask(text: "空出位置后又能加"), "删掉一条就能再加一条")
        expectEqual(store.totalOpenCount, TaskStore.totalOpenLimit)
        expectFalse(store.restoreTask(first.id), "满了不能再恢复出第 100 条")
        expect(store.lastErrorMessage?.contains("99") == true, "恢复也要说明最多 99 条")

        let second = try require(store.state.tasks.first { $0.status == .open && $0.id != first.id })
        store.toggleDone(second.id)
        expectNotNil(store.addTask(text: "再空出一个位置"), "完成一条就能再加一条")
        expectFalse(store.toggleDone(second.id), "满了不能把做完的又改回未完成")
        expect(store.lastErrorMessage?.contains("99") == true, "取消完成也要守住 99 条")
    }

    private static func continueYesterdayBringsUnfinished() throws {
        let storage = MemoryStorage()
        let yesterday = makeStore("2026-12-01", storage: storage)
        _ = try require(yesterday.addPlannedTask(text: "重点一", defaultGroup: .important, on: Fixtures.day("2026-12-01")))
        _ = try require(yesterday.addPlannedTask(text: "重点二", defaultGroup: .important, on: Fixtures.day("2026-12-01")))
        let done = try require(yesterday.addPlannedTask(text: "做完的", on: Fixtures.day("2026-12-01")))
        _ = try require(yesterday.addPlannedTask(text: "正常的", on: Fixtures.day("2026-12-01")))
        yesterday.toggleDone(done.id)

        let today = makeStore("2026-12-02", storage: storage)
        let outcome = today.continueYesterdayFocus()
        expectEqual(outcome.moved, 3, "昨天没做完的 3 条带进今天")
        expectEqual(outcome.droppedImportant, 0)
        expectEqual(today.tasks(on: Fixtures.day("2026-12-02")).map(\.title).sorted(), ["正常的", "重点一", "重点二"])
        expectFalse(today.tasks(on: Fixtures.day("2026-12-02")).contains { $0.title == "做完的" }, "做完的不再带来")
        expectEqual(today.totalOpenCount, 3, "还是在同一份总清单里")

        let again = today.continueYesterdayFocus()
        expectEqual(again.moved, 0, "再点一次一键加入不会重复搬")
        expectEqual(again.droppedImportant, 0)
        expectEqual(today.tasks(on: Fixtures.day("2026-12-02")).count, 3)
    }

    private static func continueYesterdayCapsImportant() throws {
        let storage = MemoryStorage()
        let tasks = (1...4).map { index in
            Fixtures.task("昨天的重点 \(index)", on: "2026-12-01", group: .important, id: "t_20261201_000\(index)")
        }
        let state = AppState(lastRollover: Fixtures.day("2026-12-01"), tasks: tasks)
        try storage.write(try JSONCoding.encode(state), to: StorePaths(root: root).stateURL)

        let today = makeStore("2026-12-02", storage: storage)
        let outcome = today.continueYesterdayFocus()
        expectEqual(outcome.moved, 3, "最多只带 3 个重点")
        expectEqual(outcome.droppedImportant, 1, "多出来的留在总清单")
        expectEqual(today.tasks(on: Fixtures.day("2026-12-02")).count, 3)
        expectEqual(today.totalOpenCount, 4, "一条都没丢")
        expectEqual(today.state.tasks.filter { $0.status == .open }.count, 4, "多出来的那个还在总清单里")
    }

    private static func fuzzyMatching() throws {
        let open = Fixtures.task("交报销单", on: "2026-12-01")
        let done = Fixtures.task("交报销单", on: "2026-12-01", status: .done, id: "t_20261201_0002")
        let shorter = Fixtures.task("报销单", on: "2026-12-01", id: "t_20261201_0003")
        let milk = Fixtures.task("买牛奶", on: "2026-12-01", id: "t_20261201_0004")
        let tasks = [open, done, shorter, milk]

        let suggestions = TaskMatcher.suggestions(query: "报销", among: tasks)
        expectEqual(suggestions.map(\.id), [shorter.id, open.id], "开头相同排前面，已完成的不要")
        expectEqual(TaskMatcher.score(query: "报销", candidate: "交报销单"), 60)
        expectEqual(TaskMatcher.score(query: "报销", candidate: "报销单"), 80)
        expectEqual(TaskMatcher.score(query: "交单", candidate: "交报销单"), 40, "按顺序出现的字也算模糊相似")
        expectNil(TaskMatcher.score(query: "", candidate: "买牛奶"), "空查询不算匹配")
        expectNil(TaskMatcher.score(query: "牛奶", candidate: ""), "空标题不算匹配")

        expectEqual(TaskMatcher.exactMatch(query: " 交 报 销 单 ", among: tasks)?.id, open.id)
        expectNil(TaskMatcher.exactMatch(query: "报销", among: tasks), "只是相似，不算完全同名")
        expectNil(TaskMatcher.exactMatch(query: "交报销单", among: [done]), "完全同名的已完成项不提示")
        expectEqual(TaskMatcher.normalize(" 买 牛奶！"), "买牛奶")
    }
}
