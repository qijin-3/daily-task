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
    let onSetProject: (String?) -> Void
    let onDelete: () -> Void
    /// 右键「编辑…」或点项目标签都走这里；项目在弹窗里改。
    var onEdit: (() -> Void)? = nil
    /// 右键菜单里的「打开项目」。
    var onOpenProject: (() -> Void)? = nil

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.rowGap) {
            VStack(alignment: .leading, spacing: 3) {
                // 圆圈、标题、项目 tag 同处一行、垂直居中，三者才会在同一条中线上。
                HStack(alignment: .center, spacing: Metrics.checkGap) {
                    Button(action: onToggle) {
                        CircleCheck(isDone: task.isDone, isHovering: hovering)
                            .frame(width: 22, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(task.isDone ? "取消完成" : "标记完成")

                    Text(task.title)
                        .font(Typo.rowTitle)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .draggable(task.id) {
                            Text(task.title)
                                .font(.system(size: 12))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                        }

                    if let projectName {
                        ProjectTagButton(name: projectName) { onEdit?() }
                    }

                    // 明确的拖动把手：拖它可以换分组/排序。
                    DragGrip()
                        .opacity(hovering ? 1 : 0)
                        .frame(width: 14, height: 20)
                        .contentShape(Rectangle())
                        .draggable(task.id) {
                            Text(task.title)
                                .font(.system(size: 12))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                        }
                        .help("拖到别的分组")
                }

                if task.source == .agent {
                    Text("来自 agent")
                        .font(Typo.rowMeta)
                        .foregroundStyle(Palette.tertiary)
                        .lineLimit(1)
                        .padding(.leading, 22 + Metrics.checkGap)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .background(
            // 行里的空白处也能拖；按钮和文字在上面，不影响点击。
            Color.clear
                .contentShape(Rectangle())
                .draggable(task.id) {
                    Text(task.title)
                        .font(.system(size: 12))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                }
        )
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
            Picker("分组", selection: Binding(
                get: { task.projectId ?? "" },
                set: { onSetProject($0.isEmpty ? nil : $0) }
            )) {
                Text("收集箱").tag("")
                ForEach(projects, id: \.id) { project in
                    Text(project.name).tag(project.id)
                }
            }
            if let onOpenProject {
                Button("打开项目") { onOpenProject() }
            }
            Divider()
            Button("删除", role: .destructive) { onDelete() }
        }
    }
}

/// 三排小点，鼠标移上去才出现；专门用来拖动。
struct DragGrip: View {
    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2) {
                    Circle().frame(width: 2, height: 2)
                    Circle().frame(width: 2, height: 2)
                }
            }
        }
        .foregroundStyle(Palette.tertiary)
    }
}

/// 项目 tag：只显示；点一下打开编辑弹窗（项目在那里改）。
struct ProjectTagButton: View {
    let name: String?
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(name.map { "#\($0)" } ?? "＋项目")
                .font(.system(size: 10.5))
                .foregroundStyle(name == nil ? Palette.tertiary : Palette.secondary)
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
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 }
        .help("编辑任务，可改项目")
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
