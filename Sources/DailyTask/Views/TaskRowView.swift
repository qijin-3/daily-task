import SwiftUI
import DailyTaskKit

/// 一条任务。
///
/// 布局照参考图：前面圆圈，中间标题，右边一条最次要的信息（顺延天数），
/// 项目名和来源放在标题下面一行，都是浅灰，不套胶囊。
struct TaskRowView: View {
    let task: TaskItem
    let projectName: String?
    let projects: [Project]
    let onToggle: () -> Void
    let onSetGroup: (TaskGroup) -> Void
    let onPickProject: (String?) -> Void
    let onDelete: () -> Void
    /// 点项目 tag 里的「打开项目」；nil 时不显示这一项。
    var onOpenProject: (() -> Void)? = nil
    /// 右键菜单里的「编辑…」；nil 不显示这一项。
    var onEdit: (() -> Void)? = nil

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.rowGap) {
            // 圆圈单独一个按钮，点击范围放大，避免点不中。
            Button(action: onToggle) {
                CircleCheck(isDone: task.isDone, isHovering: hovering)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(task.isDone ? "取消完成" : "标记完成")

            // 只有这一块可以拖；整行可拖会把圆圈和 tag 的点击吃掉。
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)

                if task.source == .agent {
                    Text("来自 agent")
                        .font(Typo.rowMeta)
                        .foregroundStyle(Palette.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .draggable(task.id) {
                Text(task.title)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
            }

            if let projectName {
                ProjectTagMenu(
                    name: projectName,
                    projects: projects,
                    onPick: onPickProject,
                    onOpen: onOpenProject
                )
                .padding(.top, 1)
            } else if hovering {
                ProjectTagMenu(
                    name: nil,
                    projects: projects,
                    onPick: onPickProject,
                    onOpen: nil
                )
                .padding(.top, 1)
            }
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            if let onEdit {
                Button("编辑…") { onEdit() }
            }
            Picker("重要性", selection: Binding(
                get: { task.group },
                set: { onSetGroup($0) }
            )) {
                ForEach(TaskGroup.allCases, id: \.self) { group in
                    Text(group.displayName).tag(group)
                }
            }
            if !projects.isEmpty {
                Picker("移到项目", selection: Binding(
                    get: { task.projectId ?? "" },
                    set: { onPickProject($0.isEmpty ? nil : $0) }
                )) {
                    Text("收集箱").tag("")
                    ForEach(projects, id: \.id) { project in
                        Text(project.name).tag(project.id)
                    }
                }
            }
            Divider()
            Button("删除", role: .destructive) { onDelete() }
        }
    }
}

/// 项目 tag：点开选项目，不再靠标题里打 #。
struct ProjectTagMenu: View {
    let name: String?
    let projects: [Project]
    let onPick: (String?) -> Void
    var onOpen: (() -> Void)? = nil

    @State private var hovering = false

    var body: some View {
        Menu {
            if let name, let onOpen {
                Button("打开「\(name)」") { onOpen() }
                Divider()
            }
            Button("收集箱") { onPick(nil) }
            ForEach(projects, id: \.id) { project in
                Button(project.name) { onPick(project.id) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(name.map { "#\($0)" } ?? "＋项目")
                    .font(.system(size: 10.5))
                    .foregroundStyle(name == nil ? Palette.tertiary : Palette.secondary)
                Icon(icon: .caretDown, size: 7, color: Palette.tertiary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(hovering ? Palette.hover : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    )
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .help(name == nil ? "选一个项目" : "点一下换项目")
    }
}

/// 只读的项目小 tag（过去那天的记录用）。
struct ProjectTag: View {
    let name: String

    var body: some View {
        Text("#\(name)")
            .font(.system(size: 10.5))
            .foregroundStyle(Palette.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
    }
}

/// 过去某一天的一条记录（来自快照，只读）。
struct PastDayRowView: View {
    let item: DaySnapshot.Item
    let projectName: String?

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.rowGap) {
            PastCircle(kind: circleKind)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if let projectName {
                ProjectTag(name: projectName)
                    .padding(.top, 1)
            }

            if let trailing {
                Text(trailing)
                    .font(Typo.rowMeta)
                    .foregroundStyle(Palette.tertiary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 11)
    }

    private var circleKind: PastCircle.Kind {
        switch item.result {
        case .done: return .done
        case .carried: return .carried
        case .deleted: return .deleted
        }
    }

    private var trailing: String? {
        switch item.result {
        case .carried:
            guard let to = item.carriedTo else { return nil }
            return "顺延到 \(to.shortTitle)"
        case .deleted:
            return "删掉了"
        case .done:
            return nil
        }
    }
}
