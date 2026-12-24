import Foundation
import CryptoKit

/// 一次同步的结果，用来给界面一句轻提示。
public struct SyncReport: Equatable, Sendable {
    public var uploadedFiles: [String] = []
    public var inboxFiles: [String] = []
    public var addedTaskCount: Int = 0
    public var rejectedLineCount: Int = 0
    public var message: String?

    public init() {}
}

/// 本机记录：哪些文件上次传过、内容指纹是多少。只在本机用，不传上去。
public struct SyncState: Codable, Equatable, Sendable {
    public var uploadedHashes: [String: String]

    public init(uploadedHashes: [String: String] = [:]) {
        self.uploadedHashes = uploadedHashes
    }
}

/// 一次同步：先把本地文件写出来并上传，再收 inbox 里 agent 投的任务。
///
/// 冲突按「本机为准」处理；覆盖前先把远端旧版落到 `backup/`（见 `backupRemoteFile`）。
public final class SyncService {
    private let store: TaskStore
    private let client: WebDAVClient
    private let paths: StorePaths
    private let storage: FileStorage

    public init(store: TaskStore, client: WebDAVClient, paths: StorePaths, storage: FileStorage) {
        self.store = store
        self.client = client
        self.paths = paths
        self.storage = storage
    }

    public func runOnce() async throws -> SyncReport {
        var report = SyncReport()

        // 1. 生成本地文件（顺带让 agent 直接读本地也能看到）
        let snapshots = store.snapshotDays().compactMap { store.snapshot(for: $0) }
        let files = try LocalExporter.files(state: store.state, snapshots: snapshots, today: store.today)
        try LocalExporter.write(files: files, paths: paths, storage: storage)

        // 2. 目录（幂等，第一次同步必须先建出来，否则 PUT 会 409）
        try await client.ensureCollections()

        // 3. 只传变了的（省请求，避开限流）
        var syncState = loadSyncState()
        for file in files {
            let fingerprint = SyncService.fingerprint(file.data)
            if syncState.uploadedHashes[file.path] == fingerprint { continue }
            try await client.put(file.data, to: file.path, contentType: file.contentType)
            syncState.uploadedHashes[file.path] = fingerprint
            report.uploadedFiles.append(file.path)
        }
        saveSyncState(syncState)

        // 4. 收 inbox
        let inboxEntries: [WebDAVEntry]
        do {
            inboxEntries = try await client.propfind("inbox")
        } catch WebDAVError.notFound {
            inboxEntries = []
        }

        var payloads: [InboxFile] = []
        for entry in inboxEntries where !entry.isCollection && entry.path.lowercased().hasSuffix(".txt") {
            let name = entry.name
            guard !name.isEmpty else { continue }
            let data = try await client.get("inbox/\(name)")
            payloads.append(InboxFile(name: name, content: String(decoding: data, as: UTF8.self)))
            report.inboxFiles.append(name)
        }

        // 5. 变成任务
        let result = InboxProcessor.parse(files: payloads)
        var failedFiles: Set<String> = []
        var failedTaskCount = 0
        for (index, line) in result.tasks.enumerated() {
            if store.addTask(parsed: line, source: .agent) != nil {
                report.addedTaskCount += 1
            } else {
                failedTaskCount += 1
                if index < result.taskFiles.count {
                    failedFiles.insert(result.taskFiles[index])
                }
            }
        }
        report.rejectedLineCount = result.rejected.count

        // 6. 归档：处理完的挪到 done/，有看不懂行的整份挪到 rejected/
        for name in result.processedFiles {
            let destination = InboxProcessor.archiveDestination(
                forFile: name,
                rejected: result.rejected,
                failedFiles: failedFiles
            )
            let folder = destination == .done ? "inbox/done" : "inbox/rejected"
            try await client.move(from: "inbox/\(name)", to: "\(folder)/\(name)")
        }

        report.message = InboxProcessor.summary(
            for: result,
            added: report.addedTaskCount,
            failed: failedTaskCount
        )
        return report
    }

    // MARK: - 账本

    private func loadSyncState() -> SyncState {
        guard let data = try? storage.read(paths.syncStateURL),
              let decoded = try? JSONCoding.decode(SyncState.self, from: data)
        else { return SyncState() }
        return decoded
    }

    private func saveSyncState(_ state: SyncState) {
        guard let data = try? JSONCoding.encode(state) else { return }
        try? storage.write(data, to: paths.syncStateURL)
    }

    static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 覆盖远端前先把旧版拉下来存到本地 `backup/`。
    public func backupRemoteFile(path: String) async throws {
        let existing: Data
        do {
            existing = try await client.get(path)
        } catch WebDAVError.notFound {
            return
        }
        let stamp = ISO8601.string(from: Date()).replacingOccurrences(of: ":", with: "")
        let name = (path as NSString).lastPathComponent
        let url = paths.backupDirectory.appendingPathComponent("\(name).\(stamp)")
        try storage.write(existing, to: url)
    }
}
