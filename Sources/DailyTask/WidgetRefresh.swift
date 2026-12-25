import Foundation
import WidgetKit
import DailyTaskKit

/// 数据一改就让桌面小组件重画时间线（ARCHITECTURE.md §7）。
enum WidgetRefresh {
    private static var started = false

    /// 新版第一次启动时清掉旧版小组件进程（只清当前用户的 ZenDayWidget）。
    /// 旧进程还活着时 chronod 会继续用旧组件描述（例如只支持小号/中号），清掉后才会按新包重新拉起。
    static func clearStaleWidgetProcess() {
        let killall = Process()
        killall.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        killall.arguments = ["-9", "ZenDayWidget"]
        killall.standardOutput = FileHandle.nullDevice
        killall.standardError = FileHandle.nullDevice
        do {
            try killall.run()
            killall.waitUntilExit()
        } catch {
            // 没有旧进程或系统不让杀时不影响启动。
        }
    }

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
