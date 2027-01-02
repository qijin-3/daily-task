import Foundation

/// 文件读写的最小接口。测试里换成内存实现，正式跑用磁盘。
public protocol FileStorage: AnyObject {
    func read(_ url: URL) throws -> Data?
    func write(_ data: Data, to url: URL) throws
    func delete(_ url: URL) throws
    func move(_ from: URL, to: URL) throws
    func contents(of directory: URL) throws -> [URL]
    func createDirectory(_ url: URL) throws
    func exists(_ url: URL) -> Bool
}

public enum StorageError: LocalizedError {
    case coordinationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .coordinationFailed(let reason):
            return "文件被占用，没能写入：\(reason)"
        }
    }
}

/// 磁盘存储：写临时文件 + rename 原子替换；App 与小组件之间用 NSFileCoordinator 协调。
public final class LocalFileStorage: FileStorage {
    private let fileManager: FileManager
    private let lock = NSLock()

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func read(_ url: URL) throws -> Data? {
        var coordinationError: NSError?
        var result: Data?
        var thrown: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
            do {
                result = try Data(contentsOf: target)
            } catch {
                thrown = error
            }
        }
        if let thrown {
            // 文件不存在不算错，调用方按「还没有」处理。
            if (thrown as NSError).code == NSFileReadNoSuchFileError { return nil }
            throw thrown
        }
        if coordinationError != nil, result == nil { return nil }
        return result
    }

    public func write(_ data: Data, to url: URL) throws {
        try createDirectory(url.deletingLastPathComponent())
        lock.lock()
        defer { lock.unlock() }

        var attempt = 0
        while true {
            var coordinationError: NSError?
            var thrown: Error?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
                do {
                    try Self.atomicWrite(data, to: target, fileManager: fileManager)
                } catch {
                    thrown = error
                }
            }
            if let thrown { throw thrown }
            if let coordinationError {
                // 拿不到协调就重试一次，不静默丢。
                if attempt == 0 {
                    attempt += 1
                    continue
                }
                throw StorageError.coordinationFailed(coordinationError.localizedDescription)
            }
            return
        }
    }

    private static func atomicWrite(_ data: Data, to url: URL, fileManager: FileManager) throws {
        let directory = url.deletingLastPathComponent()
        let temp = directory.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        try data.write(to: temp, options: .atomic)
        if fileManager.fileExists(atPath: url.path) {
            _ = try? fileManager.removeItem(at: url)
        }
        try fileManager.moveItem(at: temp, to: url)
    }

    public func delete(_ url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    public func move(_ from: URL, to: URL) throws {
        try createDirectory(to.deletingLastPathComponent())
        if fileManager.fileExists(atPath: to.path) {
            _ = try? fileManager.removeItem(at: to)
        }
        try fileManager.moveItem(at: from, to: to)
    }

    public func contents(of directory: URL) throws -> [URL] {
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        return try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
    }

    public func createDirectory(_ url: URL) throws {
        guard !fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func exists(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path)
    }
}

/// 数据放哪儿。
///
/// 约定（ARCHITECTURE.md §2.1）：App Group 容器是唯一真源。
/// 本机没有签名身份、拿不到 App Group 时退到 `~/Library/Application Support/DailyTask/`，
/// 这一步是临时替代，等签名到位再切回容器（见 ARCHITECTURE.md「工程与构建」）。
public struct StorePaths: Sendable {
    public static let appGroupIdentifier = "group.local.dailytask"
    public static let environmentOverrideKey = "DAILYTASK_DATA_DIR"

    public let root: URL

    public let baseRoot: URL

    public init(root: URL) {
        self.root = root
        self.baseRoot = root
    }

    private init(base: URL, key: String) {
        baseRoot = base
        root = base.appendingPathComponent("lists").appendingPathComponent(key)
    }

    public func selected(_ config: WebDAVSettings?) -> StorePaths {
        guard let config, let name = config.listName else { return StorePaths(root: baseRoot) }
        let identity = [config.server, config.account, config.directory, name].joined(separator: "\u{0}")
        return StorePaths(base: baseRoot, key: SyncService.fingerprint(Data(identity.utf8)))
    }

    public static var `default`: StorePaths {
        if let override = ProcessInfo.processInfo.environment[environmentOverrideKey], !override.isEmpty {
            return StorePaths(root: URL(fileURLWithPath: (override as NSString).expandingTildeInPath))
        }
        // 菜单栏版落在普通 Application Support。
        //
        // 以前用 App Group 容器，但 macOS 26 上每次替换 ad-hoc 签名的新版本，
        // 容器的保护记录就失效，open() 会一直卡住（App 起不来、别的进程也读不了）。
        // 小组件暂缓，等有 Xcode 和稳定签名再切回 App Group（见 ARCHITECTURE.md）。
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return StorePaths(root: support.appendingPathComponent("DailyTask", isDirectory: true))
    }

    public var stateURL: URL { root.appendingPathComponent("state.json") }
    public var settingsURL: URL { baseRoot.appendingPathComponent("settings.json") }
    public var daysDirectory: URL { root.appendingPathComponent("days", isDirectory: true) }
    public var backupDirectory: URL { root.appendingPathComponent("backup", isDirectory: true) }
    /// 只在本机用的同步账本（不传到坚果云）。
    public var syncStateURL: URL { root.appendingPathComponent("sync-state.json") }
    public var inboxDirectory: URL { root.appendingPathComponent("inbox", isDirectory: true) }
    public var inboxDoneDirectory: URL { inboxDirectory.appendingPathComponent("done", isDirectory: true) }
    public var inboxRejectedDirectory: URL { inboxDirectory.appendingPathComponent("rejected", isDirectory: true) }

    public func snapshotURL(for day: DayKey) -> URL {
        daysDirectory.appendingPathComponent("\(day.rawValue).json")
    }

    public func dayKey(fromSnapshotFile url: URL) -> DayKey? {
        let name = url.deletingPathExtension().lastPathComponent
        return DayKey(rawValue: name)
    }
}
