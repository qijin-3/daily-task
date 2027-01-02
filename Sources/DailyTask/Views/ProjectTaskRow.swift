import SwiftUI
import DailyTaskKit

/// 项目里的一条任务：可以勾选，标着日期；右键改所属项目或重要性。
struct ProjectTaskRow: View {
    let task: TaskItem
    var projectName: String? = nil
    var isFocusedToday: Bool = false
    var onToggle: () -> Void = {}
    var onSetGroup: (TaskGroup) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.rowGap) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: Metrics.checkGap) {
                    Button(action: onToggle) {
                        CircleCheck(isDone: task.isDone)
                            .accessibilityLabel(task.title)
                            .accessibilityValue(task.isDone ? "已完成" : "未完成")
                    }
                    .buttonStyle(.plain)
                    .help(task.isDone ? "取消完成" : "标记完成")

                    Text(task.title)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        onSetGroup(task.group.next)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(groupColor)
                                .frame(width: 5, height: 5)
                            Text(task.group.displayName)
                                .font(.system(size: 11.5))
                                .foregroundStyle(task.group == .important ? Palette.accent : Palette.secondary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("点一下切换：正常 → 重点 → 关注")
                }

                metaLine
                    .padding(.leading, 22 + Metrics.checkGap)
            }
        }
        .padding(.vertical, 11)
    }

    private var groupColor: Color {
        switch task.group {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }

    private var metaLine: some View {
        HStack(spacing: 6) {
            if let projectName {
                ProjectTag(name: projectName)
            }
            Text(task.date.shortTitle)
            if isFocusedToday {
                Text("今天")
                    .foregroundStyle(Palette.accent)
            }
            if task.status == .deleted {
                Text("删掉了")
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Palette.tertiary)
    }
}
