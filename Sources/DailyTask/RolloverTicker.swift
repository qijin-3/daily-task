import AppKit
import Foundation
import DailyTaskKit

/// 跨天检查：启动、系统唤醒、每 5 分钟各看一次（ARCHITECTURE.md §3）。
///
/// 新的一天开始时不只换日期，也会在设置的时间自动弹出「今日安排」。
@MainActor
final class RolloverTicker {
    static let shared = RolloverTicker()

    private var timer: Timer?
    private var boundaryTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?
    private weak var store: TaskStore?
    private weak var model: AppModel?
    private var started = false

    func start(store: TaskStore, model: AppModel) {
        guard !started else { return }
        started = true
        self.store = store
        self.model = model

        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.check() }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.check(prompt: false)
                self?.scheduleBoundary()
            }
        }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .dailyTaskSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.check()
                self?.scheduleBoundary()
            }
        }

        scheduleBoundary()
        // 等菜单栏图标建好再检查一次：App 启动晚于今天开始时间时，也要弹出来。
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.check() }
    }

    private func check(prompt: Bool = true) {
        guard let store, let model else { return }
        if store.rolloverIfNeeded() {
            model.refreshAfterRollover()
        }
        if prompt {
            StatusItemController.shared.showDailyPromptIfNeeded()
        }
    }

    /// 每天到设置的「新的一天开始时间」时，准点检查一次。
    private func scheduleBoundary() {
        boundaryTimer?.invalidate()
        guard let store else { return }
        let now = Date()
        let calendar = store.calendar
        let startOfToday = calendar.startOfDay(for: now)
        let offset = store.settings.dayBoundaryHour * 60 + store.settings.dayBoundaryMinute
        var target = calendar.date(byAdding: .minute, value: offset, to: startOfToday) ?? now
        if target <= now {
            target = calendar.date(byAdding: .day, value: 1, to: target) ?? now.addingTimeInterval(86400)
        }
        let timer = Timer(timeInterval: max(target.timeIntervalSince(now), 1), repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.check()
                self?.scheduleBoundary()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        boundaryTimer = timer
    }
}
