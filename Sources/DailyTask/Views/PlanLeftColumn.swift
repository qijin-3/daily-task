import SwiftUI
import AppKit
import DailyTaskKit

/// 左列：今天要做的 + 输入框 + 「进入今天」。
struct PlanLeftColumn: View {
    @ObservedObject var model: AppModel
    let onEnterToday: () -> Void

    @State private var draft = ""
    @State private var draftGroup: TaskGroup = .normal
    @State private var pendingProjectId: String?
    @State private var pendingProjectName: String?
    @State private var lastAddedID: String?
    @State private var skipSubmit = false
    @FocusState private var inputFocused: Bool

    private var todayOpen: [TaskItem] { model.planTasks }
    private var cleanedDraft: String { TaskTextParser.strippingTodayCommand(in: draft) }
    private var projectToken: ProjectToken.Match? { ProjectToken.trailing(in: cleanedDraft) }
    private var similar: [TaskItem] {
        guard projectToken == nil else { return [] }
        return model.similarUnfinished(for: cleanedDraft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            focusList
            footer
        }
        .padding(.leading, 22)
        .padding(.trailing, 22)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .onAppear {
            DispatchQueue.main.async { inputFocused = true }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今天要做的")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("\(model.today.monthDayTitle) \(model.today.weekdayTitle) · 排好了点「进入今天」")
                    .font(Typo.hint)
                    .foregroundStyle(Palette.tertiary)
            }
            Spacer()
            Text("\(todayOpen.count) 条")
                .font(Typo.hint)
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
        }
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var focusList: some View {
        if todayOpen.isEmpty {
            VStack(spacing: 6) {
                Text("今天还空着")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                Text("在下面写一件想做的事，或者从右边挑一条。")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(TaskGroup.allCases, id: \.self) { group in
                            let items = todayOpen.filter { $0.group == group }
                            groupLabel(group, count: items.count)
                                .onDrop(of: [.plainText], isTargeted: nil) { providers, _ in
                                    handleDrop(providers) { id in
                                        model.move(id, to: group, at: items.count)
                                    }
                                }
                            if items.isEmpty {
                                Text("拖一条到这里")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Palette.tertiary)
                                    .padding(.vertical, 5)
                            } else {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, task in
                                    PlanFocusRow(
                                        task: task,
                                        projectName: model.projectName(for: task),
                                        onRemove: { removeFromToday(task) }
                                    )
                                    .onDrop(of: [.plainText], isTargeted: nil) { providers, location in
                                        handleDrop(providers) { id in
                                            let after = location.y > 16
                                            model.move(id, to: group, at: after ? index + 1 : index)
                                        }
                                    }
                                    .id(task.id)
                                    if index < items.count - 1 {
                                        DashedDivider()
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .onChange(of: lastAddedID) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }

    private func groupLabel(_ group: TaskGroup, count: Int) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor(group))
                .frame(width: Metrics.dot, height: Metrics.dot)
            Text(group.displayName)
                .font(Typo.groupLabel)
                .tracking(1)
                .foregroundStyle(Palette.secondary)
            Spacer()
            Text("\(count)")
                .font(Typo.groupCount)
                .foregroundStyle(Palette.secondary)
        }
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashedDivider()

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

            HStack(spacing: 8) {
                GroupToggle(selected: $draftGroup)
                inputField
                Button("添加") { add() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.accent)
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
                            inputFocused = true
                        },
                        onCreate: { name in
                            if let id = model.createProject(named: name) {
                                pendingProjectId = id
                                pendingProjectName = name
                                draft = token.base
                                inputFocused = true
                            }
                        }
                    )
                    .frame(width: 400)
                    .padding(.bottom, 38)
                    .transition(.opacity)
                } else if !similar.isEmpty {
                    MatchSuggestionList(
                        model: model,
                        matches: similar,
                        onPick: { pickExisting($0) }
                    )
                    .frame(width: 440)
                    .padding(.bottom, 38)
                    .transition(.opacity)
                }
            }

            Button(action: onEnterToday) {
                Text("进入今天")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.inputRadius)
                            .fill(Palette.ink)
                    )
            }
            .buttonStyle(.plain)
            .help("结束安排，打开今天的清单")
        }
        .padding(.top, 6)
    }

    private var inputField: some View {
        TextField("今天想做的事…", text: $draft)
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
                    .strokeBorder(inputFocused ? Palette.secondary : Palette.hairline, lineWidth: 1)
            )
            .focused($inputFocused)
            .onSubmit {
                if skipSubmit {
                    skipSubmit = false
                    return
                }
                add()
            }
            .onKeyPress(keys: [.return]) { press in
                guard press.modifiers.contains(.command) else {
                    skipSubmit = false
                    return .ignored
                }
                add(group: .important)
                skipSubmit = true
                return .handled
            }
    }

    private func dotColor(_ group: TaskGroup) -> Color {
        switch group {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }

    /// 回车或「添加」：有完全同名的那条就直接排进来，不重复建。
    private func add(group: TaskGroup? = nil) {
        var text = TaskTextParser.strippingTodayCommand(in: draft)
        var requestedProjectName: String?
        if let token = ProjectToken.trailing(in: text) {
            if !token.query.isEmpty { requestedProjectName = token.query }
            text = token.base
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let existing = model.exactUnfinishedMatch(for: trimmed) {
            guard model.addExistingToToday(existing) else { return }
            draft = ""
            pendingProjectId = nil
            pendingProjectName = nil
            lastAddedID = existing.id
            return
        }

        let projectId = pendingProjectId
            ?? requestedProjectName.flatMap { model.createProject(named: $0) }
        guard let task = model.addTaskForToday(
            text: trimmed,
            group: group ?? draftGroup,
            projectId: projectId
        ) else { return }
        draft = ""
        pendingProjectId = nil
        pendingProjectName = nil
        lastAddedID = task.id
    }

    private func pickExisting(_ task: TaskItem) {
        guard model.addExistingToToday(task) else { return }
        draft = ""
        pendingProjectId = nil
        pendingProjectName = nil
        lastAddedID = task.id
    }

    private func removeFromToday(_ task: TaskItem) {
        if !model.store.setFocus(task.id, on: nil), let message = model.store.lastErrorMessage {
            model.showToast(message, seconds: 3.2)
        }
    }

    /// 拖过来的任务 id。
    private func handleDrop(_ providers: [NSItemProvider], action: @escaping (String) -> Void) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String else { return }
            DispatchQueue.main.async { action(id) }
        }
        return true
    }
}
