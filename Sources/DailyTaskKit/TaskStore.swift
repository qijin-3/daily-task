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
/// 每次写操作前都会先算一遍顺延，避免「跨天了但没顺延就写」。
public final class TaskStore: ObservableObject {
    @Published public private(set) var state: AppState
    @Published public private(set) var settings: AppSettings
    @Published public private(set) var lastErrorMessage: String?
    /// 上一次顺延顺走了几条，界面上用来给一次轻提示。
    @Published public private(set) var lastCarriedCount: Int = 0

    public let paths: StorePaths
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
        self.paths = paths
        self.storage = storage
        self.calendar = calendar
        self.clock = now

        let loadedSettings = TaskStore.loadSettings(paths: paths, storage: storage)
        self.settings = loadedSettings
        self.state = TaskStore.loadState(
            paths: paths,
            storage: storage,
            calendar: calendar,
            now: now(),
            boundaryHour: loadedSettings.dayBoundaryHour
        )
        // 第一次启动就把 state.json 写出来：agent 第一次同步时就能读到，不是空目录。
        if !storage.exists(paths.stateURL) {
            try? persistState()
        }
        rolloverIfNeeded()
    }

    // MARK: - 今天

    public var today: DayKey {
        DayKey.today(now: clock(), boundaryHour: settings.dayBoundaryHour, calendar: calendar)
    }

    public func dayKey(for date: Date) -> DayKey {
        DayKey.today(now: date, boundaryHour: settings.dayBoundaryHour, calendar: calendar)
    }

    // MARK: - 读

    /// 某天的任务（不含已删除），没做完的排前面，顺延天数多的再靠前。
    public func tasks(on day: DayKey) -> [Task] {
        state.tasks
            .filter { $0.date == day && $0.status != .deleted }
            .sorted(by: TaskStore.sortRule)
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

    // MARK: - 顺延

    /// 需要时算一次顺延；已经算过就什么都不做。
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
        lastCarriedCount = outcome.carriedTaskCount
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

    // MARK: - 写

    @discardableResult
    public func addTask(
        text: String,
        defaultGroup: TaskGroup = .normal,
        date: DayKey? = nil,
        source: TaskSource = .me
    ) -> Task? {
        rolloverIfNeeded()
        // 界面输入不再从 # 里认项目；项目在编辑弹窗里选，agent 投递仍走文本协议。
        guard let parsed = TaskTextParser.parse(line: text, defaultGroup: defaultGroup, parseProject: false) else {
            return nil
        }
        return addTask(parsed: parsed, date: date, source: source)
    }

    /// 已经解析好的一行（agent 投递走这条）。
    @discardableResult
    public func addTask(
        parsed: ParsedTaskLine,
        date: DayKey? = nil,
        source: TaskSource = .me
    ) -> Task? {
        rolloverIfNeeded()
        let targetDay = date ?? today
        guard targetDay >= today else {
            lastErrorMessage = "过去的日子只读，任务只能记到今天或以后。"
            return nil
        }
        if parsed.group == .important,
           openImportantCount(on: targetDay) >= settings.importantLimit {
            lastErrorMessage = "重要任务太多了（最多 \(settings.importantLimit) 条），请先想清楚再加。"
            return nil
        }
        let projectId = parsed.projectName.flatMap { ensureProject(named: $0)?.id }
        let nextSort = (state.tasks
            .filter { $0.date == targetDay && $0.group == parsed.group && $0.status != .deleted }
            .map(\.sort)
            .max() ?? -1) + 1
        let task = Task(
            id: TaskID.make(on: targetDay),
            title: parsed.title,
            group: parsed.group,
            projectId: projectId,
            date: targetDay,
            sort: nextSort,
            createdAt: clock(),
            source: source
        )
        state.tasks.append(task)
        save()
        return task
    }

    public func toggleDone(_ id: String) {
        rolloverIfNeeded()
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
        var task = state.tasks[index]
        guard task.status != .deleted else { return }
        if task.status == .done {
            task.status = .open
            task.doneAt = nil
        } else {
            task.status = .done
            task.doneAt = clock()
        }
        state.tasks[index] = task
        save()
    }

    @discardableResult
    public func setGroup(_ id: String, to group: TaskGroup) -> Bool {
        rolloverIfNeeded()
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return false }
        guard state.tasks[index].group != group else { return true }
        if group == .important,
           state.tasks[index].status != .done,
           openImportantCount(on: state.tasks[index].date) >= settings.importantLimit {
            lastErrorMessage = "重要任务太多了（最多 \(settings.importantLimit) 条），请先想清楚。"
            return false
        }
        state.tasks[index].group = group
        save()
        return true
    }

    /// 某天还没做完的「重要」任务数；上限按这个算。
    public func openImportantCount(on day: DayKey) -> Int {
        state.tasks.filter { $0.date == day && $0.group == .important && $0.status == .open }.count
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
    public func moveTask(_ id: String, toGroup group: TaskGroup, at index: Int) {
        rolloverIfNeeded()
        guard let movedIndex = state.tasks.firstIndex(where: { $0.id == id }) else { return }
        let day = state.tasks[movedIndex].date

        var orderedIDs = state.tasks
            .filter { $0.date == day && $0.status != .deleted && $0.group == group && $0.id != id }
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
    }

    /// 撤销软删除，界面上「撤销」用。
    public func restoreTask(_ id: String) {
        rolloverIfNeeded()
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
        guard state.tasks[index].status == .deleted else { return }
        state.tasks[index].status = .open
        save()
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
        let loadedState = TaskStore.loadState(
            paths: paths,
            storage: storage,
            calendar: calendar,
            now: clock(),
            boundaryHour: loadedSettings.dayBoundaryHour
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
        if lhs.carried != rhs.carried { return lhs.carried > rhs.carried }
        return lhs.createdAt < rhs.createdAt
    }

    // MARK: - 载入

    static func loadState(
        paths: StorePaths,
        storage: FileStorage,
        calendar: Calendar,
        now: Date,
        boundaryHour: Int
    ) -> AppState {
        if let data = try? storage.read(paths.stateURL),
           let decoded = try? JSONCoding.decode(AppState.self, from: data) {
            return decoded
        }
        return AppState(lastRollover: DayKey.today(now: now, boundaryHour: boundaryHour, calendar: calendar))
    }

    static func loadSettings(paths: StorePaths, storage: FileStorage) -> AppSettings {
        if let data = try? storage.read(paths.settingsURL),
           let decoded = try? JSONCoding.decode(AppSettings.self, from: data) {
            return decoded
        }
        return AppSettings()
    }
}
