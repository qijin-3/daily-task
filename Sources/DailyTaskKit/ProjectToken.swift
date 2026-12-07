import Foundation

/// 输入框里最后一个 `#项目名` 标记。
///
/// 只认末尾、不含空格的那一段：`买牛奶 #日常` 里是「日常」；
/// `# 标题` 这种中间带空格的算正文。
public enum ProjectToken {
    public struct Match: Equatable, Sendable {
        public var base: String
        public var query: String

        public init(base: String, query: String) {
            self.base = base
            self.query = query
        }
    }

    public static func trailing(in text: String) -> Match? {
        guard let hash = text.lastIndex(of: "#") else { return nil }
        let query = String(text[text.index(after: hash)...])
        guard !query.contains(where: { $0.isWhitespace || $0 == "#" }) else { return nil }
        let base = String(text[..<hash]).trimmingCharacters(in: .whitespacesAndNewlines)
        return Match(base: base, query: query)
    }
}
