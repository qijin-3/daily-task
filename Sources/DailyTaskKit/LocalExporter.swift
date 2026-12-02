import Foundation

/// 一份要同步出去的文件。
public struct ExportedFile: Equatable, Sendable {
    /// 相对数据目录的路径，比如 `today.md`、`days/2026-12-01.md`。
    public var path: String
    public var data: Data
    public var contentType: String

    public init(path: String, data: Data, contentType: String) {
        self.path = path
        self.data = data
        self.contentType = contentType
    }
}

/// 把当前状态写成给人和 agent 看的文件（ARCHITECTURE.md §5）。
///
/// 生成逻辑是纯函数，先落本地再同步；本地也能直接读。
public enum LocalExporter {
    public static let statePath = "state.json"
    public static let schemaPath = "SCHEMA.md"
    public static let todayPath = "today.md"

    public static func files(
        state: AppState,
        snapshots: [DaySnapshot],
        today: DayKey
    ) throws -> [ExportedFile] {
        let projectNames = Dictionary(uniqueKeysWithValues: state.projects.map { ($0.id, $0.name) })
        var files: [ExportedFile] = []

        files.append(
            ExportedFile(
                path: statePath,
                data: try JSONCoding.encode(state),
                contentType: "application/json; charset=utf-8"
            )
        )

        files.append(
            ExportedFile(
                path: schemaPath,
                data: Data(MarkdownRenderer.schemaDocument().utf8),
                contentType: "text/markdown; charset=utf-8"
            )
        )

        files.append(
            ExportedFile(
                path: todayPath,
                data: Data(
                    MarkdownRenderer.todayDocument(
                        day: today,
                        tasks: state.tasks,
                        projectNames: projectNames
                    ).utf8
                ),
                contentType: "text/markdown; charset=utf-8"
            )
        )

        for snapshot in snapshots {
            files.append(
                ExportedFile(
                    path: "days/\(snapshot.date.rawValue).md",
                    data: Data(MarkdownRenderer.dayDocument(snapshot: snapshot, projectNames: projectNames).utf8),
                    contentType: "text/markdown; charset=utf-8"
                )
            )
        }

        for project in state.projects {
            files.append(
                ExportedFile(
                    path: "projects/\(safeFileName(project.name)).md",
                    data: Data(
                        MarkdownRenderer.projectDocument(project: project, tasks: state.tasks).utf8
                    ),
                    contentType: "text/markdown; charset=utf-8"
                )
            )
        }

        return files
    }

    /// 项目名当文件名要挡一下斜杠这类字符。
    public static func safeFileName(_ name: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = name.components(separatedBy: banned).joined(separator: "_")
        return cleaned.isEmpty ? "未命名" : cleaned
    }

    /// 写到本地数据目录，agent 直接读本地也能看。
    public static func write(files: [ExportedFile], paths: StorePaths, storage: FileStorage) throws {
        for file in files {
            let url = paths.root.appendingPathComponent(file.path)
            try storage.write(file.data, to: url)
        }
    }
}
