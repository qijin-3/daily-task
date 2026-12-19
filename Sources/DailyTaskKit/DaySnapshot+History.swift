import Foundation

public extension DaySnapshot {
    /// 回看某天时的两组：做完的、没做完的。
    struct HistoryGroup: Sendable {
        public let isDone: Bool
        public let items: [Item]

        public var title: String { isDone ? "完成" : "未完成" }
    }

    /// 完成 / 未完成两组；组内按重要性排（重要 → 正常 → 关注），同一档保持当天原顺序。
    func historyGroups() -> [HistoryGroup] {
        let done = items.enumerated().filter { $0.element.result == .done }
        let undone = items.enumerated().filter { $0.element.result != .done }
        return [
            HistoryGroup(isDone: true, items: ordered(done)),
            HistoryGroup(isDone: false, items: ordered(undone)),
        ].filter { !$0.items.isEmpty }
    }

    private func ordered(_ entries: [(offset: Int, element: Item)]) -> [Item] {
        entries
            .sorted { left, right in
                let a = left.element.group.sortOrder
                let b = right.element.group.sortOrder
                return a == b ? left.offset < right.offset : a < b
            }
            .map(\.element)
    }
}
