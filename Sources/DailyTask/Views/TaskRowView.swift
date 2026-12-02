import SwiftUI
import DailyTaskKit

/// 一条任务。
///
/// 布局照参考图：前面圆圈，中间标题，右边一条最次要的信息（顺延天数），
/// 项目名和来源放在标题下面一行，都是浅灰，不套胶囊。
struct TaskRowView: View {
    let task: TaskItem
    let projectName: String?
    let onToggle: () -> Void
    let onChangeGroup: () -> Void
    let onDelete: () -> Void
    /// 点项目 tag 时打开对应项目；nil 时 tag 不可点（纯展示）。
    var onOpenProject: (() -> Void)? = nil
    /// 右键菜单里的「编辑…」；nil 不显示这一项。
    var onEdit: (() -> Void)? = nil

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.rowGap) {
            Button(action: onToggle) {
                CircleCheck(isDone: task.isDone, isHovering: hovering)
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            .help(task.isDone ? "取消完成" : "标记完成")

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

            Spacer(minLength: 8)

            if let projectName {
                ProjectTag(name: projectName, onOpen: onOpenProject)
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
            Button(task.group == .important ? "换到「其他」" : "换到「重要」") { onChangeGroup() }
            Divider()
            Button("删除", role: .destructive) { onDelete() }
        }
    }
}

/// 项目小 tag：描边小胶囊，点了跳到那个项目。
struct ProjectTag: View {
    let name: String
    var onOpen: (() -> Void)? = nil

    @State private var hovering = false

    var body: some View {
        Button {
            onOpen?()
        } label: {
            Text("#\(name)")
                .font(.system(size: 10.5))
                .foregroundStyle(hovering && onOpen != nil ? Palette.ink : Palette.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(hovering && onOpen != nil ? Palette.hover : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(onOpen == nil)
        .onHover { hovering = $0 }
        .help(onOpen != nil ? "打开项目「\(name)」" : "项目：\(name)")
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
