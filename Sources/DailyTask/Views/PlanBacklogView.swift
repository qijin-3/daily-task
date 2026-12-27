import SwiftUI
import DailyTaskKit

/// 右列：总清单里所有没做完的，按项目分组。普通组默认收起；
/// 含昨天未完成项的组默认展开，让昨日任务在自然列表里整行标红。
struct PlanBacklogColumn: View {
    @ObservedObject var model: AppModel

    @State private var search = ""
    @State private var expanded: Set<String> = []
    @State private var addYesterdayHovering = false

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
        .onAppear { expandGroupsWithYesterday() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("全部未完成")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if !yesterdayTasks.isEmpty {
                    Button {
                        model.addYesterdayToToday()
                    } label: {
                        Text("全部加到今天")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Palette.accentTint))
                            .overlay(
                                Capsule()
                                    .strokeBorder(Palette.accent.opacity(addYesterdayHovering ? 0.45 : 0.22), lineWidth: 1)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { addYesterdayHovering = $0 }
                    .help("把昨天没做完的都排进今天；重点最多 3 个")
                    .accessibilityLabel("将昨天没做完的任务全部加到今天")
                }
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
                    ForEach(groups) { group in
                        groupHeader(group)
                        if searching || expanded.contains(group.id) {
                            ForEach(group.tasks) { task in
                                BacklogTaskRow(
                                    task: task,
                                    isFocusedToday: task.focusDate == model.today,
                                    isFromYesterday: task.focusDate == model.yesterday
                                ) {
                                    model.toggleFocus(task)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// 不单独给昨天分组；含昨日未完成项的项目自然展开，让标红的行直接可见。
    /// 只在打开窗口时做一次，之后用户收起也不强行重新展开。
    private func expandGroupsWithYesterday() {
        guard !yesterdayTasks.isEmpty else { return }
        let groupsWithYesterday = model.unfinishedGroups(matching: "").filter { group in
            group.tasks.contains { $0.focusDate == model.yesterday }
        }
        for group in groupsWithYesterday {
            expanded.insert(group.id)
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
    let isFromYesterday: Bool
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
                } else if isFromYesterday {
                    Text("昨天")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isFromYesterday ? Palette.accentTint : (hovering ? Palette.hover : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isFromYesterday ? Palette.accent.opacity(hovering ? 0.42 : 0.22) : Color.clear,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isFocusedToday ? "从今天拿掉，还留在总清单" : (isFromYesterday ? "昨天没做完，点一下排进今天" : "排进今天"))
    }

    private var dotColor: Color {
        switch task.group {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }
}
