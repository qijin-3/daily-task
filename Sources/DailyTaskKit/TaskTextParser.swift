import Foundation

/// 一行文字的解析结果。App 里打字和 agent 投递文件用同一套写法。
public struct ParsedTaskLine: Equatable, Sendable {
    public var title: String
    public var group: TaskGroup
    public var projectName: String?
    /// 输入里带了 `@today`：明确要排进今天，标题里不带这个命令。
    public var focusToday: Bool

    public init(title: String, group: TaskGroup, projectName: String? = nil, focusToday: Bool = false) {
        self.title = title
        self.group = group
        self.projectName = projectName
        self.focusToday = focusToday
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
/// - `@today`（大小写不敏感，可在任意位置、可紧跟前面的字）可选：这个任务排进今天，标题里去掉它。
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

        // 快捷命令 @today 放在哪一段都能认；从标题里拿掉，只留下「排进今天」的意图。
        let command = stripTodayCommand(from: line)
        line = command.text
        guard !line.isEmpty else { return nil }
        if line.allSatisfy({ $0 == "-" || $0 == "=" || $0 == "*" || $0 == "_" }) { return nil }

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
        return ParsedTaskLine(title: title, group: group, projectName: projectName, focusToday: command.found)
    }

    /// 输入框里是否带了 `@today` 命令（不含标题计算）。
    public static func containsTodayCommand(in line: String) -> Bool {
        stripTodayCommand(from: line).found
    }

    /// 只把 `@today` 命令从输入里拿掉，并按标题规则收拢多余空格。
    public static func strippingTodayCommand(in line: String) -> String {
        stripTodayCommand(from: line).text
    }

    private static let todayCommandRegex = try! NSRegularExpression(
        pattern: "(?<![A-Za-z0-9_])[@＠]today(?![A-Za-z0-9_])",
        options: [.caseInsensitive]
    )

    /// 只认词边界上的 @today：前面的字可以是中文或标点（支持「买菜@today」），
    /// 但不会把 `name@today.com` 这类地址当命令。
    private static func stripTodayCommand(from line: String) -> (text: String, found: Bool) {
        let range = NSRange(line.startIndex..., in: line)
        guard todayCommandRegex.firstMatch(in: line, range: range) != nil else {
            return (line, false)
        }
        let stripped = todayCommandRegex.stringByReplacingMatches(in: line, range: range, withTemplate: "")
        let collapsed = stripped
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return (collapsed, true)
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
