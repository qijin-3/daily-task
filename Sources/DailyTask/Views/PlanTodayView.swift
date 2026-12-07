import SwiftUI
import AppKit
import DailyTaskKit

/// 每天第一次打开：先问「今天要做什么」，加几条再进清单，也可以直接跳过。
///
/// 这里只列今天还没做完的任务，不展示过去完成的记录。
struct PlanTodayView: View {
    @ObservedObject var model: AppModel

    @State private var draft = ""
    @State private var draftGroup: TaskGroup = .normal
    @State private var lastAddedID: String?
    @State private var pendingProjectId: String?
    @State private var pendingProjectName: String?
    @FocusState private var inputFocused: Bool

    private var projectToken: ProjectToken.Match? { ProjectToken.trailing(in: draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            taskList
            footer
        }
        .padding(.horizontal, Metrics.headerInset)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .frame(width: Metrics.panelWidth)
        .background(Palette.paper)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("今天要做什么？")
                    .font(Typo.hero)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button("跳过") { model.finishPlanning() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.tertiary)
                    .help("今天不再问，直接进清单")
            }
            Text("\(model.today.displayTitle) \(model.today.weekdayTitle) · 加几条重要的，也可以直接跳过")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
        }
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var taskList: some View {
        if model.planTasks.isEmpty {
            Text("还没有任务。先写一条，或者点「跳过」。")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.tertiary)
                .padding(.vertical, 10)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.planTasks.enumerated()), id: \.element.id) { index, task in
                            HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(dotColor(task.group))
                                .frame(width: 5, height: 5)
                                .padding(.top, 6)
                            Text(task.title)
                                .font(Typo.rowTitle)
                                .foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if let name = model.projectName(for: task) {
                                Text("#\(name)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Palette.tertiary)
                            }
                            }
                            .padding(.vertical, 7)
                            .id(task.id)
                            if index < model.planTasks.count - 1 {
                                DashedDivider()
                            }
                        }
                    }
                }
                .onChange(of: lastAddedID) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            .frame(maxHeight: 260)
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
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
                TextField("今天要做的事…", text: $draft)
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
                    .onSubmit(add)
                Button("添加", action: add)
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
                    .frame(width: 300)
                    .padding(.bottom, 40)
                    .transition(.opacity)
                }
            }

            Button {
                model.finishPlanning()
            } label: {
                Text("开始今天")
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
        }
        .padding(.top, 12)
    }

    private func add() {
        var text = draft
        var projectId = pendingProjectId
        if let token = ProjectToken.trailing(in: text) {
            if !token.query.isEmpty {
                projectId = model.projectId(named: token.query) ?? model.createProject(named: token.query)
            }
            text = token.base
        }
        guard model.addTask(text: text, group: draftGroup, projectId: projectId) else { return }
        draft = ""
        pendingProjectId = nil
        pendingProjectName = nil
        // 加完滚到最新一条，别让它躲在列表下面看不见。
        lastAddedID = model.planTasks.last?.id
    }

    private func dotColor(_ group: TaskGroup) -> Color {
        switch group {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }
}
