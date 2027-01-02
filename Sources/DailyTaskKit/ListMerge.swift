import Foundation

/// Deletions remain in the task array as tombstones. Missing IDs alone never delete rows.
public struct ListMerge {
    public var state: AppState
    public var conflicts = 0

    public init(local: AppState, remote: AppState, base: AppState?) throws {
        guard remote.version == AppState.currentVersion else {
            throw WebDAVError.badPayload("清单版本不兼容，请两台设备都更新 ZenDay")
        }
        state = local
        state.tasks = try Self.rows(local.tasks, remote.tasks, base?.tasks ?? [], &conflicts)
        state.projects = try Self.rows(local.projects, remote.projects, base?.projects ?? [], &conflicts)
        if state != local { state.updatedAt = max(local.updatedAt, remote.updatedAt) }
    }

    private static func rows<T: Identifiable & Equatable>(
        _ local: [T], _ remote: [T], _ base: [T], _ conflicts: inout Int
    ) throws -> [T] {
        for items in [local, remote, base] {
            guard Set(items.map(\.id)).count == items.count else {
                throw WebDAVError.badPayload("清单里有重复编号，已停止同步")
            }
        }
        let previous = Dictionary(uniqueKeysWithValues: base.map { ($0.id, $0) })
        var pending = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        var result = remote.map { other -> T in
            guard let mine = pending.removeValue(forKey: other.id), mine != other else { return other }
            if other == previous[other.id] { return mine }
            if mine != previous[other.id] { conflicts += 1 }
            return other
        }
        result.append(contentsOf: local.filter { pending[$0.id] != nil })
        return result
    }
}
