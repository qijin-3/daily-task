import SwiftUI
import DailyTaskKit

/// 编辑任务的弹窗：改标题、改所属项目。项目不再靠标题里的 `#`。
struct EditTaskView: View {
    @ObservedObject var model: AppModel
    let task: TaskItem
    let onClose: () -> Void

    @State private var text: String
    @State private var projectId: String?
    @State private var creatingProject = false
    @State private var newProjectName = ""
    @FocusState private var focused: Bool
    @FocusState private var newProjectFocused: Bool

    init(model: AppModel, task: TaskItem, onClose: @escaping () -> Void) {
        self.model = model
        self.task = task
        self.onClose = onClose
        _text = State(initialValue: task.title)
        _projectId = State(initialValue: task.projectId)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("任务", text: $text)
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
                        .strokeBorder(focused ? Palette.secondary : Palette.hairline, lineWidth: 1)
                )
                .focused($focused)
                .onSubmit(save)

            HStack(spacing: 8) {
                Text("项目")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                Picker("", selection: projectBinding) {
                    Text("收集箱").tag("")
                    ForEach(model.projects, id: \.id) { project in
                        Text(project.name).tag(project.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 170)
                Button("＋ 新建项目") {
                    creatingProject.toggle()
                    newProjectName = ""
                    if creatingProject {
                        DispatchQueue.main.async { newProjectFocused = true }
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Palette.accent)
                Spacer()
            }

            if creatingProject {
                HStack(spacing: 8) {
                    TextField("新项目名字", text: $newProjectName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .focused($newProjectFocused)
                        .onSubmit(createProject)
                    Button("创建", action: createProject)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
            }

            HStack {
                Spacer()
                Button("取消") { onClose() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(Palette.paper)
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
    }

    private var projectBinding: Binding<String> {
        Binding(
            get: { projectId ?? "" },
            set: { projectId = $0.isEmpty ? nil : $0 }
        )
    }

    private func createProject() {
        let name = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard let id = model.createProject(named: name) else { return }
        projectId = id
        newProjectName = ""
        creatingProject = false
    }

    private func save() {
        model.updateText(task, text: text)
        model.setProject(task, to: projectId)
        onClose()
    }
}
