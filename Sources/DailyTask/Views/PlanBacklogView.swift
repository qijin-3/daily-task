import SwiftUI
import DailyTaskKit

/// 右列：总清单里所有没做完的，按项目分组。默认每组收起。
struct PlanBacklogColumn: View {
    @ObservedObject var model: AppModel

    @State private var search = ""
    @State private var expanded: Set<String> = []

    init(model: AppModel, initialSearch: String = "") {
        _model = ObservedObject(wrappedValue: model)
        _search = State(initialValue: initialSearch)
    }

    private var groups: [ProjectTaskGroup] {
        model.unfinishedGroups(matching: search)
    }

    private var searching: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var yesterdayTasks: [TaskItem] { model.yesterdayUnfinished }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField
            list
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 16)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("全部未完成")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("\(model.totalOpenCount) / \(TaskStore.totalOpenLimit)")
                    .font(Typo.hint)
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
                    .help("总清单里没做完的最多 \(TaskStore.totalOpenLimit) 条")
            }
            Text("按项目分组。点一条排进今天，再点一下拿掉。")
                .font(Typo.hint)
                .foregroundStyle(Palette.tertiary)
        }
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        TextField("搜索未完成的事", text: $search)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Palette.field)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
            .padding(.bottom, 10)
    }

    @ViewBuilder
    private var list: some View {
        if groups.isEmpty {
            VStack(spacing: 6) {
                Text(searching ? "没有找到" : "清单里没有未完成的事")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                Text(searching ? "换个词搜搜看。" : "在左边写一条，就会出现在这里。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !searching, !yesterdayTasks.isEmpty {
                        yesterdaySection
                    }
                    ForEach(groups) { group in
                        groupHeader(group)
                        if searching || expanded.contains(group.id) {
                            ForEach(group.tasks) { task in
                                BacklogTaskRow(task: task, isFocusedToday: task.focusDate == model.today) {
                                    model.toggleFocus(task)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// 「昨天没做完」置顶一块：点一条就排进今天，不用先展开项目。
    private var yesterdaySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("昨天没做完")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("\(yesterdayTasks.count)")
                    .font(Typo.groupCount)
                    .foregroundStyle(Palette.secondary)
                Spacer()
                Text("点一条排进今天")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.tertiary)
            }
            .padding(.top, 2)
            .padding(.bottom, 3)

            ForEach(yesterdayTasks) { task in
                BacklogTaskRow(task: task, isFocusedToday: false) {
                    model.toggleFocus(task)
                }
            }

            DashedDivider()
                .padding(.top, 6)
                .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private func groupHeader(_ group: ProjectTaskGroup) -> some View {
        if searching {
            HStack(spacing: 8) {
                Text(group.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                Spacer()
                Text("\(group.tasks.count)")
                    .font(Typo.groupCount)
                    .foregroundStyle(Palette.secondary)
            }
            .padding(.top, 12)
            .padding(.bottom, 4)
        } else {
            Button {
                if expanded.contains(group.id) {
                    expanded.remove(group.id)
                } else {
                    expanded.insert(group.id)
                }
            } label: {
                HStack(spacing: 8) {
                    Icon(
                        icon: expanded.contains(group.id) ? .caretDown : .caretRight,
                        size: 9,
                        color: Palette.tertiary
                    )
                    Text(group.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                    Spacer()
                    Text("\(group.tasks.count)")
                        .font(Typo.groupCount)
                        .foregroundStyle(Palette.secondary)
                }
                .padding(.top, 12)
                .padding(.bottom, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded.contains(group.id) ? "收起「\(group.name)」" : "展开「\(group.name)」")
        }
    }
}

/// 总清单里的一条：点一下排进 / 拿出今天。
struct BacklogTaskRow: View {
    let task: TaskItem
    let isFocusedToday: Bool
    let onToggle: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5, height: 5)
                    .padding(.top, 5)
                Text(task.title)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isFocusedToday {
                    Text("今天")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(hovering ? Palette.hover : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isFocusedToday ? "从今天拿掉，还留在总清单" : "排进今天")
    }

    private var dotColor: Color {
        switch task.group {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }
}
