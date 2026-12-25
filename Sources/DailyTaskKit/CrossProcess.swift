import Foundation
import CoreFoundation

/// App 与小组件之间的小约定：同一个小组件 kind、同一个「数据变了」通知名、
/// 以及小组件在沙盒里怎么找到 App 的数据目录。
public enum DailyTaskCrossProcess {
    /// WidgetKit 的 kind，App 刷新和小组件自己刷新都用它。
    public static let widgetKind = "ZenDayWidget"
    /// 外部改了 state.json 后喊 App 重新读盘的通知名（沿用 MCP 已有名字）。
    public static let reloadNotificationName = Notification.Name("com.jin.dailytask.reloadFromDisk")
    public static let darwinReloadName = "com.jin.dailytask.reloadFromDisk"
    /// 小组件里点「今天」：让 App 打开今天的完整清单。
    public static let urlScheme = "zenday"
    public static let openTodayURL = URL(string: "zenday://today")!

    /// 小组件勾选后：喊正在跑的 App 重新读盘（两种都发，哪种通都行）。
    public static func notifyAppToReload() {
        DistributedNotificationCenter.default().postNotificationName(
            reloadNotificationName,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(darwinReloadName as CFString),
            nil,
            nil,
            true
        )
    }

    /// 小组件在沙盒里不能直接用 `applicationSupportDirectory`（那会落到自己的容器里）。
    /// 这里拿真实用户目录，拼出 App 的数据目录；沙盒权限由小组件的
    /// home-relative 例外放行这一条路径。
    public static var sharedStorePaths: StorePaths {
        if let override = ProcessInfo.processInfo.environment[StorePaths.environmentOverrideKey], !override.isEmpty {
            return StorePaths.default
        }
        if let passwd = getpwuid(getuid()), let dir = passwd.pointee.pw_dir {
            let home = String(cString: dir)
            return StorePaths(
                root: URL(fileURLWithPath: home, isDirectory: true)
                    .appendingPathComponent("Library/Application Support/DailyTask", isDirectory: true)
            )
        }
        return StorePaths.default
    }
}
