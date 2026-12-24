import Foundation

/// 一行文字的解析结果。App 里打字和 agent 投递文件用同一套写法。
public struct ParsedTaskLine: Equatable, Sendable {
    public var title: String
    public var group: TaskGroup
    public var projectName: String?

    public init(title: String, group: TaskGroup, projectName: String? = nil) {
        self.title = title
        self.group = group
        self.projectName = projectName
    }
}

/// 一行一条任务：
///
/// ```
/// - [重要] 周五前交报销 #日常
/// - 回复王工的邮件
/// ```
///
/// - `[重要]` / `[关注]` 可选，缺省归「正常」。
/// - `#项目名` 可选，项目不存在就自动建。
/// - 其余是标题。
public enum TaskTextParser {
    public static func parse(
        line rawLine: String,
        defaultGroup: TaskGroup = .normal,
        parseProject: Bool = true
    ) -> ParsedTaskLine? {
        var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        // 标题行、分隔线不算任务。
        if line.hasPrefix("#") { return nil }
        if line.allSatisfy({ $0 == "-" || $0 == "=" || $0 == "*" || $0 == "_" }) { return nil }

        // 去掉列表符号：- * • 1.
        line = stripListMarker(line)
        line = line.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }

        var group = defaultGroup
        if line.hasPrefix("[重点]") {
            group = .important
            line = String(line.dropFirst("[重点]".count)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("【重点】") {
            group = .important
            line = String(line.dropFirst("【重点】".count)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("[重要]") {
            group = .important
            line = String(line.dropFirst("[重要]".count)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("【重要】") {
            group = .important
            line = String(line.dropFirst("【重要】".count)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("[关注]") {
            group = .watching
            line = String(line.dropFirst("[关注]".count)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("【关注】") {
            group = .watching
            line = String(line.dropFirst("【关注】".count)).trimmingCharacters(in: .whitespaces)
        }

        // 勾选标记不算内容（agent 可能照抄 today.md 的格式）。
        for marker in ["[ ] ", "[x] ", "[X] "] where line.hasPrefix(marker) {
            line = String(line.dropFirst(marker.count))
            break
        }
        if line == "[ ]" || line == "[x]" || line == "[X]" { return nil }

        var projectName: String?
        var words: [String] = []
        for token in line.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
            if parseProject, token.hasPrefix("#"), token.count > 1 {
                if projectName == nil {
                    projectName = String(token.dropFirst())
                }
                continue
            }
            words.append(token)
        }

        let title = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return ParsedTaskLine(title: title, group: group, projectName: projectName)
    }

    private static func stripListMarker(_ line: String) -> String {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") || line.hasPrefix("+ ") {
            return String(line.dropFirst(2))
        }
        // 1. 2) 这种编号
        var digits = ""
        var rest = Substring(line)
        while let first = rest.first, first.isNumber {
            digits.append(first)
            rest = rest.dropFirst()
        }
        if !digits.isEmpty, rest.hasPrefix(". ") || rest.hasPrefix(") ") {
            return String(rest.dropFirst(2))
        }
        return line
    }
}

/// 任务编号：`t_20261201_7f3a`。生成后不再变，agent 靠它指代某一条。
public enum TaskID {
    public static func make(on day: DayKey) -> String {
        let compact = day.rawValue.replacingOccurrences(of: "-", with: "")
        return "t_\(compact)_\(randomSuffix())"
    }

    public static func makeProjectID(name: String) -> String {
        "p_\(randomSuffix())\(abs(name.hashValue) % 97)"
    }

    private static func randomSuffix() -> String {
        let alphabet = Array("0123456789abcdef")
        return String((0..<4).map { _ in alphabet.randomElement() ?? "0" })
    }
}
