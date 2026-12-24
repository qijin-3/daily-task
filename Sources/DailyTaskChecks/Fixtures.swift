import Foundation
import DailyTaskKit

/// 测试用的固定数据。
enum Fixtures {
    static func day(_ raw: String) -> DayKey {
        guard let key = DayKey(rawValue: raw) else {
            fatalError("测试用了非法日期：\(raw)")
        }
        return key
    }

    static func date(_ raw: String, hour: Int = 9, minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var components = calendar.dateComponents([.year, .month, .day], from: noon(of: raw))
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components) ?? Date()
    }

    private static func noon(of raw: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let numbers = raw.split(separator: "-").compactMap { Int($0) }
        var components = DateComponents()
        components.year = numbers.first
        components.month = numbers.count > 1 ? numbers[1] : nil
        components.day = numbers.count > 2 ? numbers[2] : nil
        components.hour = 12
        return calendar.date(from: components) ?? Date()
    }

    static func task(
        _ title: String,
        on day: String,
        group: TaskGroup = .normal,
        status: TaskStatus = .open,
        carried: Int = 0,
        focusDate: String? = nil,
        focused: Bool = true,
        projectId: String? = nil,
        doneAt: Date? = nil,
        id: String? = nil
    ) -> Task {
        let date = self.day(day)
        return Task(
            id: id ?? "t_\(day.replacingOccurrences(of: "-", with: ""))_0001",
            title: title,
            group: group,
            projectId: projectId,
            date: date,
            focusDate: focused ? (focusDate.map(self.day) ?? date) : nil,
            carried: carried,
            status: status,
            createdAt: self.date(day),
            doneAt: doneAt,
            source: .me
        )
    }
}

/// 内存存储：不碰磁盘，也能模拟「重启后重新读」。
final class MemoryStorage: FileStorage {
    private(set) var files: [String: Data] = [:]
    private(set) var writeCount = 0

    func read(_ url: URL) throws -> Data? { files[url.path] }

    func write(_ data: Data, to url: URL) throws {
        files[url.path] = data
        writeCount += 1
    }

    func delete(_ url: URL) throws { files[url.path] = nil }

    func move(_ from: URL, to: URL) throws {
        files[to.path] = files[from.path]
        files[from.path] = nil
    }

    func contents(of directory: URL) throws -> [URL] {
        let prefix = directory.path.hasSuffix("/") ? directory.path : directory.path + "/"
        return files.keys
            .filter { $0.hasPrefix(prefix) && !$0.dropFirst(prefix.count).contains("/") }
            .map { URL(fileURLWithPath: $0) }
    }

    func createDirectory(_ url: URL) throws {}

    func exists(_ url: URL) -> Bool { files[url.path] != nil }
}
