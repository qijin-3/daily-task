import SwiftUI
import DailyTaskKit

/// 编辑任务的弹窗内容：改标题。项目在清单里点标签换。
struct EditTaskView: View {
    @ObservedObject var model: AppModel
    let task: TaskItem
    let onClose: () -> Void

    @State private var text: String
    @FocusState private var focused: Bool

    init(model: AppModel, task: TaskItem, onClose: @escaping () -> Void) {
        self.model = model
        self.task = task
        self.onClose = onClose
        // 项目名回填进输入框，不动它保存后项目不变。
        var initial = task.title
        if let name = model.projectName(for: task) {
            initial += " #\(name)"
        }
        _text = State(initialValue: initial)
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
                        .strokeBorder(focused ? Palette.accent : Palette.hairline, lineWidth: 1)
                )
                .focused($focused)
                .onSubmit(save)

            Text("换项目：在清单里点任务上的项目标签。")
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiary)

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

    private func save() {
        model.updateText(task, text: text)
        onClose()
    }
}
