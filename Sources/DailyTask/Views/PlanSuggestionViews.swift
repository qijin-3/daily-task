import SwiftUI
import DailyTaskKit

/// 输入时浮在输入框上方的「清单里已有相似的」列表。
struct MatchSuggestionList: View {
    @ObservedObject var model: AppModel
    let matches: [TaskItem]
    let onPick: (TaskItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("清单里已有相似的，点一下排进今天")
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiary)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)
            ForEach(matches) { task in
                Button { onPick(task) } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(dotColor(task.group))
                            .frame(width: 5, height: 5)
                        Text(task.title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if task.focusDate == model.today {
                            Text("已在今天")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Palette.secondary)
                        }
                        if let name = model.projectName(for: task) {
                            Text("#\(name)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Palette.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Palette.paper)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
        )
        .padding(.horizontal, 14)
        .shadow(color: Color.black.opacity(0.10), radius: 10, y: 3)
    }

    private func dotColor(_ group: TaskGroup) -> Color {
        switch group {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }
}

/// 安排窗口左列的一行：排进今天的一条，右边一个「拿掉」。
struct PlanFocusRow: View {
    let task: TaskItem
    let projectName: String?
    let onRemove: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(task.title)
                .font(Typo.rowTitle)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .onDrag { NSItemProvider(object: task.id as NSString) }
            if let projectName {
                ProjectTag(name: projectName)
            }
            Spacer(minLength: 8)
            DragGrip()
                .frame(width: 10, height: 18)
                .opacity(hovering ? 0.9 : 0)
                .help("拖到别的分组或位置")
                .onDrag { NSItemProvider(object: task.id as NSString) }
            Button(action: onRemove) {
                Text("×")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.tertiary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0.55)
            .help("从今天拿掉，还留在总清单里")
            .accessibilityLabel("把「\(task.title)」从今天拿掉")
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(hovering ? Palette.hover : Color.clear)
        )
        .background(
            // 空白处也能拖。
            Color.clear
                .contentShape(Rectangle())
                .onDrag { NSItemProvider(object: task.id as NSString) }
        )
        .onHover { hovering = $0 }
    }
}
