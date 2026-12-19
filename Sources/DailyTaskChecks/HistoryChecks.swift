import Foundation
import DailyTaskKit

/// 回看分组的纯逻辑校验：完成 / 未完成，组内按重要性排序。
enum HistoryChecks {
    static func run() throws {
        groupsAndOrder()
        sameGroupKeepsOriginalOrder()
        skipEmptyGroups()
    }

    private static func item(
        _ title: String,
        group: TaskGroup,
        result: DaySnapshot.Item.Result,
        id: String
    ) -> DaySnapshot.Item {
        DaySnapshot.Item(
            taskId: id,
            title: title,
            group: group,
            result: result,
            carriedTo: result == .carried ? Fixtures.day("2026-12-02") : nil
        )
    }

    private static func groupsAndOrder() {
        let snapshot = DaySnapshot(
            date: Fixtures.day("2026-12-01"),
            planned: 6,
            done: 3,
            items: [
                item("做完-正常", group: .normal, result: .done, id: "a"),
                item("没做-重要", group: .important, result: .carried, id: "b"),
                item("做完-重要", group: .important, result: .done, id: "c"),
                item("没做-正常", group: .normal, result: .carried, id: "d"),
                item("删掉-关注", group: .watching, result: .deleted, id: "e"),
                item("做完-关注", group: .watching, result: .done, id: "f"),
            ]
        )
        let groups = snapshot.historyGroups()
        expectEqual(groups.count, 2, "两组都在")
        expectEqual(groups[0].title, "完成")
        expectEqual(groups[1].title, "未完成")
        expectEqual(groups[0].items.map(\.taskId), ["c", "a", "f"], "完成组按重要 → 正常 → 关注")
        expectEqual(groups[1].items.map(\.taskId), ["b", "d", "e"], "未完成组包含顺延和删掉的，按重要性排")
        expect(groups[1].isDone == false, "第二组是未完成")
    }

    private static func sameGroupKeepsOriginalOrder() {
        let snapshot = DaySnapshot(
            date: Fixtures.day("2026-12-01"),
            planned: 3,
            done: 3,
            items: [
                item("先加的", group: .normal, result: .done, id: "first"),
                item("后加的", group: .normal, result: .done, id: "second"),
                item("重要的", group: .important, result: .done, id: "important"),
            ]
        )
        let groups = snapshot.historyGroups()
        expectEqual(groups[0].items.map(\.taskId), ["important", "first", "second"], "同一档保持当天原顺序")
    }

    private static func skipEmptyGroups() {
        let onlyDone = DaySnapshot(
            date: Fixtures.day("2026-12-01"),
            planned: 1,
            done: 1,
            items: [item("唯一的", group: .normal, result: .done, id: "only")]
        )
        expectEqual(onlyDone.historyGroups().count, 1, "没有未完成的就不显示那组")

        let empty = DaySnapshot(date: Fixtures.day("2026-12-01"), planned: 0, done: 0, items: [])
        expectEqual(empty.historyGroups().count, 0, "空快照不显示空分组")
    }
}
