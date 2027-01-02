import SwiftUI
import AppKit
import DailyTaskKit

/// 菜单栏小窗里「过去某天」的内容：完成总结块 + 只读列表。
struct PastDaySection: View {
    @ObservedObject var model: AppModel
    let snapshot: DaySnapshot

    private var groups: [DaySnapshot.HistoryGroup] { snapshot.historyGroups() }

    var body: some View {
        AutoSizedScroll {
            VStack(alignment: .leading, spacing: 0) {
                CompletionSummaryView(done: snapshot.done)
                .padding(.top, 12)
                .padding(.bottom, 4)

                ForEach(groups, id: \.title) { group in
                    GroupHeaderView(
                        title: group.title,
                        dotColor: group.isDone ? Palette.secondary : Palette.tertiary,
                        count: group.items.count
                    )
                    ForEach(Array(group.items.enumerated()), id: \.element.taskId) { index, item in
                        PastDayRowView(item: item, projectName: projectName(for: item))
                        if index < group.items.count - 1 {
                            DashedDivider()
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.listInset)
            .padding(.bottom, 6)
        }
    }

    private func projectName(for item: DaySnapshot.Item) -> String? {
        model.store.projectName(for: item.projectId)
    }
}

/// 菜单栏小窗的底部：过去只读提示，或今天的输入框。
/// 输入框自己的草稿、焦点、键盘快捷键都收在这里。
struct PanelFooter: View {
    @ObservedObject var model: AppModel

    @State private var draft = ""
    @State private var receipt: String?
    @State private var receiptID = 0
    @State private var pendingProjectId: String?
    @State private var pendingProjectName: String?
    var inputFocused: FocusState<Bool>.Binding

    private var projectToken: ProjectToken.Match? { ProjectToken.trailing(in: draft) }

    var body: some View {
        VStack(spacing: 0) {
            DashedDivider()
            if model.isPastDay {
                HStack {
                    Spacer()
                    Button("回到今天") { model.backToToday() }
                        .buttonStyle(.plain)
                        .font(Typo.hint)
                        .foregroundStyle(Palette.pen)
                }
                .padding(.horizontal, Metrics.headerInset)
                .padding(.top, 10)
                .padding(.bottom, 12)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if let pendingProjectName {
                        HStack(spacing: 4) {
                            Text("#\(pendingProjectName)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Palette.secondary)
                            Button {
                                pendingProjectId = nil
                                self.pendingProjectName = nil
                            } label: {
                                Text("×")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.tertiary)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                        }
                    }

                    HStack(spacing: 10) {
                        GroupToggle(selected: $model.selectedGroup)
                        inputField
                        if model.isViewingToday {
                            Button("＋今天") { submit(group: model.selectedGroup, today: true) }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Palette.pen)
                                .help("加入今天（⌥↵）")
                                .accessibilityLabel("加入今天")
                                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let token = projectToken {
                            ProjectSuggestionList(
                                model: model,
                                query: token.query,
                                onPick: { id in
                                    pendingProjectId = id
                                    pendingProjectName = model.projects.first { $0.id == id }?.name
                                    draft = token.base
                                    inputFocused.wrappedValue = true
                                },
                                onCreate: { name in
                                    if let id = model.createProject(named: name) {
                                        pendingProjectId = id
                                        pendingProjectName = name
                                        draft = token.base
                                        inputFocused.wrappedValue = true
                                    }
                                }
                            )
                            .frame(width: 300)
                            .padding(.bottom, 40)
                            .transition(.opacity)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 10)
            }
        }
        .background(navigationShortcuts)
    }

    private var inputField: some View {
        TextField(receipt ?? (model.isViewingToday ? "回车记到总清单…" : "提前排一件…"), text: $draft)
            .task(id: receiptID) {
                guard receipt != nil else { return }
                try? await Swift.Task.sleep(for: .milliseconds(1600))
                if !Swift.Task.isCancelled { receipt = nil }
            }
            .onChange(of: draft) { _, value in if !value.isEmpty { receipt = nil } }
            .onChange(of: model.viewDate) { receipt = nil }
            .textFieldStyle(.plain)
            .font(Typo.input)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .captureSurface(focused: inputFocused.wrappedValue)
            .focused(inputFocused)
            .help(model.isViewingToday ? "回车记到总清单，⌥↵ 加入今天，⌘↵ 加为重点，也可输入 @today" : "回车排到这一天，输入 @today 则加入今天")
            .onSubmit { submit(group: model.selectedGroup) }
            .onKeyPress(keys: [.return]) { press in
                let today = model.isViewingToday && press.modifiers.contains(.option)
                guard today || press.modifiers.contains(.command) else { return .ignored }
                submit(group: press.modifiers.contains(.command) ? .important : model.selectedGroup, today: today)
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                guard draft.isEmpty else { return .ignored }
                model.step(press.key == .leftArrow ? -1 : 1)
                return .handled
            }
    }

    /// 焦点不在输入框时，左右键直接切日期。
    @ViewBuilder
    private var navigationShortcuts: some View {
        if !inputFocused.wrappedValue {
            Group {
                Button("") { model.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("") { model.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func submit(group: TaskGroup, today: Bool = false) {
        var text = draft
        var projectId = pendingProjectId
        if let token = ProjectToken.trailing(in: text) {
            if !token.query.isEmpty {
                projectId = model.projectId(named: token.query) ?? model.createProject(named: token.query)
            }
            text = token.base
        }
        if today || TaskTextParser.containsTodayCommand(in: text) {
            guard let added = model.addTaskForToday(text: text, group: group, projectId: projectId) else { return }
            receipt = model.isCollapsed(added.group) ? "已加入今天 · " + added.group.displayName : "已加入今天"
        } else if model.isViewingToday {
            guard model.addTask(text: text, group: group, projectId: projectId) else { return }
            receipt = "已记到总清单"
        } else {
            guard model.addPlannedTask(text: text, group: group, projectId: projectId, on: model.viewDate) != nil
            else { return }
        }
        receiptID += 1
        draft = ""
        pendingProjectId = nil
        pendingProjectName = nil
    }
}

/// 底部轻提示：一次性，不打断手上的事；删除时带「撤销」。
struct PanelToast: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let message = model.toast {
            HStack(spacing: 10) {
                Text(message)
                    .font(Typo.toast)
                    .foregroundStyle(Palette.paper)
                if model.canUndoDelete {
                    Button("撤销") { model.undoDelete() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.paper)
                        .underline()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(Palette.toastBackground))
            .padding(.bottom, 10)
            .transition(reduceMotion ? .identity : .opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: message)
        }
    }
}
