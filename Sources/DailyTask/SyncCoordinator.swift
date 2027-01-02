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
            serverURL: normalizedServer(webdav.server),
            directory: webdav.remoteDirectory,
            credentials: WebDAVCredentials(account: account, password: password)
        )
    }

    static func isConfigured(settings: AppSettings) -> Bool {
        makeClient(settings: settings) != nil
    }

    /// 地址可以不带 https、结尾不带斜杠；填错就退回默认的坚果云。
    static func normalizedServer(_ raw: String) -> URL {
        let fallback = URL(string: "https://dav.jianguoyun.com/dav/")!
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return fallback }
        if !text.contains("://") { text = "https://" + text }
        guard var components = URLComponents(string: text), components.host != nil else {
            return fallback
        }
        components.scheme = components.scheme ?? "https"
        if components.path.isEmpty {
            components.path = "/"
        } else if !components.path.hasSuffix("/") {
            components.path += "/"
        }
        return components.url ?? fallback
    }
}

/// 管同步的节奏，三种方式：
/// - 自动：本机改动后停 5 秒合并一次上传；另按间隔检查网盘上的新任务。
/// - 手动：只在用户点「立即同步」时跑。
/// - 定时：按设置的间隔跑。
///
/// 失败按 5s/30s/2min/10min 退避重试（手动模式不偷偷重试）。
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
    private var client: WebDAVClient?
    private var debounceItem: DispatchWorkItem?
    private var retryItem: DispatchWorkItem?
    private var timer: Timer?
    private var retryAttempt = 0
    private var isSyncing = false
    private var started = false
    private var applyGeneration = 0
    private var appliedConfig: WebDAVSettings?

    private let debounceInterval: TimeInterval = 5

    func start(model: AppModel) {
        guard !started else { return }
        started = true
        self.model = model

        NotificationCenter.default.addObserver(
            forName: .dailyTaskStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSync() }
        }

        NotificationCenter.default.addObserver(
            forName: .dailyTaskSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.appliedConfig != self.model?.settings.webdav else { return }
                self.applySettings()
            }
        }

        applySettings(syncOnStart: true)
    }

    /// 设置变了（方式、间隔、地址）就重排定时器；不额外发请求。
    ///
    /// 钥匙串可能弹系统授权，读密码放到后台线程，界面不跟着卡住。
    func applySettings(syncOnStart: Bool = false, explicit: Bool = false) {
        debounceItem?.cancel()
        retryItem?.cancel()
        timer?.invalidate()
        timer = nil
        applyGeneration += 1
        let generation = applyGeneration

        guard let model else {
            client = nil
            if status != .syncing { status = .off }
            return
        }
        client = nil
        let settings = model.settings
        appliedConfig = settings.webdav
        guard let webdav = settings.webdav, webdav.enabled else {
            client = nil
            if status != .syncing { status = .off }
            return
        }

        Swift.Task.detached {
            let newClient = SyncConfiguration.makeClient(settings: settings)
            await MainActor.run {
                guard self.applyGeneration == generation else { return }
                self.finishApply(client: newClient, webdav: webdav, syncOnStart: syncOnStart)
                if explicit { self.syncNow() }
            }
        }
    }

    private func finishApply(client newClient: WebDAVClient?, webdav: WebDAVSettings, syncOnStart: Bool) {
        guard let newClient else {
            client = nil
            if status != .syncing { status = .off }
            return
        }

        client = newClient
        if status == .off { status = .idle }

        let interval = TimeInterval(max(webdav.intervalMinutes, 1) * 60)
        switch webdav.syncMode {
        case .manual:
            break
        case .automatic, .scheduled:
            let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                Swift.Task { @MainActor in self?.syncNow() }
            }
            t.tolerance = min(60, interval * 0.1)
            timer = t
        }

        if syncOnStart, webdav.syncMode != .manual { syncNow() }
    }

    /// 本地改完之后：停 5 秒合并成一次上传。只有自动模式这样做。
    func scheduleSync() {
        // 同步过程中自己也会写数据（agent 的任务），不因此再排一次。
        guard !isSyncing else { return }
        guard let webdav = model?.settings.webdav,
              webdav.enabled,
              webdav.syncMode == .automatic,
              client != nil
        else { return }

        debounceItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.syncNow()
        }
        debounceItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: item)
    }

    func syncNow() {
        guard let model, let client, !isSyncing else { return }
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
                let report = try await service.runOnce(isolation: MainActor.shared)
                await MainActor.run {
                    self?.isSyncing = false
                    self?.retryAttempt = 0
                    self?.lastReport = report
                    self?.status = .synced
                    if report.needsUpload { self?.scheduleSync() }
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
        // 手动模式不偷偷重试，失败就停在界面上。
        guard model?.settings.webdav?.syncMode != .manual else { return }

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
        if client != nil {
            if status == .off { status = .idle }
        } else if model.settings.webdav?.enabled != true {
            status = .off
        }
    }

    /// 设置里点了「立即同步」。
    func syncNowFromSettings() {
        retryAttempt = 0
        applySettings(explicit: true)
    }
}
