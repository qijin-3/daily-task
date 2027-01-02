import SwiftUI
import DailyTaskKit

/// 项目：列表 → 详情。没有挂项目的任务收在「收集箱」。
struct ProjectScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var windowState = WindowManager.shared.mainState
    @State private var openedProjectId: String?
    @State private var showingInbox = false
    @State private var creatingProject = false
    @State private var newProjectName = ""
    @FocusState private var newProjectFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let openedProjectId {
                ProjectDetailScreen(
                    model: model,
                    projectId: openedProjectId,
                    title: model.store.projectName(for: openedProjectId) ?? "项目",
                    onBack: { self.openedProjectId = nil }
                )
            } else if showingInbox {
                ProjectDetailScreen(
                    model: model,
                    projectId: nil,
                    title: "收集箱",
                    onBack: { showingInbox = false }
                )
            } else {
                listContent
            }
        }
        .onAppear { applyPendingProject() }
        .onChange(of: windowState.pendingProjectId) { applyPendingProject() }
    }

    /// 清单里点项目 tag 跳过来时，直接进那个项目的详情。
    private func applyPendingProject() {
        guard let id = windowState.pendingProjectId else { return }
        windowState.pendingProjectId = nil
        showingInbox = false
        openedProjectId = id
    }

    private var listContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Button(creatingProject ? "取消" : "＋ 新建项目") {
                    creatingProject.toggle()
                    newProjectName = ""
                    if creatingProject {
                        DispatchQueue.main.async { newProjectFocused = true }
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.accent)
            }

            if creatingProject {
                HStack(spacing: 8) {
                    TextField("项目名，比如「日常」", text: $newProjectName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13))
                        .focused($newProjectFocused)
                        .onSubmit(createProject)
                    Button("创建", action: createProject)
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
            }

            if model.projects.isEmpty && model.inboxCount == 0 && !creatingProject {
                Text("还没有项目。新建一个，再在任务的编辑弹窗里把它挂上去。")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.tertiary)
            }

            ForEach(model.projects, id: \.id) { project in
                projectRow(id: project.id, name: project.name)
            }

            if model.inboxCount > 0 {
                projectRow(id: nil, name: "收集箱")
            }
        }
    }

    private func createProject() {
        let name = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let id = model.createProject(named: name) {
            newProjectName = ""
            creatingProject = false
            openedProjectId = id
        }
    }

    private func projectRow(id: String?, name: String) -> some View {
        let progress = model.progress(projectId: id)
        let percent = progress.total > 0
            ? Int((Double(progress.done) / Double(progress.total) * 100).rounded())
            : 0
        return ProjectRowButton {
            if id == nil {
                showingInbox = true
            } else {
                openedProjectId = id
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.system(size: 14.5))
                        .foregroundStyle(Palette.ink)
                    Text("\(progress.total) 条任务 · \(progress.done) 条完成")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.tertiary)
                }
                Spacer()
                Text("\(percent)%")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
                Icon(icon: .caretRight, size: 11, color: Palette.tertiary)
            }
            .padding(.vertical, 13)
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
    }

    /// 带 hover 底色的卡片按钮，点击反馈和菜单栏列表一致。
    private struct ProjectRowButton<Label: View>: View {
        let action: () -> Void
        @ViewBuilder var label: Label
        @State private var hovering = false

        var body: some View {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .cardSurface()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(hovering ? Palette.hover : Color.clear)
                )
                .onHover { hovering = $0 }
        }
    }
}

/// 一个项目里的全部任务（跨天）。
struct ProjectDetailScreen: View {
    @ObservedObject var model: AppModel
    let projectId: String?
    let title: String
    let onBack: () -> Void

    private var tasks: [TaskItem] { model.tasks(projectId: projectId) }
    private var progress: (done: Int, total: Int) { model.progress(projectId: projectId) }
    private var doneCount: Int { tasks.filter(\.isDone).count }
    private var visibleTasks: [TaskItem] { showCompleted ? tasks : tasks.filter { !$0.isDone } }

    @State private var newTaskText = ""
    @State private var showCompleted = false
    @FocusState private var newTaskFocused: Bool

    /// 完成 / 隐藏的切换：一个眼睛图标，鼠标悬停有说明，键盘也有无障碍标签。
    private var completedToggle: some View {
        Button { showCompleted.toggle() } label: {
            Icon(icon: .eye, size: 14, color: Palette.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(showCompleted ? "隐藏已完成" : "显示已完成的 \(doneCount) 条")
        .accessibilityLabel(showCompleted ? "隐藏已完成" : "显示已完成的 \(doneCount) 条")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                onBack()
            } label: {
                HStack(spacing: 4) {
                    Icon(icon: .caretLeft, size: 11, color: Palette.tertiary)
                    Text("所有项目")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)

            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(Typo.windowTitle)
                    .foregroundStyle(Palette.ink)
                Spacer()
                if doneCount > 0 { completedToggle }
                Text("\(progress.done)/\(progress.total) 完成")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
            }
            .padding(.bottom, 12)

            HStack(spacing: 8) {
                TextField("加一条到「\(title)」…", text: $newTaskText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .captureSurface(focused: newTaskFocused)
                    .focused($newTaskFocused)
                    .help("回车添加到项目，⌥↵ 同时加入今天")
                    .onSubmit(addProjectTask)
                Button("添加", action: addProjectTask)
                    .buttonStyle(.plain)
                    .font(Typo.button)
                    .foregroundStyle(Palette.secondary)
                Button("＋今天") {
                    guard model.addTaskForToday(text: newTaskText, group: .normal, projectId: projectId) != nil else { return }
                    newTaskText = ""
                    newTaskFocused = true
                    model.showToast("已加入今天", seconds: 1.6)
                }
                    .keyboardShortcut(.return, modifiers: .option)
                    .disabled(newTaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.pen)
            }
            .padding(.bottom, 6)

            if tasks.isEmpty {
                Text("这个项目还没有任务，先加一条。")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.tertiary)
                    .padding(.top, 6)
            } else if visibleTasks.isEmpty {
                Text("都做完了")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            } else {
                ForEach(TaskGroup.allCases, id: \.self) { group in
                    let groupTasks = visibleTasks.filter { $0.group == group }
                    if !groupTasks.isEmpty {
                        GroupHeaderView(
                            group: group,
                            count: groupTasks.count,
                            isCollapsed: model.isCollapsed(group),
                            onToggle: { model.toggleCollapse(group) }
                        )
                        if !model.isCollapsed(group) {
                            ForEach(Array(groupTasks.enumerated()), id: \.element.id) { index, task in
                                // 详情里每行都是同一个项目，不再重复显示 tag。
                                ProjectTaskRow(
                                    task: task,
                                    isFocusedToday: task.focusDate == model.today,
                                    onToggle: { model.toggle(task) },
                                    onSetGroup: { model.setGroup(task, to: $0) }
                                )
                                .contextMenu {
                                    Button("编辑…") { WindowManager.shared.showEdit(task: task) }
                                    if task.status == .open {
                                        if task.focusDate == model.today {
                                            Button("从今日移除") { model.removeFromToday(task) }
                                        } else {
                                            Button("添加到今日") { _ = model.addExistingToToday(task) }
                                        }
                                    }
                                    Picker("分组", selection: Binding(
                                        get: { task.group },
                                        set: { model.setGroup(task, to: $0) }
                                    )) {
                                        ForEach(TaskGroup.allCases, id: \.self) { group in
                                            Text(group.displayName).tag(group)
                                        }
                                    }
                                }
                                if index < groupTasks.count - 1 {
                                    DashedDivider()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func addProjectTask() {
        guard model.addTaskToProject(newTaskText, projectId: projectId) else { return }
        newTaskText = ""
        newTaskFocused = true
    }
}
