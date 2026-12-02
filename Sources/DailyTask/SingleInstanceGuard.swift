import AppKit
import Darwin
import Foundation
import DailyTaskKit

/// 只允许开一份。
///
/// 做法：启动时在数据目录里抢一个文件锁（`flock`）。
/// - 抢到了：正常启动，锁一直拿着，进程退出时系统自动释放。
/// - 没抢到：说明已经有一份在跑。给那一份发个消息让它把清单窗口弹出来，
///   自己直接退出——这样用户点第二下也有反应，不会默默地什么也没发生。
///
/// 排查/自检要同时跑多份时，设 `DAILYTASK_ALLOW_MULTIPLE=1`。
enum SingleInstanceGuard {
    static let allowMultipleEnvironmentKey = "DAILYTASK_ALLOW_MULTIPLE"
    static let showListNotification = Notification.Name("com.jin.dailytask.showList")
    private static let lockFileName = ".instance.lock"

    /// 进程活着期间一直持有的锁。不关它，退出时系统会释放。
    private static var lockDescriptor: Int32 = -1

    /// 返回 true 表示可以继续启动。
    @discardableResult
    static func ensureSingleInstance(paths: StorePaths = .default) -> Bool {
        if ProcessInfo.processInfo.environment[allowMultipleEnvironmentKey] == "1" {
            return true
        }
        try? FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)

        let lockURL = paths.root.appendingPathComponent(lockFileName)
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, 0o644)
        // 打不开锁文件就别挡着启动（比如目录没权限）。
        guard descriptor >= 0 else { return true }

        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            lockDescriptor = descriptor
            return true
        }

        close(descriptor)
        askRunningInstanceToShowList()
        return false
    }

    /// 让已经在跑的那一份把清单窗口弹出来。
    static func askRunningInstanceToShowList() {
        DistributedNotificationCenter.default().postNotificationName(
            showListNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    /// 已经在跑的那一份：收到消息就把清单窗口叫出来。
    @MainActor
    static func listenForActivationRequests() {
        DistributedNotificationCenter.default().addObserver(
            forName: showListNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                FileHandle.standardError.write(Data("收到激活请求：弹出清单窗口\n".utf8))
                WindowManager.shared.showList(day: AppModel.shared.today)
                let visible = NSApplication.shared.windows.filter { $0.isVisible }.count
                FileHandle.standardError.write(Data("当前可见窗口数：\(visible)\n".utf8))
            }
        }
    }
}
