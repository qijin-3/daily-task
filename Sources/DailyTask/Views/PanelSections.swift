import SwiftUI
import AppKit
import DailyTaskKit

/// 菜单栏小窗里「过去某天」的内容：完成总结块 + 只读列表。
struct PastDaySection: View {
    @ObservedObject var model: AppModel
    let snapshot: DaySnapshot

    var body: some View {
        AutoSizedScroll {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    CompletionSummaryView(
                        done: snapshot.done,
                        previousDone: model.previousDayDone(for: model.viewDate),
                        compareLabel: "前一天",
                        planned: snapshot.planned
                    )
                    Spacer()
                    if snapshot.estimated == true {
                        Text("按任务反推")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Palette.tertiary)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 4)

                ForEach(Array(snapshot.items.enumerated()), id: \.element.taskId) { index, item in
                    PastDayRowView(item: item, projectName: projectName(for: item))
                    if index < snapshot.items.count - 1 {
                        DashedDivider()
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
    @State private var skipSubmit = false
    @State private var pendingProjectId: String?
    @State private var pendingProjectName: String?
    var inputFocused: FocusState<Bool>.Binding

    private var projectToken: ProjectToken.Match? { ProjectToken.trailing(in: draft) }

    var body: some View {
        VStack(spacing: 0) {
            DashedDivider()
            if model.isPastDay {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("过去的日子只读，改不了。")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("回到今天") { model.backToToday() }
                        .buttonStyle(.plain)
                        .font(Typo.hint)
                        .foregroundStyle(Palette.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
        TextField(model.isViewingToday ? "要做的事…" : "提前排一件…", text: $draft)
            .textFieldStyle(.plain)
            .font(Typo.input)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: Metrics.inputRadius)
                    .fill(Palette.field)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.inputRadius)
                    .strokeBorder(inputFocused.wrappedValue ? Palette.secondary : Palette.hairline, lineWidth: 1)
            )
            .focused(inputFocused)
            .onSubmit {
                if skipSubmit {
                    skipSubmit = false
                    return
                }
                submit(group: model.selectedGroup)
            }
            .onKeyPress(keys: [.return]) { press in
                guard press.modifiers.contains(.command) else {
                    skipSubmit = false
                    return .ignored
                }
                submit(group: .important)
                skipSubmit = true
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

    private func submit(group: TaskGroup) {
        var text = draft
        var projectId = pendingProjectId
        if let token = ProjectToken.trailing(in: text) {
            if !token.query.isEmpty {
                projectId = model.projectId(named: token.query) ?? model.createProject(named: token.query)
            }
            text = token.base
        }
        guard model.addTask(text: text, group: group, projectId: projectId) else { return }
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
