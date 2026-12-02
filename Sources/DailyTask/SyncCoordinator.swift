import Foundation
import Combine
import AppKit
import DailyTaskKit

/// 决定「现在要不要同步、用什么连」。
enum SyncConfiguration {
    static let keychain = KeychainStore()

    /// 填齐了账号和密码才返回客户端。
    static func makeClient(settings: AppSettings) -> WebDAVClient? {
        guard let webdav = settings.webdav, webdav.enabled else { return nil }
        let account = webdav.account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.isEmpty,
              let password = keychain.password(account: account),
              !password.isEmpty
        else { return nil }
        return WebDAVClient(
            directory: webdav.directory.isEmpty ? "每日清单" : webdav.directory,
            credentials: WebDAVCredentials(account: account, password: password)
        )
    }

    static func isConfigured(settings: AppSettings) -> Bool {
        makeClient(settings: settings) != nil
    }
}

/// 管同步的节奏：改动后停 5 秒合并一次，每 10 分钟收一次 inbox，失败按 5s/30s/2min/10min 退避重试。
@MainActor
final class SyncCoordinator: ObservableObject {
    static let shared = SyncCoordinator()

    enum Status: Equatable {
        case off
        case idle
        case syncing
        case synced
        case failed(String)

        var text: String {
            switch self {
            case .off: return "同步没开"
            case .idle: return "等待同步"
            case .syncing: return "正在同步…"
            case .synced: return "已同步"
            case .failed(let message): return message
            }
        }

        var isFailure: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var lastReport: SyncReport?

    private var model: AppModel?
    private var debounceItem: DispatchWorkItem?
    private var retryItem: DispatchWorkItem?
    private var pollTimer: Timer?
    private var retryAttempt = 0
    private var isSyncing = false
    private var started = false

    private let debounceInterval: TimeInterval = 5
    private let pollInterval: TimeInterval = 600

    func start(model: AppModel) {
        guard !started else { return }
        started = true
        self.model = model

        NotificationCenter.default.addObserver(
            forName: .dailyTaskStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleSync()
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { _ in
            DispatchQueue.main.async { self.syncNow() }
        }

        refreshStatus()
        if SyncConfiguration.isConfigured(settings: model.settings) {
            syncNow()
        }
    }

    /// 本地改完之后：停 5 秒合并成一次上传。
    func scheduleSync() {
        // 同步过程中自己也会写数据（agent 的任务），不因此再排一次。
        guard !isSyncing else { return }
        guard SyncConfiguration.isConfigured(settings: model?.settings ?? AppSettings()) else { return }
        debounceItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.syncNow()
        }
        debounceItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: item)
        if status == .off { status = .idle }
    }

    func syncNow() {
        guard let model, !isSyncing else { return }
        guard let client = SyncConfiguration.makeClient(settings: model.settings) else {
            status = .off
            return
        }
        isSyncing = true
        status = .syncing

        let service = SyncService(
            store: model.store,
            client: client,
            paths: model.store.paths,
            storage: LocalFileStorage()
        )

        Swift.Task { [weak self] in
            do {
                let report = try await service.runOnce()
                await MainActor.run {
                    self?.isSyncing = false
                    self?.retryAttempt = 0
                    self?.lastReport = report
                    self?.status = .synced
                    if let message = report.message {
                        self?.model?.showToast(message, seconds: 3.2)
                    }
                }
            } catch {
                await MainActor.run {
                    self?.isSyncing = false
                    self?.handle(error)
                }
            }
        }
    }

    private func handle(_ error: Error) {
        let message = (error as? WebDAVError)?.errorDescription ?? error.localizedDescription
        status = .failed(message)

        let retryable = (error as? WebDAVError)?.isRetryable ?? (error is URLError)
        guard retryable, retryAttempt < RetryPolicy.maxAttempts else {
            if !retryable { model?.showToast(message, seconds: 3.6) }
            return
        }
        let delay = RetryPolicy.delay(forAttempt: retryAttempt)
        retryAttempt += 1
        retryItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.syncNow()
        }
        retryItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// 设置改了之后刷新一下状态文字。
    func refreshStatus() {
        guard let model else { return }
        if SyncConfiguration.isConfigured(settings: model.settings) {
            if status == .off { status = .idle }
        } else {
            status = .off
        }
    }

    /// 设置里点了「立即同步」。
    func syncNowFromSettings() {
        retryAttempt = 0
        syncNow()
    }
}
