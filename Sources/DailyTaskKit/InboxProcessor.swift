import Foundation

/// inbox 里的一个文件。
public struct InboxFile: Equatable, Sendable {
    public var name: String
    public var content: String

    public init(name: String, content: String) {
        self.name = name
        self.content = content
    }
}

/// 一行没看懂的内容，进 `inbox/rejected/`。
public struct RejectedLine: Equatable, Sendable {
    public var file: String
    public var line: String

    public init(file: String, line: String) {
        self.file = file
        self.line = line
    }
}

/// 处理 inbox 的结果：能变成任务的、看不懂的、处理完要挪走的文件。
public struct InboxResult: Equatable, Sendable {
    public var tasks: [ParsedTaskLine]
    /// 和 `tasks` 一一对应的来源文件名，用来把加不进去的那份留在 rejected。
    public var taskFiles: [String]
    public var rejected: [RejectedLine]
    public var processedFiles: [String]

    public init(
        tasks: [ParsedTaskLine] = [],
        taskFiles: [String] = [],
        rejected: [RejectedLine] = [],
        processedFiles: [String] = []
    ) {
        self.tasks = tasks
        self.taskFiles = taskFiles
        self.rejected = rejected
        self.processedFiles = processedFiles
    }

    public var isEmpty: Bool { tasks.isEmpty && rejected.isEmpty && processedFiles.isEmpty }
}

/// agent 往 `inbox/` 丢的文件怎么变成任务（ARCHITECTURE.md §5）。
///
/// 幂等靠「处理后把文件移走」，不靠内容比对。
public enum InboxProcessor {
    /// 只收 `.txt`，`done/` 和 `rejected/` 里的不算。
    public static func parse(files: [InboxFile]) -> InboxResult {
        var result = InboxResult()
        for file in files.sorted(by: { $0.name < $1.name }) {
            guard file.name.lowercased().hasSuffix(".txt") else { continue }
            result.processedFiles.append(file.name)

            for rawLine in file.content.split(separator: "\n", omittingEmptySubsequences: false) {
                let line = String(rawLine)
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                // 标题行和分隔线是排版，不是错误。
                if trimmed.hasPrefix("#") || trimmed.allSatisfy({ $0 == "-" || $0 == "=" }) {
                    continue
                }
                if let parsed = TaskTextParser.parse(line: line) {
                    result.tasks.append(parsed)
                    result.taskFiles.append(file.name)
                } else {
                    result.rejected.append(RejectedLine(file: file.name, line: trimmed))
                }
            }
        }
        return result
    }

    /// 处理过的文件挪到 `inbox/done/`，看不懂的整行留到 `inbox/rejected/`。
    public static func archiveDestination(
        forFile name: String,
        rejected: [RejectedLine],
        failedFiles: Set<String> = []
    ) -> ArchiveDestination {
        if rejected.contains(where: { $0.file == name }) || failedFiles.contains(name) {
            return .rejected
        }
        return .done
    }

    public enum ArchiveDestination: Equatable, Sendable {
        case done
        case rejected
    }

    /// 给界面的那句轻提示。
    public static func summary(for result: InboxResult, added: Int? = nil, failed: Int = 0) -> String? {
        var parts: [String] = []
        let addedCount = added ?? result.tasks.count
        if addedCount > 0 {
            parts.append("agent 加了 \(addedCount) 条")
        }
        if failed > 0 {
            parts.append("有 \(failed) 条没加进去，先存到一边了")
        }
        if !result.rejected.isEmpty {
            parts.append("有 \(result.rejected.count) 行没看懂")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "，")
    }
}
