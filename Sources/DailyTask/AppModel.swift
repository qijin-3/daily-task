import Foundation
import Combine
import DailyTaskKit

/// 任务的别名：`Task` 在并发代码里会和 Swift 的 Task 撞名。
typealias TaskItem = DailyTaskKit.Task

/// 界面层状态。业务数据只在 `store` 里，这里只放「现在显示什么」。
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let store: TaskStore

    /// 正在看哪一天。
    @Published var viewDate: DayKey
    @Published var isCalendarOpen = false
    /// 输入框旁边选的分组，默认「正常」。
    @Published var selectedGroup: TaskGroup = .normal
    /// 哪些分组被收起来了（只影响显示，不动数据）。
    /// 「关注」默认收起；重要和正常展开。
    @Published var collapsedGroups: Set<TaskGroup> = [.watching]
    /// 一次性轻提示。
    @Published private(set) var toast: String?
    /// 刚删掉的那条，用于撤销。
    private var lastDeletedID: String?

    private var lastKnownToday: DayKey
    private var toastToken = 0
    private var cancellables = Set<AnyCancellable>()

    init(store: TaskStore = TaskStore()) {
        self.store = store
        self.viewDate = store.today
        self.lastKnownToday = store.today
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    // MARK: - 日期

    var today: DayKey { store.today }
    var isViewingToday: Bool { viewDate == today }
    var isPastDay: Bool { viewDate < today }
    var isFutureDay: Bool { viewDate > today }

    func goTo(_ day: DayKey) {
        viewDate = day
        isCalendarOpen = false
    }

    func step(_ delta: Int) {
        goTo(viewDate.adding(days: delta, calendar: store.calendar))
    }

    func backToToday() {
        goTo(store.today)
    }

    /// 跨天后：原本在看「今天」的，跟着走到新的今天；在看别的日子就不动。
    func refreshAfterRollover() {
        let newToday = store.today
        if viewDate == lastKnownToday {
            viewDate = newToday
        }
        lastKnownToday = newToday
    }

    // MARK: - 当前这天

    var dayTasks: [TaskItem] { store.tasks(on: viewDate) }

    /// 顶部左上角那行：`12月1日 周二`；不是今天时再补「· 昨天」。
    var dateLineTitle: String {
        var text = "\(viewDate.monthDayTitle) \(viewDate.weekdayTitle)"
        if !isViewingToday {
            text += " · " + viewDate.relativeTitle(to: today, calendar: store.calendar)
        }
        return text
    }

    /// 过去的日子按当天的快照算（2/7），今天和以后按实时任务算。
    var dayProgress: (done: Int, total: Int) {
        if isPastDay, let snapshot {
            return (snapshot.done, snapshot.planned)
        }
        return store.progress(on: viewDate)
    }

    var hideCompleted: Bool { store.settings.hideCompleted }

    var visibleDayTasks: [TaskItem] {
        hideCompleted ? dayTasks.filter { !$0.isDone } : dayTasks
    }

    var importantDayTasks: [TaskItem] { visibleDayTasks.filter { $0.group == .important } }
    var normalDayTasks: [TaskItem] { visibleDayTasks.filter { $0.group == .normal } }
    var watchingDayTasks: [TaskItem] { visibleDayTasks.filter { $0.group == .watching } }

    var dayIsEmpty: Bool { dayTasks.isEmpty && snapshot == nil }
    var dayAllDone: Bool { !dayTasks.isEmpty && dayTasks.allSatisfy(\.isDone) }

    /// 过去那天的记录（快照）。今天和以后没有快照。
    var snapshot: DaySnapshot? {
        guard isPastDay else { return nil }
        return store.snapshot(for: viewDate)
    }

    var hasRecord: Bool {
        if isPastDay { return snapshot != nil }
        return true
    }

    func projectName(for task: TaskItem) -> String? {
        store.projectName(for: task.projectId)
    }

    /// 「关注」不算进顶部条数。
    var countedDayTasks: [TaskItem] { visibleDayTasks.filter { $0.group != .watching } }

    var listBarText: String {
        if countedDayTasks.isEmpty { return "都做完了" }
        if hideCompleted {
            return "\(countedDayTasks.count) 条没做完"
        }
        return "共 \(countedDayTasks.count) 条 · 已完成 \(dayProgress.done)"
    }

    // MARK: - 每天第一次打开：先规划今天

    var needsPlanToday: Bool {
        isViewingToday && store.settings.lastPlanDay != store.today.rawValue
    }

    func finishPlanning() {
        store.updateSettings { $0.lastPlanDay = store.today.rawValue }
    }

    /// 今天想重新规划一次：清掉标记，下次打开面板先出规划页。
    func restartPlanningToday() {
        store.updateSettings { $0.lastPlanDay = nil }
    }

    /// 规划页只列今天还没做完的，不展示过去完成的。
    var planTasks: [TaskItem] {
        store.tasks(on: store.today).filter { $0.status == .open }
    }

    var hideButtonTitle: String {
        hideCompleted ? "显示" : "隐藏"
    }

    // MARK: - 记录与项目

    var recentDays: [DayKey] { store.recentDays(7) }

    /// 记录页趋势对比用：再往前 7 天（从早到晚）。
    var previousWeekDays: [DayKey] { Array(store.recentDays(14).prefix(7)) }

    /// App 是从哪天开始用的：最早的一份快照，或最早那条任务的原始日期。
    var startDay: DayKey? {
        var candidates = store.snapshotDays()
        if let earliest = store.state.tasks.map(\.originDate).min() {
            candidates.append(earliest)
        }
        return candidates.min()
    }

    /// 看过去某天时，总结块的趋势对比对象：前一天做完几条；没记录就 nil。
    func previousDayDone(for day: DayKey) -> Int? {
        store.snapshot(for: day.adding(days: -1, calendar: store.calendar))?.done
    }

    func record(for day: DayKey) -> DaySnapshot? {
        if day == today {
            return nil
        }
        return store.snapshot(for: day)
    }

    func progress(for day: DayKey) -> (done: Int, total: Int)? {
        if day == today {
            let live = store.progress(on: day)
            return live.total > 0 ? live : nil
        }
        guard let snapshot = store.snapshot(for: day) else { return nil }
        return (snapshot.done, snapshot.planned)
    }

    var projects: [Project] { store.state.projects }

    func tasks(projectId: String?) -> [TaskItem] { store.tasks(projectId: projectId) }

    func progress(projectId: String?) -> (done: Int, total: Int) {
        let list = tasks(projectId: projectId)
        return (list.filter(\.isDone).count, list.count)
    }

    var inboxCount: Int { tasks(projectId: nil).count }

    // MARK: - 写

    /// 输入框回车。group 传 nil 就用输入框旁边选的那一档。
    @discardableResult
    func addTask(text: String, group: TaskGroup? = nil, projectId: String? = nil) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard let task = store.addTask(text: trimmed, defaultGroup: group ?? selectedGroup, date: viewDate) else {
            if let message = store.lastErrorMessage {
                showToast(message, seconds: 3.4)
            }
            return false
        }
        if let projectId { store.setProject(task.id, to: projectId) }
        return true
    }

    func projectId(named name: String) -> String? {
        store.project(named: name)?.id
    }

    func toggle(_ task: TaskItem) {
        store.toggleDone(task.id)
        let progress = store.progress(on: viewDate)
        if !task.isDone, progress.total > 0, progress.done == progress.total {
            showToast("这天都做完了，可以收工")
        }
    }

    func setGroup(_ task: TaskItem, to group: TaskGroup) {
        if !store.setGroup(task.id, to: group), let message = store.lastErrorMessage {
            showToast(message, seconds: 3.6)
        }
    }

    /// 改任务的项目；传 nil 收回收集箱。
    func setProject(_ task: TaskItem, to projectId: String?) {
        store.setProject(task.id, to: projectId)
    }

    /// 项目页新建项目；名字空或已存在就用已有的。
    func createProject(named name: String) -> String? {
        store.addProject(named: name)?.id
    }

    /// 项目页直接加一条任务到今天，并挂到该项目。
    @discardableResult
    func addTaskToProject(_ text: String, projectId: String?) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard let task = store.addTask(text: trimmed, defaultGroup: .normal, date: store.today) else {
            if let message = store.lastErrorMessage { showToast(message, seconds: 3.4) }
            return false
        }
        if let projectId { store.setProject(task.id, to: projectId) }
        return true
    }

    /// 改任务标题（项目在编辑弹窗里单独选）。
    @discardableResult
    func updateText(_ task: TaskItem, text: String) -> Bool {
        store.updateText(task.id, title: text)
    }

    /// 拖动：挪到某组第几位；落到另一组就等于改重要性。
    func move(_ id: String, to group: TaskGroup, at index: Int) {
        store.moveTask(id, toGroup: group, at: index)
    }

    func isCollapsed(_ group: TaskGroup) -> Bool {
        collapsedGroups.contains(group)
    }

    func toggleCollapse(_ group: TaskGroup) {
        if collapsedGroups.contains(group) {
            collapsedGroups.remove(group)
        } else {
            collapsedGroups.insert(group)
        }
    }

    func toggleHideCompleted() {
        store.setHideCompleted(!hideCompleted)
    }

    func delete(_ task: TaskItem) {
        lastDeletedID = task.id
        store.deleteTask(task.id)
        showToast("删掉了「\(task.title)」", seconds: 6)
    }

    func undoDelete() {
        guard let id = lastDeletedID else { return }
        store.restoreTask(id)
        lastDeletedID = nil
        showToast("恢复了", seconds: 1.6)
    }

    var canUndoDelete: Bool { lastDeletedID != nil }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        store.updateSettings(mutate)
    }

    var settings: AppSettings { store.settings }

    /// MCP 改了数据之后，从磁盘重新读一遍，界面和同步都跟上。
    func reloadFromDisk() {
        store.reloadFromDisk()
    }

    // MARK: - 轻提示

    func showToast(_ message: String, seconds: Double = 2.4) {
        toastToken += 1
        let token = toastToken
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.toastToken == token else { return }
            self.toast = nil
            if seconds >= 5 { self.lastDeletedID = nil }
        }
    }
}
