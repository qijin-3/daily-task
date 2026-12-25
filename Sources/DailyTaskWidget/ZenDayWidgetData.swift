import WidgetKit
import AppIntents
import SwiftUI
import DailyTaskKit

/// 小组件的一次快照：今天排进来的任务与完成数。
struct ZenDayEntry: TimelineEntry {
    let date: Date
    let today: DayKey
    /// 今天排进来的（不含默认收起的「关注」）；没做完的在前，做完的在后。
    let tasks: [Task]
    let done: Int
    let total: Int
}

/// 读盘并算今天的内容。小组件每次刷新都重新读，不缓存副本。
enum ZenDayLoader {
    static func load(at date: Date = Date()) -> (entry: ZenDayEntry, next: Date) {
        let store = TaskStore(
            paths: DailyTaskCrossProcess.sharedStorePaths,
            storage: LocalFileStorage(),
            now: { date }
        )
        let today = store.today
        let all = store.tasks(on: today).filter { $0.group != .watching }
        let open = all.filter { !$0.isDone }.sorted(by: order)
        let done = all.filter(\.isDone).sorted(by: order)
        let entry = ZenDayEntry(
            date: date,
            today: today,
            tasks: open + done,
            done: done.count,
            total: all.count
        )
        return (entry, nextBoundary(after: date, settings: store.settings, calendar: store.calendar))
    }

    private static func order(_ lhs: Task, _ rhs: Task) -> Bool {
        if lhs.group != rhs.group { return lhs.group.sortOrder < rhs.group.sortOrder }
        if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
        return lhs.createdAt < rhs.createdAt
    }

    /// 到下一个「新的一天开始时间」再刷一次，跨天后自动换成新的一天。
    static func nextBoundary(after date: Date, settings: AppSettings, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        let offset = settings.dayBoundaryHour * 3600 + settings.dayBoundaryMinute * 60
        var target = calendar.date(byAdding: .second, value: offset, to: start) ?? date.addingTimeInterval(3600)
        if target <= date {
            target = calendar.date(byAdding: .day, value: 1, to: target) ?? date.addingTimeInterval(86400)
        }
        return target
    }
}

struct ZenDayProvider: TimelineProvider {
    func placeholder(in context: Context) -> ZenDayEntry {
        Self.sample
    }

    func getSnapshot(in context: Context, completion: @escaping (ZenDayEntry) -> Void) {
        if context.isPreview {
            completion(Self.sample)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            completion(ZenDayLoader.load().entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZenDayEntry>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded = ZenDayLoader.load()
            completion(Timeline(entries: [loaded.entry], policy: .after(loaded.next)))
        }
    }

    static let sample: ZenDayEntry = {
        let day = DayKey.today(now: Date(), boundaryHour: 4, boundaryMinute: 0, calendar: .current)
        func task(_ title: String, _ index: Int, done: Bool = false) -> Task {
            Task(
                id: "preview-\(index)",
                title: title,
                group: index == 0 ? .important : .normal,
                date: day,
                focusDate: day,
                sort: index,
                status: done ? .done : .open
            )
        }
        return ZenDayEntry(
            date: Date(),
            today: day,
            tasks: [task("交报销单", 0), task("回邮件给张总", 1), task("买牛奶", 2, done: true)],
            done: 1,
            total: 3
        )
    }()
}

/// 在桌面上点一下勾选圈：直接改同一份 state.json，App 和小组件都跟着刷新。
struct ToggleTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "勾选任务"
    static var description = IntentDescription("在桌面上直接勾掉或取消一条今天的事。")

    @Parameter(title: "任务编号")
    var taskID: String

    init() {}

    init(taskID: String) {
        self.taskID = taskID
    }

    func perform() async throws -> some IntentResult {
        let store = TaskStore(
            paths: DailyTaskCrossProcess.sharedStorePaths,
            storage: LocalFileStorage(),
            now: Date.init
        )
        guard store.task(withID: taskID) != nil else { return .result() }
        _ = store.toggleDone(taskID)
        WidgetCenter.shared.reloadTimelines(ofKind: DailyTaskCrossProcess.widgetKind)
        DailyTaskCrossProcess.notifyAppToReload()
        return .result()
    }
}
