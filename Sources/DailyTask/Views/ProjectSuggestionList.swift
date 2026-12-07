import SwiftUI
import DailyTaskKit

/// 输入框打了 `#` 之后，在下面列出已有分组；没有匹配就给「新建」。
struct ProjectSuggestionList: View {
    @ObservedObject var model: AppModel
    let query: String
    let onPick: (String) -> Void
    let onCreate: (String) -> Void

    private var matches: [Project] {
        let filtered = query.isEmpty
            ? model.projects
            : model.projects.filter { $0.name.localizedCaseInsensitiveContains(query) }
        return Array(filtered.prefix(5))
    }

    private var showsCreate: Bool {
        !query.isEmpty && !model.projects.contains { $0.name == query }
    }

    var body: some View {
        VStack(spacing: 0) {
            if matches.isEmpty && !showsCreate {
                Text("还没有分组。输入名字就能新建。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            }

            ForEach(matches) { project in
                Button { onPick(project.id) } label: {
                    row(prefix: "#", text: project.name, tint: Palette.secondary)
                }
                .buttonStyle(.plain)
            }

            if showsCreate {
                Button { onCreate(query) } label: {
                    row(prefix: "＋", text: "新建分组「\(query)」", tint: Palette.accent)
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

    private func row(prefix: String, text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Text(prefix)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(tint)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}
