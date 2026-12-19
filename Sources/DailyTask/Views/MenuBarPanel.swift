import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Combine
import DailyTaskKit

/// 菜单栏弹出的小窗：一天的清单。
struct MenuBarPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var sync = SyncCoordinator.shared
    /// 菜单栏弹层/清单窗口关闭时调用；不再依赖 SwiftUI 的 dismiss。
    var onDismiss: () -> Void = {}
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.needsPlanToday {
                PlanTodayView(model: model)
            } else {
                header
                contentArea
                PanelFooter(model: model, inputFocused: $inputFocused)
            }
        }
        .frame(width: Metrics.panelWidth)
        .background(Palette.paper)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            inputFocused = false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            inputFocused = false
        }
        .onAppear {
            // 打开时不要把光标塞进输入框；点一下输入框才进入输入态。
            DispatchQueue.main.async {
                inputFocused = false
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
            // 自检：确认 dismiss() 能把弹窗关掉，而且还能再打开。
            if ProcessInfo.processInfo.environment["DAILYTASK_DISMISS_TEST"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    onDismiss()
                }
            }
        }
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.dateLineTitle)
                    .font(Typo.dateSmall)
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
                Spacer(minLength: 8)
                entries
            }
            DateBarView(model: model) {
                inlineBar
            }
            .padding(.top, 4)
            if model.isCalendarOpen {
                CalendarPanel(
                    today: model.today,
                    selected: model.viewDate,
                    hasRecord: { day in
                        if day == model.today { return true }
                        return model.store.snapshot(for: day) != nil
                    },
                    onPick: { model.goTo($0) },
                    onToday: { model.backToToday() }
                )
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, Metrics.headerInset)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .simultaneousGesture(TapGesture().onEnded { resignInput() })
    }

    // MARK: - 列表

    private var contentArea: some View {
        content
            .overlay(alignment: .bottom) { toastOverlay }
            .simultaneousGesture(TapGesture().onEnded { resignInput() })
    }

    /// 点列表或头部时把输入框的焦点收掉，别让它一直亮着。
    private func resignInput() {
        inputFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    @ViewBuilder
    private var content: some View {
        if model.isPastDay {
            pastDayContent
        } else {
            liveDayContent
        }
    }

    @ViewBuilder
    private var liveDayContent: some View {
        if model.dayTasks.isEmpty {
            AutoSizedScroll {
                EmptyStateView(kind: model.isFutureDay ? .futureEmpty : .todayEmpty)
            }
        } else if model.visibleDayTasks.isEmpty {
            AutoSizedScroll {
                EmptyStateView(kind: .allDone(doneCount: model.dayProgress.done)) {
                    model.toggleHideCompleted()
                }
            }
        } else {
            AutoSizedScroll {
                VStack(spacing: 0) {
                    groupSection(for: .important, tasks: model.importantDayTasks)
                    if !model.normalDayTasks.isEmpty {
                        groupSection(for: .normal, tasks: model.normalDayTasks)
                    }
                    if !model.watchingDayTasks.isEmpty {
                        groupSection(for: .watching, tasks: model.watchingDayTasks)
                    }
                }
                .padding(.horizontal, Metrics.listInset)
                .padding(.bottom, 6)
            }
        }
    }

    @ViewBuilder
    private var pastDayContent: some View {
        if let snapshot = model.snapshot {
            PastDaySection(model: model, snapshot: snapshot)
        } else {
            AutoSizedScroll {
                EmptyStateView(kind: .noRecord(startText: startText))
            }
        }
    }

    private var startText: String? {
        guard let first = model.startDay else { return nil }
        return "记录从 \(first.displayTitle) 开始。"
    }

    /// 放在「今天」那一行的右边：共几条、已完成几条，后面跟着隐藏/显示已完成。
    /// 列表空着时（还没排事，或全藏起来只剩「都做完了」）不显示，免得和空态说两遍。
    @ViewBuilder
    private var inlineBar: some View {
        if !model.isPastDay, !model.countedDayTasks.isEmpty {
            HStack(spacing: 10) {
                Text(model.listBarText)
                    .font(Typo.listBar)
                    .foregroundStyle(Palette.tertiary)
                if model.dayProgress.done > 0 {
                    Button {
                        model.toggleHideCompleted()
                    } label: {
                        Text(model.hideButtonTitle)
                            .font(Typo.listBar)
                            .foregroundStyle(model.hideCompleted ? Palette.accent : Palette.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func groupSection(for group: TaskGroup, tasks: [TaskItem]) -> some View {
        let collapsed = model.isCollapsed(group)
        GroupHeaderView(
            group: group,
            count: tasks.count,
            isCollapsed: collapsed,
            onToggle: { model.toggleCollapse(group) }
        )
        .onDrop(of: [.plainText], isTargeted: nil) { providers, _ in
            handleDrop(providers) { id in
                model.move(id, to: group, at: tasks.count)
            }
        }

        if !collapsed {
            if tasks.isEmpty {
                if group == .important, !model.hideCompleted {
                    Text("这一天还没有重要的事。拖一条进来，或者按 ⌘ + 回车 加一条。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.tertiary)
                        .padding(.vertical, 8)
                }
            } else {
                ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                    TaskRowView(
                        task: task,
                        projectName: model.projectName(for: task),
                        projects: model.projects,
                        onToggle: { model.toggle(task) },
                        onSetGroup: { model.setGroup(task, to: $0) },
                        onSetProject: { model.setProject(task, to: $0) },
                        onDelete: { model.delete(task) },
                        onEdit: { self.edit(task) },
                        onOpenProject: task.projectId.map { projectId in
                            { self.openProject(projectId) }
                        }
                    )
                    .onDrop(of: [.plainText], isTargeted: nil) { providers, location in
                        handleDrop(providers) { id in
                            let after = location.y > 16
                            model.move(id, to: group, at: after ? index + 1 : index)
                        }
                    }
                    if index < tasks.count - 1 {
                        DashedDivider()
                    }
                }
            }
        }
    }

    /// 拖过来的任务 id；用老的 onDrop 接口，菜单栏小窗里更稳。
    private func handleDrop(_ providers: [NSItemProvider], action: @escaping (String) -> Void) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String else { return }
            DispatchQueue.main.async { action(id) }
        }
        return true
    }

    /// 右上角那组：项目 / 记录 / 设置，都用图标。
    private var entries: some View {
        HStack(spacing: 12) {
            if sync.status != .off {
                // 同步出问题时红点就是出口：点了直接去设置页改密码、重试。
                Button {
                    openMain(.settings)
                } label: {
                    Circle()
                        .fill(sync.status.isFailure ? Palette.accent : Palette.secondary)
                        .frame(width: 5, height: 5)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(sync.status.text)。点去设置。")
                .accessibilityLabel("同步状态：\(sync.status.text)")
            }
            entryIcon(.folderSimple, help: "项目") { openMain(.projects) }
            entryIcon(.chartBar, help: "记录") { openMain(.records) }
            entryIcon(.gear, help: "设置") { openMain(.settings) }
        }
    }

    /// 先把这个小窗关掉，再开主窗口。
    ///
    /// 不关的话，点完图标小窗会留在原地，得再点一下才消失（用户反馈）。
    private func openMain(_ tab: MainTab) {
        let action = { WindowManager.shared.showMain(tab: tab) }
        onDismiss()
        // 等这一帧把弹窗收起来，再让主窗口拿焦点。
        DispatchQueue.main.async(execute: action)
    }

    /// 点任务行上的项目 tag：打开主窗口项目页，直接进那个项目。
    private func openProject(_ projectId: String) {
        WindowManager.shared.mainState.pendingProjectId = projectId
        openMain(.projects)
    }

    /// 右键「编辑…」：先收小窗，再开编辑弹窗。
    private func edit(_ task: TaskItem) {
        let action = { WindowManager.shared.showEdit(task: task) }
        onDismiss()
        DispatchQueue.main.async(execute: action)
    }

    private func entryIcon(_ icon: PhIcon, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(icon: icon, size: 14, color: Palette.secondary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: - 轻提示

    @ViewBuilder
    private var toastOverlay: some View {
        PanelToast(model: model)
    }
}
