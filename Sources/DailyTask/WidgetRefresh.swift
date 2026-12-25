import Foundation
import WidgetKit
import DailyTaskKit

/// 数据一改就让桌面小组件重画时间线（ARCHITECTURE.md §7）。
enum WidgetRefresh {
    private static var started = false

    @MainActor
    static func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(
            forName: .dailyTaskStateDidChange,
            object: nil,
            queue: .main
        ) { _ in
            WidgetCenter.shared.reloadTimelines(ofKind: DailyTaskCrossProcess.widgetKind)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: DailyTaskCrossProcess.widgetKind)
    }
}
