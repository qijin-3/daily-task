import AppKit
import Foundation
import DailyTaskKit

/// 跨天检查：启动、系统唤醒、每 5 分钟各看一次（ARCHITECTURE.md §3）。
///
/// 不做这件事的话，App 挂一晚上，早上点开还是昨天的清单。
@MainActor
final class RolloverTicker {
    static let shared = RolloverTicker()

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var started = false

    func start(store: TaskStore, model: AppModel) {
        guard !started else { return }
        started = true

        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            DispatchQueue.main.async {
                Self.check(store: store, model: model)
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            DispatchQueue.main.async {
                Self.check(store: store, model: model)
            }
        }
    }

    private static func check(store: TaskStore, model: AppModel) {
        if store.rolloverIfNeeded() {
            model.refreshAfterRollover()
        }
    }
}
