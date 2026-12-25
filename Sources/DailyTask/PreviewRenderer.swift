import SwiftUI
import AppKit
import DailyTaskKit

/// 开发自检工具：把界面渲成 PNG，用来在没有截图权限的环境里检查排版。
///
/// 用法：`DailyTask --render-previews <输出目录>`
/// 不是产品功能，不写进界面。
@MainActor
enum PreviewRenderer {
    static func renderIfRequested() {
        let arguments = CommandLine.arguments
        guard let flagIndex = arguments.firstIndex(of: "--render-previews") else { return }
        let directory: URL
        if arguments.count > flagIndex + 1 {
            directory = URL(fileURLWithPath: arguments[flagIndex + 1])
        } else {
            directory = URL(fileURLWithPath: FileManager.default.temporaryDirectory.path)
                .appendingPathComponent("dailytask-previews")
        }
        do {
            try renderAll(to: directory)
            print("预览图已生成：\(directory.path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("渲染失败：\(error)\n".utf8))
            exit(1)
        }
    }

    static func renderAll(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // 切片 1：今天的清单
        let (model, temp1) = try seededModel()
        try render(MenuBarPanel(model: model), name: "01-today-with-tasks", to: directory)

        let (emptyTodayModel, temp2) = try emptyModel()
        try render(MenuBarPanel(model: emptyTodayModel), name: "02-today-empty", height: 300, to: directory)

        let (hiddenModel, temp3) = try seededModel()
        hiddenModel.toggleHideCompleted()
        try render(MenuBarPanel(model: hiddenModel), name: "03-hide-completed", to: directory)

        let (doneModel, temp4) = try seededModel()
        for task in doneModel.dayTasks where !task.isDone {
            doneModel.store.toggleDone(task.id)
        }
        doneModel.toggleHideCompleted()
        try render(MenuBarPanel(model: doneModel), name: "04-all-done", to: directory)

        let (darkModel, temp5) = try seededModel()
        try render(
            MenuBarPanel(model: darkModel),
            name: "05-dark-with-tasks",
            appearance: NSAppearance(named: .darkAqua),
            to: directory
        )

        let (toastModel, temp6) = try seededModel()
        toastModel.showToast("agent 加了 2 条", seconds: 60)
        try render(MenuBarPanel(model: toastModel), name: "06-toast", to: directory)

        // 切片 2：翻昨天、没记录的那天、日历、项目、记录、设置
        let (yesterdayModel, temp7) = try seededModel()
        yesterdayModel.goTo(yesterdayModel.today.adding(days: -1))
        try render(MenuBarPanel(model: yesterdayModel), name: "07-yesterday-record", to: directory)

        let (noRecordModel, temp8) = try seededModel()
        noRecordModel.goTo(noRecordModel.today.adding(days: -4))
        try render(MenuBarPanel(model: noRecordModel), name: "08-no-record", height: 320, to: directory)

        let (calendarModel, temp9) = try seededModel()
        calendarModel.isCalendarOpen = true
        try render(MenuBarPanel(model: calendarModel), name: "09-calendar", to: directory)

        let (projectsModel, temp10) = try seededModel()
        let projectsState = MainWindowState()
        projectsState.tab = .projects
        try render(
            MainWindow(model: projectsModel, state: projectsState),
            name: "10-projects",
            height: 460,
            width: 560,
            to: directory
        )

        let (detailModel, temp13) = try seededModel()
        try render(
            VStack(alignment: .leading, spacing: 0) {
                ProjectDetailScreen(
                    model: detailModel,
                    projectId: nil,
                    title: "收集箱",
                    onBack: {}
                )
            }
            .padding(20)
            .frame(width: 560, alignment: .topLeading)
            .background(Palette.paper),
            name: "13-project-detail",
            height: 460,
            width: 560,
            to: directory
        )

        let (recordsModel, temp11) = try seededModel()
        let recordsState = MainWindowState()
        recordsState.tab = .records
        try render(
            MainWindow(model: recordsModel, state: recordsState),
            name: "11-records",
            height: 820,
            width: 560,
            to: directory
        )

        let (settingsModel, temp12) = try seededModel()
        let settingsState = MainWindowState()
        settingsState.tab = .settings
        try render(
            MainWindow(model: settingsModel, state: settingsState),
            name: "12-settings",
            height: 1200,
            width: 560,
            to: directory
        )

        let (editModel, temp15) = try seededModel()
        if let task = editModel.dayTasks.first {
            try render(
                EditTaskView(model: editModel, task: task, onClose: {}),
                name: "15-edit-task",
                height: 220,
                width: 320,
                to: directory
            )
        }

        // 每天先安排：问候页 + 两列安排窗口。
        let (startModel, temp16) = try emptyModel()
        startModel.reopenPlanning()
        try render(
            MenuBarPanel(model: startModel),
            name: "16-day-start",
            height: 320,
            to: directory
        )

        let (planModel, temp17) = try seededModel()
        try render(
            PlanWindowView(model: planModel, onEnterToday: {}),
            name: "17-plan-window",
            height: 640,
            width: 980,
            to: directory
        )

        let (planSearchModel, temp18) = try seededModel()
        try render(
            PlanWindowView(model: planSearchModel, onEnterToday: {}, backlogSearch: "报销"),
            name: "18-plan-window-search",
            height: 640,
            width: 980,
            to: directory
        )

        for url in [temp1, temp2, temp3, temp4, temp5, temp6, temp7, temp8, temp9,
                    temp10, temp11, temp12, temp13, temp15, temp16, temp17, temp18] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - 造数据

    private static func seededModel() throws -> (AppModel, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dailytask-preview-\(UUID().uuidString)", isDirectory: true)
        let paths = StorePaths(root: directory)

        let yesterday = TaskStore(
            paths: paths,
            storage: LocalFileStorage(),
            now: { fixtureDate("2026-11-30", hour: 20) }
        )
        let daily = yesterday.addProject(named: "日常")?.id
        let activity = yesterday.addProject(named: "活动")?.id
        let study = yesterday.addProject(named: "学习")?.id

        func seed(_ text: String, _ group: TaskGroup, _ project: String?, source: TaskSource = .me) {
            guard let task = yesterday.addTask(text: text, defaultGroup: group, source: source) else { return }
            _ = yesterday.setFocus(task.id, on: yesterday.today)
            if let project { yesterday.setProject(task.id, to: project) }
        }

        seed("回邮件给张总", .important, daily)
        if let first = yesterday.state.tasks.last(where: { $0.title == "回邮件给张总" }) {
            yesterday.toggleDone(first.id)
        }
        seed("交报销单", .important, daily)
        seed("确认周五的场地", .important, activity)
        seed("买牛奶", .normal, nil)
        if let milk = yesterday.state.tasks.last(where: { $0.title == "买牛奶" }) {
            yesterday.toggleDone(milk.id)
        }
        seed("看那篇文章", .normal, study)
        seed("整理桌面照片", .normal, nil)
        seed("把旅行清单发群里", .normal, nil, source: .agent)
        seed("看看新框架", .watching, study)

        // 跨一天：没做完的留在总清单；今天挑几条排进来，昨天也会落一份快照。
        let today = TaskStore(
            paths: paths,
            storage: LocalFileStorage(),
            now: { fixtureDate("2026-12-01", hour: 9) }
        )
        for title in ["交报销单", "确认周五的场地", "看那篇文章", "整理桌面照片", "看看新框架"] {
            if let task = today.state.tasks.first(where: { $0.title == title }) {
                today.setFocus(task.id, on: today.today)
            }
        }
        if let task = today.addPlannedTask(text: "约牙医", defaultGroup: .important, on: today.today) {
            if let daily = today.project(named: "日常") {
                today.setProject(task.id, to: daily.id)
            }
        }
        // 今天勾掉一条，好看到「隐藏已完成」按钮和删除线。
        if let done = today.state.tasks.first(where: { $0.title == "整理桌面照片" }) {
            today.toggleDone(done.id)
        }
        today.updateSettings { $0.lastPlanDay = today.today.rawValue }
        return (AppModel(store: today), directory)
    }

    private static func emptyModel() throws -> (AppModel, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dailytask-preview-\(UUID().uuidString)", isDirectory: true)
        let store = TaskStore(
            paths: StorePaths(root: directory),
            storage: LocalFileStorage(),
            now: { fixtureDate("2026-12-01", hour: 9) }
        )
        store.updateSettings { $0.lastPlanDay = store.today.rawValue }
        return (AppModel(store: store), directory)
    }

    private static func fixtureDate(_ raw: String, hour: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let numbers = raw.split(separator: "-").compactMap { Int($0) }
        var components = DateComponents()
        components.year = numbers.first
        components.month = numbers.count > 1 ? numbers[1] : nil
        components.day = numbers.count > 2 ? numbers[2] : nil
        components.hour = hour
        return calendar.date(from: components) ?? Date()
    }

    // MARK: - 渲染

    /// 内容本来多高就多高（弹出窗口高度随内容）。
    private static func naturalHeight<V: View>(of view: V, width: CGFloat) -> CGFloat {
        let probe = NSHostingView(rootView: view)
        probe.frame = NSRect(x: 0, y: 0, width: width, height: 120)
        probe.layoutSubtreeIfNeeded()
        let fitting = probe.fittingSize.height
        return min(max(fitting, 140), 900)
    }

    /// 用真实的 AppKit 视图层级截屏。
    ///
    /// ImageRenderer 画不出 ScrollView 和 TextField（会变成黄条），所以这里把 SwiftUI 放进
    /// NSHostingView，再用 cacheDisplay 取位图——不依赖屏幕录制权限。
    private static func render<V: View>(
        _ view: V,
        name: String,
        height: CGFloat? = nil,
        width: CGFloat = Metrics.panelWidth,
        appearance: NSAppearance? = nil,
        to directory: URL
    ) throws {
        let resolvedHeight = height ?? naturalHeight(of: view, width: width)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: resolvedHeight)
        if let appearance {
            hosting.appearance = appearance
        }
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw NSError(domain: "PreviewRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "渲染 \(name) 失败"])
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "PreviewRenderer", code: 2, userInfo: [NSLocalizedDescriptionKey: "编码 \(name) 失败"])
        }
        try png.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
