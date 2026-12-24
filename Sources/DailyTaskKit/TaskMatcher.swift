import Foundation

/// 在总清单里找相似的未完成项，避免同一条事重复建。
///
/// 只做本地、不分词的模糊匹配：完全相同 > 开头相同 > 包含 > 按顺序出现。
public enum TaskMatcher {
    public static func normalize(_ text: String) -> String {
        text
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "zh_CN")
            )
            .filter { !$0.isWhitespace && !$0.isPunctuation && !$0.isSymbol }
    }

    public static func score(query: String, candidate: String) -> Int? {
        let needle = normalize(query)
        let haystack = normalize(candidate)
        guard !needle.isEmpty, !haystack.isEmpty else { return nil }
        if needle == haystack { return 100 }
        if haystack.hasPrefix(needle) { return 80 }
        if haystack.contains(needle) { return 60 }
        if needle.count >= 2, isSubsequence(needle, of: haystack) { return 40 }
        return nil
    }

    /// 从全部未完成项里挑最像的几条，不包含已完成的。
    public static func suggestions(query: String, among tasks: [Task], limit: Int = 5) -> [Task] {
        guard limit > 0, score(query: query, candidate: query) != nil else { return [] }
        let scored = tasks.enumerated().compactMap { index, task -> (Task, Int, Int)? in
            guard task.status == .open, let value = score(query: query, candidate: task.title) else { return nil }
            return (task, value, index)
        }
        .sorted { left, right in
            if left.1 != right.1 { return left.1 > right.1 }
            return left.2 < right.2
        }
        return scored.prefix(limit).map(\.0)
    }

    /// 去掉空格、标点后完全同名的那一条（只找未完成的）。
    public static func exactMatch(query: String, among tasks: [Task]) -> Task? {
        let needle = normalize(query)
        guard !needle.isEmpty else { return nil }
        return tasks.first { $0.status == .open && normalize($0.title) == needle }
    }

    private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var index = haystack.startIndex
        for character in needle {
            guard let found = haystack[index...].firstIndex(of: character) else { return false }
            index = haystack.index(after: found)
            if index > haystack.endIndex { index = haystack.endIndex }
        }
        return true
    }
}
