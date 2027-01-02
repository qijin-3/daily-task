import Foundation
#if canImport(Combine)
import Combine
#endif

public extension Notification.Name {
    /// 数据落盘后广播一次，App 用来刷新界面、通知小组件刷新。
    static let dailyTaskStateDidChange = Notification.Name("DailyTaskStateDidChange")
    /// 设置变了，同步调度要跟着改（同步方式、间隔、网盘地址）。
    static let dailyTaskSettingsDidChange = Notification.Name("DailyTaskSettingsDidChange")
}

/// 业务状态的唯一来源。视图只读它、只通过它改数据（FRONTEND「业务状态只有一个来源」）。
///
/// 每天只把前一天记成一份快照；没做完的任务留在总清单里，不自动搬进今天。
public final class TaskStore: ObservableObject {
    /// 今天要重点做的事最多几条。
    public static let dailyImportantLimit = 3
    /// 总清单里没做完的事最多几条。
    public static let totalOpenLimit = 99

    @Published public private(set) var state: AppState
    @Published public private(set) var settings: AppSettings
    @Published public private(set) var lastErrorMessage: String?

    public private(set) var paths: StorePaths
    public let calendar: Calendar
    private let storage: FileStorage
    private let clock: () -> Date
    private var snapshotCache: [DayKey: DaySnapshot] = [:]

    public init(
        paths: StorePaths = .default,
        storage: FileStorage = LocalFileStorage(),
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.storage = storage
        self.calendar = calendar
        self.clock = now

        let loadedSettings = TaskStore.loadSettings(paths: paths, storage: storage)
        self.settings = loadedSettings
        let paths = paths.selected(loadedSettings.webdav)
        self.paths = paths
        self.state = TaskStore.loadState(
            paths: paths,
            storage: storage,
            calendar: calendar,
            now: now(),
            boundaryHour: loadedSettings.dayBoundaryHour,
            boundaryMinute: loadedSettings.dayBoundaryMinute
        )
        // 第一次启动就把 state.json 写出来：agent 第一次同步时就能读到，不是空目录。
        if !storage.exists(paths.stateURL) {
            try? persistState()
        }
        rolloverIfNeeded()
        migrateLegacyStateIfNeeded()
    }

    // MARK: - 今天

    public var today: DayKey {
        DayKey.today(
            now: clock(),
            boundaryHour: settings.dayBoundaryHour,
            boundaryMinute: settings.dayBoundaryMinute,
            calendar: calendar
        )
    }

    public func dayKey(for date: Date) -> DayKey {
        DayKey.today(
            now: date,
            boundaryHour: settings.dayBoundaryHour,
            boundaryMinute: settings.dayBoundaryMinute,
            calendar: calendar
        )
    }

    // MARK: - 读

    /// 排进某一天的任务（不含已删除），没做完的排前面，再按手工顺序。
    public func tasks(on day: DayKey) -> [Task] {
        state.tasks
            .filter { $0.focusDate == day && $0.status != .deleted }
            .sorted(by: TaskStore.sortRule)
    }

    /// 总清单：全部没做完的任务（跨天）。已完成的、删掉的不算。
    public func openTasks() -> [Task] {
        state.tasks
            .filter { $0.status == .open }
            .sorted(by: TaskStore.sortRule)
    }

    public var totalOpenCount: Int {
        state.tasks.filter { $0.status == .open }.count
    }

    public func progress(on day: DayKey) -> (done: Int, total: Int) {
        // 「关注」只放在那儿看，不算进 0/N。
        let list = tasks(on: day).filter { $0.group != .watching }
        return (list.filter(\.isDone).count, list.count)
    }

    public func task(withID id: String) -> Task? {
        state.tasks.first { $0.id == id }
    }

    public func projectName(for id: String?) -> String? {
        guard let id else { return nil }
        return state.projects.first { $0.id == id }?.name
    }

    public func project(named name: String) -> Project? {
        state.projects.first { $0.name == name }
    }

    /// 项目页用：某个项目下的全部任务（跨天），收集箱传 nil。
    public func tasks(projectId: String?) -> [Task] {
        state.tasks
            .filter { $0.projectId == projectId && $0.status != .deleted }
            .sorted(by: TaskStore.sortRule)
    }

    public func snapshot(for day: DayKey) -> DaySnapshot? {
        if let cached = snapshotCache[day] { return cached }
        guard let data = try? storage.read(paths.snapshotURL(for: day)),
              let snapshot = try? JSONCoding.decode(DaySnapshot.self, from: data)
        else { return nil }
        snapshotCache[day] = snapshot
        return snapshot
    }

    /// 磁盘上已经有快照的日子，从早到晚。
    public func snapshotDays() -> [DayKey] {
        guard let urls = try? storage.contents(of: paths.daysDirectory) else { return [] }
        return urls.compactMap { paths.dayKey(fromSnapshotFile: $0) }.sorted()
    }

    /// 最近 n 天，从今天往回数，用于「记录」页。
    public func recentDays(_ count: Int) -> [DayKey] {
        let todayKey = today
        return (0..<max(0, count)).map { todayKey.adding(days: -$0, calendar: calendar) }.reversed()
    }

    // MARK: - 跨天快照

    /// 需要时把过去的日子补成快照；已经算过就什么都不做。任务本身不动。
    @discardableResult
    public func rolloverIfNeeded() -> Bool {
        let todayKey = today
        guard state.lastRollover < todayKey else { return false }
        let existing = Set(snapshotDays())
        let outcome = Rollover.apply(
            state: state,
            today: todayKey,
            existingSnapshotDays: existing,
            calendar: calendar
        )
        guard outcome.didRollover else { return false }
        state = outcome.state
        do {
            for snapshot in outcome.snapshots {
                try write(snapshot: snapshot)
            }
            try persistState()
        } catch {
            report(error)
        }
        notifyChange()
        return true
    }

    /// 旧版把没做完的全挪到今天。升级时先照旧留好昨天的快照，再把这些
    /// 没做完的放回总清单，并把今天重新变成「第一次安排」。
    private func migrateLegacyStateIfNeeded() {
        guard state.version < AppState.currentVersion else { return }
        var migrated = state
        let day = today
        for index in migrated.tasks.indices where migrated.tasks[index].status == .open {
            // 未来提前排好的保留；今天和更早的未完成项都先放回总清单。
            if let focusDate = migrated.tasks[index].focusDate, focusDate <= day {
                migrated.tasks[index].focusDate = nil
            }
        }
        migrated.version = AppState.currentVersion
        state = migrated
        if settings.lastPlanDay != nil {
            settings.lastPlanDay = nil
            persistSettings()
        }
        do {
            try persistState()
        } catch {
            report(error)
        }
        notifyChange()
    }

    // MARK: - 写

    /// 界面文本添加：带 `@today` 命令的排进今天，其余只进总清单。
    @discardableResult
    public func addTask(
        text: String,
        defaultGroup: TaskGroup = .normal,
        date: DayKey? = nil,
        source: TaskSource = .me
    ) -> Task? {
        rolloverIfNeeded()
        lastErrorMessage = nil
        // 界面输入不再从 # 里认项目；项目在编辑弹窗里选，agent 投递仍走文本协议。
        guard let parsed = TaskTextParser.parse(line: text, defaultGroup: defaultGroup, parseProject: false) else {
            return nil
        }
        return insertTask(
            parsed: parsed,
            date: parsed.focusToday ? today : date,
            source: source,
            focusOn: parsed.focusToday ? today : nil
        )
    }

    /// 已经解析好的一行（agent 投递走这条）。
    ///
    /// 没带 `@today` 的新任务只进总清单；带了命令或改用 `addPlannedTask` 才排进今天。
    @discardableResult
    public func addTask(
        parsed: ParsedTaskLine,
        date: DayKey? = nil,
        source: TaskSource = .me
    ) -> Task? {
        insertTask(
            parsed: parsed,
            date: parsed.focusToday ? today : date,
            source: source,
            focusOn: parsed.focusToday ? today : nil
        )
    }

    /// 明确排进某一天（默认今天）的新任务：只有「安排窗口」和提前排未来日子走这条；
    /// 文本里带 `@today` 时明确覆盖成今天。
    @discardableResult
    public func addPlannedTask(
        text: String,
        defaultGroup: TaskGroup = .normal,
        on day: DayKey? = nil,
        source: TaskSource = .me
    ) -> Task? {
        rolloverIfNeeded()
        lastErrorMessage = nil
        guard let parsed = TaskTextParser.parse(line: text, defaultGroup: defaultGroup, parseProject: false) else {
            return nil
        }
        let target = parsed.focusToday ? today : day
        return insertTask(parsed: parsed, date: target, source: source, focusOn: target ?? today)
    }

    @discardableResult
    public func addPlannedTask(
        parsed: ParsedTaskLine,
        on day: DayKey? = nil,
        source: TaskSource = .me
    ) -> Task? {
        let target = parsed.focusToday ? today : day
        return insertTask(parsed: parsed, date: target, source: source, focusOn: target ?? today)
    }

    private func insertTask(
        parsed: ParsedTaskLine,
        date: DayKey?,
        source: TaskSource,
        focusOn day: DayKey?
    ) -> Task? {
        rolloverIfNeeded()
        lastErrorMessage = nil
        let joinDay = date ?? today
        guard joinDay >= today else {
            lastErrorMessage = "过去的日子只读，任务只能记到今天或以后。"
            return nil
        }
        guard totalOpenCount < TaskStore.totalOpenLimit else {
            lastErrorMessage = "清单最多放 \(TaskStore.totalOpenLimit) 条没做完的事，先完成或删掉几条。"
            return nil
        }
        if let day {
            guard day >= today else {
                lastErrorMessage = "过去的日子只读，只能排今天或以后。"
                return nil
            }
            if parsed.group == .important,
               openImportantCount(on: day) >= TaskStore.dailyImportantLimit {
                lastErrorMessage = "每天的重点最多 \(TaskStore.dailyImportantLimit) 个，先想清楚最要紧的是哪几个。"
                return nil
            }
        }
        let projectId = parsed.projectName.flatMap { ensureProject(named: $0)?.id }
        let nextSort = (state.tasks
            .filter { $0.focusDate == day && $0.group == parsed.group && $0.status != .deleted }
            .map(\.sort)
            .max() ?? -1) + 1
        let task = Task(
            id: TaskID.make(on: joinDay),
            title: parsed.title,
            group: parsed.group,
            projectId: projectId,
            date: joinDay,
            focusDate: day,
            sort: nextSort,
            createdAt: clock(),
            source: source
        )
        state.tasks.append(task)
        save()
        return task
    }

    @discardableResult
    public func toggleDone(_ id: String) -> Bool {
        rolloverIfNeeded()
        lastErrorMessage = nil
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return false }
        var task = state.tasks[index]
        guard task.status != .deleted else { return false }
        if task.status == .done {
            guard totalOpenCount < TaskStore.totalOpenLimit else {
                lastErrorMessage = "清单最多放 \(TaskStore.totalOpenLimit) 条没做完的事，先完成或删掉几条。"
                return false
            }
            task.status = .open
            task.doneAt = nil
        } else {
            task.status = .done
            task.doneAt = clock()
        }
        state.tasks[index] = task
        save()
        return true
    }

    @discardableResult
    public func setGroup(_ id: String, to group: TaskGroup) -> Bool {
        rolloverIfNeeded()
        lastErrorMessage = nil
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return false }
        guard state.tasks[index].group != group else { return true }
        if group == .important,
           state.tasks[index].status != .done,
           let focusDate = state.tasks[index].focusDate,
           focusDate >= today,
           openImportantCount(on: focusDate) >= TaskStore.dailyImportantLimit {
            lastErrorMessage = "每天的重点最多 \(TaskStore.dailyImportantLimit) 个，先想清楚最要紧的是哪几个。"
            return false
        }
        state.tasks[index].group = group
        save()
        return true
    }

    /// 某天排进清单、还没做完的「重点」任务数；每天的上限按这个算。
    public func openImportantCount(on day: DayKey) -> Int {
        state.tasks.filter { $0.focusDate == day && $0.group == .important && $0.status == .open }.count
    }

    /// 把一条任务排进某天的清单；传 nil 表示只留在总清单里。
    @discardableResult
    public func setFocus(_ id: String, on day: DayKey?) -> Bool {
        rolloverIfNeeded()
        lastErrorMessage = nil
        guard let index = state.tasks.firstIndex(where: { $0.id == id }),
              state.tasks[index].status != .deleted else { return false }
        if state.tasks[index].focusDate == day { return true }
        if let day {
            guard day >= today else {
                lastErrorMessage = "过去的日子只读，只能排今天或以后。"
                return false
            }
            if state.tasks[index].group == .important,
               state.tasks[index].status == .open,
               openImportantCount(on: day) >= TaskStore.dailyImportantLimit {
                lastErrorMessage = "每天的重点最多 \(TaskStore.dailyImportantLimit) 个，先想清楚最要紧的是哪几个。"
                return false
            }
        }
        state.tasks[index].focusDate = day
        save()
        return true
    }

    /// 把昨天排进清单、还没做完的事，再排进今天。重点最多带 3 个。
    @discardableResult
    public func continueYesterdayFocus() -> (moved: Int, droppedImportant: Int) {
        rolloverIfNeeded()
        lastErrorMessage = nil
        let yesterday = today.adding(days: -1, calendar: calendar)
        let candidates = state.tasks
            .filter { $0.focusDate == yesterday && $0.status == .open }
            .sorted { left, right in
                if left.group != right.group { return left.group.sortOrder < right.group.sortOrder }
                return TaskStore.sortRule(left, right)
            }
        var important = openImportantCount(on: today)
        var moved = 0
        var dropped = 0
        for task in candidates {
            if task.group == .important {
                guard important < TaskStore.dailyImportantLimit else {
                    dropped += 1
                    continue
                }
                important += 1
            }
            guard let index = state.tasks.firstIndex(where: { $0.id == task.id }) else { continue }
            state.tasks[index].focusDate = today
            moved += 1
        }
        if moved > 0 { save() }
        return (moved, dropped)
    }

    /// 改任务所属项目；nil 表示收回收集箱。
    public func setProject(_ id: String, to projectId: String?) {
        rolloverIfNeeded()
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
        state.tasks[index].projectId = projectId
        save()
    }

    /// 只改标题；项目和重要性各有自己的入口，不从标题里解析。
    /// 返回 false 表示改完是空标题，没动。
    @discardableResult
    public func updateText(_ id: String, title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        rolloverIfNeeded()
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return false }
        state.tasks[index].title = trimmed
        save()
        return true
    }

    public func deleteTask(_ id: String) {
        rolloverIfNeeded()
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
        state.tasks[index].status = .deleted
        state.tasks[index].doneAt = nil
        save()
    }

    /// 拖动排序：把某条挪到目标分组第 index 位（index 超出就放末尾）。
    ///
    /// 落到另一组就等于改重要性。
    @discardableResult
    public func moveTask(_ id: String, toGroup group: TaskGroup, at index: Int) -> Bool {
        rolloverIfNeeded()
        lastErrorMessage = nil
        guard let movedIndex = state.tasks.firstIndex(where: { $0.id == id }) else { return false }
        let day = state.tasks[movedIndex].focusDate
        if group == .important,
           state.tasks[movedIndex].group != .important,
           state.tasks[movedIndex].status == .open,
           let day,
           day >= today,
           openImportantCount(on: day) >= TaskStore.dailyImportantLimit {
            lastErrorMessage = "每天的重点最多 \(TaskStore.dailyImportantLimit) 个，先想清楚最要紧的是哪几个。"
            return false
        }

        var orderedIDs = state.tasks
            .filter { $0.focusDate == day && $0.status != .deleted && $0.group == group && $0.id != id }
            .sorted(by: TaskStore.sortRule)
            .map(\.id)
        let clamped = max(0, min(index, orderedIDs.count))
        orderedIDs.insert(id, at: clamped)

        state.tasks[movedIndex].group = group
        for (position, taskID) in orderedIDs.enumerated() {
            if let index = state.tasks.firstIndex(where: { $0.id == taskID }) {
                state.tasks[index].sort = position
            }
        }
        save()
        return true
    }

    /// 撤销软删除，界面上「撤销」用。
    @discardableResult
    public func restoreTask(_ id: String) -> Bool {
        rolloverIfNeeded()
        lastErrorMessage = nil
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return false }
        guard state.tasks[index].status == .deleted else { return false }
        guard totalOpenCount < TaskStore.totalOpenLimit else {
            lastErrorMessage = "清单最多放 \(TaskStore.totalOpenLimit) 条没做完的事，先完成或删掉几条。"
            return false
        }
        state.tasks[index].status = .open
        save()
        return true
    }

    @discardableResult
    public func ensureProject(named name: String) -> Project? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = project(named: trimmed) { return existing }
        let project = Project(id: TaskID.makeProjectID(name: trimmed), name: trimmed, createdAt: clock())
        state.projects.append(project)
        return project
    }

    @discardableResult
    public func addProject(named name: String) -> Project? {
        guard let project = ensureProject(named: name) else { return nil }
        save()
        return project
    }

    /// Commit the selection only after the target can be read or initialized.
    public func selectList(_ config: WebDAVSettings, copyCurrent: Bool = false) throws {
        if let name = config.listName, !WebDAVSettings.validListName(name) {
            throw WebDAVError.badPayload("清单名不能包含路径或特殊字符")
        }
        let target = paths.selected(config)
        var next = settings
        next.webdav = config
        if paths.root != target.root {
            if storage.exists(target.stateURL) {
                guard !copyCurrent else { throw WebDAVError.badPayload("已有同名本机清单") }
                guard let data = try storage.read(target.stateURL) else { throw WebDAVError.notFound }
                _ = try JSONCoding.decode(AppState.self, from: data)
            } else {
                let initial = copyCurrent ? state : AppState(lastRollover: today)
                try storage.write(JSONCoding.encode(initial), to: target.stateURL)
            }
            next.lastPlanDay = nil
        }
        try storage.write(JSONCoding.encode(next), to: target.settingsURL)
        if target.root != paths.root {
            reloadFromDisk()
            rolloverIfNeeded()
        } else {
            settings = next
        }
        NotificationCenter.default.post(name: .dailyTaskSettingsDidChange, object: self)
        notifyChange()
    }

    func acceptRemote(_ merged: AppState) throws {
        guard merged != state else { return }
        try storage.write(JSONCoding.encode(merged), to: paths.stateURL)
        state = merged
        notifyChange()
    }

    public func setHideCompleted(_ hidden: Bool) {
        guard settings.hideCompleted != hidden else { return }
        settings.hideCompleted = hidden
        persistSettings()
        notifyChange()
    }

    public func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        var copy = settings
        mutate(&copy)
        settings = copy
        persistSettings()
        NotificationCenter.default.post(name: .dailyTaskSettingsDidChange, object: self)
        notifyChange()
    }

    /// 外部改了文件（同步拉下来、agent 写入）后重新读一遍。
    public func reloadFromDisk() {
        let loadedSettings = TaskStore.loadSettings(paths: paths, storage: storage)
        paths = paths.selected(loadedSettings.webdav)
        let loadedState = TaskStore.loadState(
            paths: paths,
            storage: storage,
            calendar: calendar,
            now: clock(),
            boundaryHour: loadedSettings.dayBoundaryHour,
            boundaryMinute: loadedSettings.dayBoundaryMinute
        )
        settings = loadedSettings
        state = loadedState
        snapshotCache.removeAll()
        notifyChange()
    }

    // MARK: - 落盘

    private func save() {
        do {
            try persistState()
        } catch {
            report(error)
        }
        notifyChange()
    }

    private func persistState() throws {
        state.updatedAt = clock()
        let data = try JSONCoding.encode(state)
        try storage.write(data, to: paths.stateURL)
    }

    private func persistSettings() {
        do {
            let data = try JSONCoding.encode(settings)
            try storage.write(data, to: paths.settingsURL)
        } catch {
            report(error)
        }
    }

    private func write(snapshot: DaySnapshot) throws {
        let data = try JSONCoding.encode(snapshot)
        try storage.write(data, to: paths.snapshotURL(for: snapshot.date))
        snapshotCache[snapshot.date] = snapshot
    }

    private func report(_ error: Error) {
        lastErrorMessage = error.localizedDescription
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: .dailyTaskStateDidChange, object: self)
    }

    // MARK: - 排序

    static func sortRule(_ lhs: Task, _ rhs: Task) -> Bool {
        if lhs.isDone != rhs.isDone { return !lhs.isDone }
        if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
        return lhs.createdAt < rhs.createdAt
    }

    // MARK: - 载入

    static func loadState(
        paths: StorePaths,
        storage: FileStorage,
        calendar: Calendar,
        now: Date,
        boundaryHour: Int,
        boundaryMinute: Int = 0
    ) -> AppState {
        if let data = try? storage.read(paths.stateURL),
           let decoded = try? JSONCoding.decode(AppState.self, from: data) {
            return decoded
        }
        return AppState(
            lastRollover: DayKey.today(
                now: now,
                boundaryHour: boundaryHour,
                boundaryMinute: boundaryMinute,
                calendar: calendar
            )
        )
    }

    static func loadSettings(paths: StorePaths, storage: FileStorage) -> AppSettings {
        if let data = try? storage.read(paths.settingsURL),
           let decoded = try? JSONCoding.decode(AppSettings.self, from: data) {
            return decoded
        }
        return AppSettings()
    }
}
