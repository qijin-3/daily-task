import SwiftUI
import DailyTaskKit

/// 项目：列表 → 详情。没有挂项目的任务收在「收集箱」。
struct ProjectScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var windowState = WindowManager.shared.mainState
    @State private var openedProjectId: String?
    @State private var showingInbox = false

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
            if model.projects.isEmpty && model.inboxCount == 0 {
                Text("还没有项目。在菜单栏输入时带上 #项目名，就会自动建一个。")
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
                Text("\(progress.done)/\(progress.total) 完成")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
            }

            ProgressBar(done: progress.done, total: progress.total)
                .padding(.top, 10)
                .padding(.bottom, 14)

            if tasks.isEmpty {
                Text("这个项目下还没有任务。")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.tertiary)
                    .padding(.top, 6)
            } else {
                ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                    // 详情里每行都是同一个项目，不再重复显示 tag。
                    ProjectTaskRow(task: task)
                        .contextMenu {
                            Button("编辑…") { WindowManager.shared.showEdit(task: task) }
                            Divider()
                            // 改项目：挪去别的项目，或收回收集箱。
                            ForEach(model.projects, id: \.id) { project in
                                if project.id != task.projectId {
                                    Button("移到「\(project.name)」") {
                                        model.setProject(task, to: project.id)
                                    }
                                }
                            }
                            if task.projectId != nil {
                                Divider()
                                Button("收回收集箱") { model.setProject(task, to: nil) }
                            }
                        }
                    if index < tasks.count - 1 {
                        DashedDivider()
                    }
                }
            }
        }
    }
}

/// 项目里的一条任务：只读，标着日期。右键可以改所属项目。
struct ProjectTaskRow: View {
    let task: TaskItem
    var projectName: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.rowGap) {
            CircleCheck(isDone: task.isDone)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                metaLine
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 11)
    }

    private var metaLine: some View {
        HStack(spacing: 6) {
            if let projectName {
                ProjectTag(name: projectName)
            }
            Text(task.date.shortTitle)
            if task.status == .deleted {
                Text("删掉了")
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Palette.tertiary)
    }
}
