import Foundation
import DailyTaskKit

enum StoreChecks {
    private static let root = URL(fileURLWithPath: "/tmp/dailytask-checks")

    static func run() throws {
        try addedTaskSurvivesRestart()
        try toggleDonePersists()
        try stateFileShape()
        try softDelete()
        try rolloverOnDayChange()
        try rolloverWritesSnapshot()
        try fourAMBoundary()
        try pastDaysReadOnly()
        try futureCanBePlanned()
        try groupChange()
        try projectFromParsedLine()
        try projectChange()
        try updateTextOnly()
        try importantPrefixWins()
        try hideCompletedSurvivesRestart()
        try settingsFileWritten()
        try webdavSyncSettings()
        try watchingNotCounted()
        try importantLimit()
        try menuBarCountMode()
        try emptyInputIgnored()
        try sorting()
        try manualOrder()
        try recentDaysAndProgress()
        try realDiskRoundTrip()
        try snapshotIsReadOnlyOnDisk()
    }

    private static func makeStore(_ now: String, hour: Int = 9, storage: MemoryStorage = MemoryStorage()) -> TaskStore {
        TaskStore(
            paths: StorePaths(root: root),
            storage: storage,
            now: { Fixtures.date(now, hour: hour) }
        )
    }

    // MARK: - 落盘与重启

    private static func addedTaskSurvivesRestart() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let task = try require(store.addTask(text: "买牛奶"), "加一条任务")
        expectEqual(task.title, "买牛奶")
        expectEqual(task.group, .normal, "默认归正常")
        expectEqual(task.date, Fixtures.day("2026-12-01"))

        let restarted = makeStore("2026-12-01", storage: storage)
        expectEqual(restarted.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["买牛奶"], "重启后还在")
    }

    private static func toggleDonePersists() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let task = try require(store.addTask(text: "买牛奶"))
        store.toggleDone(task.id)

        let restarted = makeStore("2026-12-01", storage: storage)
        let reloaded = try require(restarted.task(withID: task.id))
        expectEqual(reloaded.status, .done)
        expectNotNil(reloaded.doneAt, "勾掉要有完成时间")

        restarted.toggleDone(task.id)
        let reopened = try require(makeStore("2026-12-01", storage: storage).task(withID: task.id))
        expectEqual(reopened.status, .open, "再点一下取消完成")
        expectNil(reopened.doneAt, "取消完成要清掉完成时间")
    }

    private static func stateFileShape() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        _ = store.addTask(text: "交报销单 #日常", defaultGroup: .important)
        let data = try require(storage.read(StorePaths(root: root).stateURL), "state.json 应该写出来")
        let text = String(decoding: data, as: UTF8.self)

        for key in ["\"version\"", "\"updatedAt\"", "\"lastRollover\"", "\"device\"", "\"projects\"", "\"tasks\""] {
            expect(text.contains(key), "state.json 缺字段 \(key)")
        }
        for key in ["\"id\"", "\"title\"", "\"group\"", "\"projectId\"", "\"date\"", "\"originDate\"",
                    "\"carried\"", "\"status\"", "\"createdAt\"", "\"doneAt\"", "\"source\""] {
            expect(text.contains(key), "任务缺字段 \(key)")
        }
        expect(text.contains("\"doneAt\" : null"), "没做完的任务 doneAt 写成 null")
        expect(text.contains("\"group\" : \"important\""), "分组存成英文枚举")
        expect(text.contains("\"source\" : \"me\""), "来源存成英文枚举")
        // 时间带时区，人也能读。
        expect(text.contains("T") && (text.contains("+") || text.contains("Z")), "时间要带时区")
    }

    private static func softDelete() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let task = try require(store.addTask(text: "买牛奶"))
        store.deleteTask(task.id)

        expect(store.tasks(on: Fixtures.day("2026-12-01")).isEmpty, "删掉的不该再显示")
        let restarted = makeStore("2026-12-01", storage: storage)
        expectEqual(restarted.task(withID: task.id)?.status, .deleted, "删除是软删，数据留着")

        restarted.restoreTask(task.id)
        expectEqual(makeStore("2026-12-01", storage: storage).tasks(on: Fixtures.day("2026-12-01")).count, 1)
    }

    // MARK: - 顺延

    private static func rolloverOnDayChange() throws {
        let storage = MemoryStorage()
        let yesterday = makeStore("2026-12-01", hour: 22, storage: storage)
        let task = try require(yesterday.addTask(text: "交报销单"))

        let today = makeStore("2026-12-02", storage: storage)
        let moved = try require(today.task(withID: task.id))
        expectEqual(moved.date, Fixtures.day("2026-12-02"))
        expectEqual(moved.carried, 1)
        expectEqual(moved.carriedLabel, "顺延 1 天")
        expectEqual(today.today, Fixtures.day("2026-12-02"))
    }

    private static func rolloverWritesSnapshot() throws {
        let storage = MemoryStorage()
        let yesterday = makeStore("2026-12-01", hour: 22, storage: storage)
        _ = yesterday.addTask(text: "回邮件")
        let done = try require(yesterday.addTask(text: "买牛奶"))
        yesterday.toggleDone(done.id)
        _ = yesterday.addTask(text: "交报销单")

        let today = makeStore("2026-12-02", storage: storage)
        let snapshot = try require(today.snapshot(for: Fixtures.day("2026-12-01")), "昨天应该有一份快照")
        expectEqual(snapshot.planned, 3)
        expectEqual(snapshot.done, 1)
        expectEqual(snapshot.items.filter { $0.result == .carried }.count, 2)
        expectEqual(today.snapshotDays().map(\.rawValue), ["2026-12-01"])
    }

    private static func fourAMBoundary() throws {
        let storage = MemoryStorage()
        let lateNight = makeStore("2026-12-02", hour: 1, storage: storage)
        let task = try require(lateNight.addTask(text: "凌晨记的事"))
        expectEqual(task.date, Fixtures.day("2026-12-01"), "凌晨 1 点还算前一天")
        expectEqual(lateNight.today, Fixtures.day("2026-12-01"))
    }

    private static func pastDaysReadOnly() throws {
        let store = makeStore("2026-12-01")
        expectNil(store.addTask(text: "补记昨天", date: Fixtures.day("2026-11-30")), "过去不该能加")
        expectNotNil(store.lastErrorMessage, "要给出人话提示")
    }

    private static func futureCanBePlanned() throws {
        let store = makeStore("2026-12-01")
        let task = try require(store.addTask(text: "周五交报销", date: Fixtures.day("2026-12-04")))
        expectEqual(task.date, Fixtures.day("2026-12-04"))
        expect(store.tasks(on: Fixtures.day("2026-12-01")).isEmpty, "提前排的不该出现在今天")
        expectEqual(store.tasks(on: Fixtures.day("2026-12-04")).count, 1)
    }

    // MARK: - 分组与项目

    private static func groupChange() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let task = try require(store.addTask(text: "买牛奶"))
        store.setGroup(task.id, to: .important)
        expectEqual(makeStore("2026-12-01", storage: storage).task(withID: task.id)?.group, .important)
    }

    private static func projectFromParsedLine() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)

        // 界面输入不再从 # 里认项目：整行都是标题。
        let plain = try require(store.addTask(text: "确认周五的场地 #活动"))
        expectEqual(plain.title, "确认周五的场地 #活动", "输入框不解析 #")
        expectNil(plain.projectId, "输入框不该自动建项目")
        expectEqual(store.state.projects.count, 0)

        // agent 走 parsed，仍然认 # 项目名。
        let parsed = try require(TaskTextParser.parse(line: "订场地 #活动"))
        let task = try require(store.addTask(parsed: parsed))
        expectEqual(task.title, "订场地")
        expectEqual(store.projectName(for: task.projectId), "活动")
        expectEqual(store.state.projects.count, 1)
    }

    private static func projectChange() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let task = try require(store.addTask(text: "确认场地"))
        let projectId = try require(store.addProject(named: "活动")?.id)
        store.setProject(task.id, to: projectId)

        // 收回收集箱。
        store.setProject(task.id, to: nil)
        expectNil(makeStore("2026-12-01", storage: storage).task(withID: task.id).flatMap { $0.projectId }, "收回后要落盘")

        // 挪回项目。
        store.setProject(task.id, to: projectId)
        expectEqual(makeStore("2026-12-01", storage: storage).task(withID: task.id)?.projectId, projectId, "挪回后要落盘")
    }

    private static func updateTextOnly() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let projectId = try require(store.addProject(named: "活动")?.id)
        let task = try require(store.addTask(text: "订场地"))
        store.setProject(task.id, to: projectId)

        // 编辑标题只改标题，不碰项目。
        expect(store.updateText(task.id, title: "订周五的场地 #日常"))
        let reloaded = makeStore("2026-12-01", storage: storage).task(withID: task.id)
        expectEqual(reloaded?.title, "订周五的场地 #日常", "标题原样保存，不解析 #")
        expectEqual(reloaded?.projectId, projectId, "项目不受标题影响")

        // 空标题不改。
        expect(!store.updateText(task.id, title: "   "), "空标题不该生效")
        expectEqual(makeStore("2026-12-01", storage: storage).task(withID: task.id)?.title, "订周五的场地 #日常")
    }

    private static func importantPrefixWins() throws {
        let store = makeStore("2026-12-01")
        let task = try require(store.addTask(text: "[重要] 交报销单", defaultGroup: .normal))
        expectEqual(task.group, .important)
    }

    // MARK: - 显示开关

    private static func hideCompletedSurvivesRestart() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        expectFalse(store.settings.hideCompleted, "默认显示已完成")
        store.setHideCompleted(true)
        expect(makeStore("2026-12-01", storage: storage).settings.hideCompleted, "重启后还记得")
    }

    private static func settingsFileWritten() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        store.updateSettings { $0.reminderHour = 20; $0.reminderMinute = 30 }
        let data = try require(storage.read(StorePaths(root: root).settingsURL), "settings.json 应该写出来")
        let text = String(decoding: data, as: UTF8.self)
        expect(text.contains("\"reminderHour\""), "设置里要有提醒小时")
        expectEqual(makeStore("2026-12-01", storage: storage).settings.reminderTimeText, "20:30")
    }

    /// 旧版 settings.json 没有同步方式和间隔，要能按默认值读出来。
    private static func webdavSyncSettings() throws {
        let legacy = #"{"server":"https://example.com/dav/","account":"me","directory":"清单","enabled":true,"hasPassword":true}"#
        let webdav = try JSONCoding.decode(WebDAVSettings.self, from: Data(legacy.utf8))
        expectEqual(webdav.syncMode, .automatic, "旧设置默认自动同步")
        expectEqual(webdav.intervalMinutes, 10, "旧设置默认 10 分钟")
        expectEqual(webdav.server, "https://example.com/dav/")

        let scheduled = WebDAVSettings(syncMode: .scheduled, intervalMinutes: 30)
        let roundTrip = try JSONCoding.encode(scheduled)
        let decoded = try JSONCoding.decode(WebDAVSettings.self, from: roundTrip)
        expectEqual(decoded.syncMode, .scheduled)
        expectEqual(decoded.intervalMinutes, 30)

        expectEqual(WebDAVSettings(intervalMinutes: 5000).intervalMinutes, 1440, "间隔最多一天")
        expectEqual(WebDAVSettings(intervalMinutes: 0).intervalMinutes, 1, "间隔最少 1 分钟")
    }

    /// 关注不统计进 0/N。
    private static func watchingNotCounted() throws {
        let store = makeStore("2026-12-01")
        _ = try require(store.addTask(text: "正常一条"))
        _ = try require(store.addTask(text: "关注一条", defaultGroup: .watching))
        _ = try require(store.addTask(text: "重要一条", defaultGroup: .important))
        expectEqual(store.progress(on: Fixtures.day("2026-12-01")).total, 2, "关注不算进总数")
        expectEqual(store.progress(on: Fixtures.day("2026-12-01")).done, 0)
    }

    /// 重要任务上限：超了不让加，也不让改上去；做完一条腾出位置。
    private static func importantLimit() throws {
        let store = makeStore("2026-12-01")
        store.updateSettings { $0.importantLimit = 2 }
        _ = try require(store.addTask(text: "重要 A", defaultGroup: .important))
        _ = try require(store.addTask(text: "重要 B", defaultGroup: .important))

        expectNil(store.addTask(text: "重要 C", defaultGroup: .important), "超过上限不该加进去")
        expect(store.lastErrorMessage?.contains("重要任务太多") ?? false, "要提示重要任务太多")

        let normal = try require(store.addTask(text: "普通一条"))
        expectFalse(store.setGroup(normal.id, to: .important), "满了不该能改成重要")
        expectEqual(store.task(withID: normal.id)?.group, .normal)

        let first = try require(store.state.tasks.first { $0.group == .important })
        store.toggleDone(first.id)
        expect(store.setGroup(normal.id, to: .important), "做完一条后应该能改上去")
    }

    /// 菜单栏数字：旧开关能迁移，新模式能往返。
    private static func menuBarCountMode() throws {
        let off = try JSONCoding.decode(AppSettings.self, from: Data(#"{"showMenuBarCount":false}"#.utf8))
        expectEqual(off.menuBarCountMode, .hidden, "旧的关闭开关 → 不显示")
        let on = try JSONCoding.decode(AppSettings.self, from: Data(#"{"showMenuBarCount":true}"#.utf8))
        expectEqual(on.menuBarCountMode, .progress, "旧的打开开关 → 完成/总数")

        let settings = AppSettings(menuBarCountMode: .remaining)
        let data = try JSONCoding.encode(settings)
        let decoded = try JSONCoding.decode(AppSettings.self, from: data)
        expectEqual(decoded.menuBarCountMode, .remaining, "只显示未完成要能存下来")
    }

    // MARK: - 输入

    private static func emptyInputIgnored() throws {
        let store = makeStore("2026-12-01")
        expectNil(store.addTask(text: "   "), "空白输入不该变成任务")
        expect(store.tasks(on: Fixtures.day("2026-12-01")).isEmpty, "空白输入后清单还是空的")
    }

    private static func sorting() throws {
        let storage = MemoryStorage()
        let day1 = makeStore("2026-12-01", hour: 22, storage: storage)
        _ = day1.addTask(text: "拖很久")

        // 跨一天：拖很久顺延 1 次；新加的一条没顺延，排在后面。
        let day2 = makeStore("2026-12-02", storage: storage)
        _ = day2.addTask(text: "新加的")
        let sorted = day2.tasks(on: Fixtures.day("2026-12-02"))
        expectEqual(sorted.map(\.title), ["拖很久", "新加的"], "顺延多的排前面")

        let done = try require(day2.tasks(on: Fixtures.day("2026-12-02")).first)
        day2.toggleDone(done.id)
        let after = day2.tasks(on: Fixtures.day("2026-12-02"))
        expectEqual(after.last?.title, "拖很久", "做完的排最后")
    }

    /// 新任务排在本组末尾；拖动可以改顺序。
    private static func manualOrder() throws {
        let storage = MemoryStorage()
        let store = makeStore("2026-12-01", storage: storage)
        let a = try require(store.addTask(text: "一"))
        let b = try require(store.addTask(text: "二"))
        let c = try require(store.addTask(text: "三"))
        expectEqual(store.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["一", "二", "三"], "新任务排末尾")

        // 把「三」拖到最前面。
        store.moveTask(c.id, toGroup: .normal, at: 0)
        expectEqual(store.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["三", "一", "二"], "拖动后排到最前")

        // 重启后顺序还在。
        let restarted = makeStore("2026-12-01", storage: storage)
        expectEqual(restarted.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["三", "一", "二"], "顺序要落盘")

        // 拖到另一组 = 改重要性。
        restarted.moveTask(a.id, toGroup: .important, at: 0)
        let important = restarted.tasks(on: Fixtures.day("2026-12-01")).filter { $0.group == .important }
        expectEqual(important.map(\.title), ["一"], "拖进重要组")
        let other = restarted.tasks(on: Fixtures.day("2026-12-01")).filter { $0.group == .normal }
        expectEqual(other.map(\.title), ["三", "二"], "原组剩下两条")
        _ = b
    }

    private static func recentDaysAndProgress() throws {
        let store = makeStore("2026-12-03")
        let first = try require(store.addTask(text: "一"))
        _ = store.addTask(text: "二")
        store.toggleDone(first.id)
        expectEqual(store.recentDays(3).map(\.rawValue), ["2026-12-01", "2026-12-02", "2026-12-03"])
        let progress = store.progress(on: Fixtures.day("2026-12-03"))
        expectEqual(progress.done, 1)
        expectEqual(progress.total, 2)
    }

    // MARK: - 真磁盘

    /// 用真实文件系统跑一遍：临时文件 + rename 之后，重启读回来一模一样。
    private static func realDiskRoundTrip() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dailytask-disk-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = StorePaths(root: directory)
        let storage = LocalFileStorage()

        let store = TaskStore(paths: paths, storage: storage, now: { Fixtures.date("2026-12-01", hour: 9) })
        let daily = try require(store.addProject(named: "日常")?.id)
        let task = try require(store.addTask(text: "写进磁盘", defaultGroup: .important))
        store.setProject(task.id, to: daily)
        store.toggleDone(task.id)

        expect(FileManager.default.fileExists(atPath: paths.stateURL.path), "state.json 要真的写到磁盘")
        expect(FileManager.default.fileExists(atPath: paths.settingsURL.path) == false, "没改设置就不该写 settings.json")

        let reopened = TaskStore(paths: paths, storage: LocalFileStorage(), now: { Fixtures.date("2026-12-01", hour: 10) })
        let reloaded = try require(reopened.task(withID: task.id), "重启后要能读回任务")
        expectEqual(reloaded.title, "写进磁盘")
        expectEqual(reloaded.group, .important)
        expectEqual(reloaded.status, .done)

        // 临时文件不该留在目录里。
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix(".") }
        expect(leftovers.isEmpty, "不该留下临时文件：\(leftovers)")
    }

    /// 每日快照落盘后是只读的：再读一次内容不变。
    private static func snapshotIsReadOnlyOnDisk() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dailytask-snapshot-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = StorePaths(root: directory)

        let yesterday = TaskStore(
            paths: paths,
            storage: LocalFileStorage(),
            now: { Fixtures.date("2026-12-01", hour: 22) }
        )
        _ = yesterday.addTask(text: "回邮件")
        _ = yesterday.addTask(text: "交报销单")

        let today = TaskStore(
            paths: paths,
            storage: LocalFileStorage(),
            now: { Fixtures.date("2026-12-02", hour: 9) }
        )
        let snapshotURL = paths.snapshotURL(for: Fixtures.day("2026-12-01"))
        expect(FileManager.default.fileExists(atPath: snapshotURL.path), "昨天的快照要落盘")
        let firstRead = try require(today.snapshot(for: Fixtures.day("2026-12-01")))

        let secondRead = try require(
            TaskStore(paths: paths, storage: LocalFileStorage(), now: { Fixtures.date("2026-12-02", hour: 20) })
                .snapshot(for: Fixtures.day("2026-12-01")),
            "换一个实例还能读到同一份快照"
        )
        expectEqual(firstRead, secondRead, "快照内容不该自己变")
        expectEqual(firstRead.planned, 2)
        expectEqual(firstRead.done, 0)
    }
}
