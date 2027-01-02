import Foundation
import CryptoKit

/// 一次同步的结果，用来给界面一句轻提示。
public struct SyncReport: Equatable, Sendable {
    public var needsUpload = false
    public var uploadedFiles: [String] = []
    public var inboxFiles: [String] = []
    public var addedTaskCount: Int = 0
    public var rejectedLineCount: Int = 0
    public var message: String?

    public init() {}
}

/// 本机记录：哪些文件上次传过、内容指纹是多少。只在本机用，不传上去。
public struct SyncState: Codable, Equatable, Sendable {
    public var base: AppState?
    public var destination: String?
    public var uploadedHashes: [String: String]

    public init(uploadedHashes: [String: String] = [:]) {
        self.uploadedHashes = uploadedHashes
    }
}

/// 一次同步：先把本地文件写出来并上传，再收 inbox 里 agent 投的任务。
///
/// 先合并网盘状态，再导出派生文件。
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

    public func runOnce(isolation: isolated (any Actor)? = #isolation) async throws -> SyncReport {
        var report = SyncReport()
        let config = store.settings.webdav
        guard paths.root == store.paths.root,
              config == nil || config?.remoteDirectory == client.directory else { throw WebDAVError.notConfigured }
        try await client.ensureCollections()
        var syncState = loadSyncState()
        let destination = client.directoryURL.absoluteString + "|" + client.credentials.account
        if syncState.destination != destination {
            syncState = SyncState()
            syncState.destination = destination
        }
        var conflictCount = 0
        do {
            let incoming = try await client.readState()
            guard store.paths.root == paths.root, config == store.settings.webdav else { throw WebDAVError.notConfigured }
            // Round-trip to the same timestamp precision as the wire format.
            let original = store.state
            let bytes = try JSONCoding.encode(original)
            let local = try JSONCoding.decode(AppState.self, from: bytes)
            guard let disk = try storage.read(paths.stateURL),
                  try JSONCoding.decode(AppState.self, from: disk) == local else {
                throw WebDAVError.unexpectedStatus(412)
            }
            var merged = local
            var condition = "*"
            var upload = true
            if let (data, tag) = incoming {
                let remote = try JSONCoding.decode(AppState.self, from: data)
                let result = try ListMerge(local: local, remote: remote, base: syncState.base)
                merged = result.state
                conflictCount = result.conflicts
                upload = merged.tasks != remote.tasks || merged.projects != remote.projects
                if upload {
                    guard let tag, !tag.isEmpty, tag != "*", !tag.hasPrefix("W/"), !tag.contains(",") else {
                        throw WebDAVError.badPayload("网盘未提供版本标记，已停止覆盖")
                    }
                    condition = tag
                }
                if conflictCount > 0 || (upload && syncState.base == nil) {
                    let backup = paths.backupDirectory.appendingPathComponent(UUID().uuidString)
                    try storage.write(bytes, to: backup.appendingPathComponent("local.json"))
                    try storage.write(data, to: backup.appendingPathComponent("remote.json"))
                }
            } else if syncState.base != nil {
                throw WebDAVError.badPayload("网盘清单已移走，已暂停上传")
            }
            if upload {
                try await client.writeState(JSONCoding.encode(merged), condition: condition)
                report.uploadedFiles.append(LocalExporter.statePath)
            }
            // A new edit while PUT was in flight must not be mistaken for a conflict on retry.
            if upload {
                syncState.base = local
                try saveSyncState(syncState)
            }
            guard store.paths.root == paths.root, store.state == original,
                  try storage.read(paths.stateURL) == disk else { throw WebDAVError.unexpectedStatus(412) }
            if merged != local { try store.acceptRemote(merged) }
            syncState.base = merged
        }

        let exportedState = store.state
        let snapshots = store.snapshotDays().compactMap { store.snapshot(for: $0) }
        let files = try LocalExporter.files(state: store.state, snapshots: snapshots, today: store.today)
            .filter { $0.path != LocalExporter.statePath }
        try LocalExporter.write(files: files, paths: paths, storage: storage)
        for file in files {
            let fingerprint = SyncService.fingerprint(file.data)
            if syncState.uploadedHashes[file.path] == fingerprint { continue }
            try await client.put(file.data, to: file.path, contentType: file.contentType)
            syncState.uploadedHashes[file.path] = fingerprint
            report.uploadedFiles.append(file.path)
        }
        try saveSyncState(syncState)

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

        guard store.paths.root == paths.root else { throw WebDAVError.notConfigured }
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

        report.needsUpload = store.state != exportedState
        report.message = InboxProcessor.summary(
            for: result,
            added: report.addedTaskCount,
            failed: failedTaskCount
        )
        if conflictCount > 0 {
            report.message = "有 \(conflictCount) 处同时修改，已用网盘版本，本机副本保存在 backup"
        }
        return report
    }

    // MARK: - 账本

    private func loadSyncState() -> SyncState {
        guard let data = try? storage.read(paths.syncStateURL),
              let decoded = try? JSONCoding.decode(SyncState.self, from: data)
        else { return SyncState() }
        return decoded
    }

    private func saveSyncState(_ state: SyncState) throws {
        try storage.write(JSONCoding.encode(state), to: paths.syncStateURL)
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
