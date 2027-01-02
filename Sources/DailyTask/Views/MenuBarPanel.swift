import SwiftUI
import AppKit
import DailyTaskKit

/// 菜单栏弹出的小窗：一天的清单。
struct MenuBarPanel: View {
    @ObservedObject var model: AppModel
    /// 菜单栏弹层/清单窗口关闭时调用；不再依赖 SwiftUI 的 dismiss。
    var onDismiss: () -> Void = {}
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.needsPlanToday {
                DayStartView(
                    onStart: openPlanning,
                    onContinue: { model.continueFromYesterday() }
                )
            } else {
                header
                contentArea
                PanelFooter(model: model, inputFocused: $inputFocused)
            }
        }
        .id(model.store.paths.root)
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
            HStack(spacing: 6) {
                Button { model.isCalendarOpen.toggle() } label: {
                    HStack(spacing: 6) {
                        GreetingFlower(done: model.dayProgress.done, today: model.isViewingToday)
                        Text(model.dateLineTitle)
                            .fixedSize()
                            .font(Typo.dateSmall)
                            .foregroundStyle(Palette.pen)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("打开或收起日历")
                if let name = model.settings.webdav?.listName {
                    Text(name).font(Typo.hint).foregroundStyle(Palette.secondary)
                        .lineLimit(1).truncationMode(.tail).help(name)
                }
                Spacer(minLength: 8)
                if model.isViewingToday && !model.dayTasks.isEmpty {
                    Button("安排今天", action: openPlanning)
                        .fixedSize()
                        .font(Typo.hint)
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.secondary)
                        .padding(.trailing, 6)
                }
                entries
            }
            DateBarView(model: model) {
                inlineBar
            }
            .padding(.top, 10)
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
                EmptyStateView(kind: model.isFutureDay ? .futureEmpty : .todayEmpty(openPlanning))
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
                            .foregroundStyle(model.hideCompleted ? Palette.pen : Palette.secondary)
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
                    Text("拖一条任务到这里，设为重点。")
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

    // MARK: - 轻提示

    @ViewBuilder
    private var toastOverlay: some View {
        PanelToast(model: model)
    }
}
