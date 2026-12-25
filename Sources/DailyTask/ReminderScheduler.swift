import Foundation
import AppKit
import UserNotifications
import DailyTaskKit

/// 排晚间提醒：未来 7 天各排一条，数据变了就重排。
///
/// 数量是排的时候算好的（ARCHITECTURE.md §6），所以每次数据变化都要重排。
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    static let identifierPrefix = "dailytask-reminder-"
    private static let askedKey = "dailyTask.reminderAuthorizationAsked"

    private var store: TaskStore?
    private var lastSignature: String?
    private var started = false

    func start(store: TaskStore) {
        guard !started else { return }
        // 没打成 .app 包时（比如开发自检）系统通知不可用，直接跳过，不崩。
        guard Bundle.main.bundleIdentifier != nil else { return }
        started = true
        self.store = store
        requestAuthorizationIfNeeded()
        scheduleIfNeeded(force: true)
        NotificationCenter.default.addObserver(
            forName: .dailyTaskStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleIfNeeded(force: false)
        }
    }

    /// 第一次启动问一次权限；被拒绝就不再反复弹。
    func requestAuthorizationIfNeeded() {
        // 自检时不想弹系统授权框，就设 DAILYTASK_NO_PERMISSION_PROMPT=1。
        guard ProcessInfo.processInfo.environment["DAILYTASK_NO_PERMISSION_PROMPT"] != "1" else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.askedKey) else { return }
        defaults.set(true, forKey: Self.askedKey)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func scheduleIfNeeded(force: Bool) {
        guard let store else { return }
        let settings = store.settings
        let today = store.today

        var counts: [DayKey: Int] = [:]
        for offset in 0..<ReminderPlanner.defaultDays {
            let day = today.adding(days: offset, calendar: store.calendar)
            counts[day] = ReminderPlanner.openCount(on: day, tasks: store.state.tasks)
        }
        let plans = ReminderPlanner.plans(
            today: today,
            openCounts: counts,
            hour: settings.reminderHour,
            minute: settings.reminderMinute,
            plannedToday: settings.lastPlanDay == today.rawValue,
            calendar: store.calendar
        )

        let signature = "\(settings.reminderEnabled)|" + plans.map { "\($0.day.rawValue)\($0.text)" }.joined(separator: "|")
        guard force || signature != lastSignature else { return }
        lastSignature = signature

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(
            withIdentifiers: plans.map { Self.identifierPrefix + $0.day.rawValue }
        )
        guard settings.reminderEnabled else { return }

        let now = Date()
        for plan in plans {
            guard let fireDate = Self.fireDate(for: plan, calendar: store.calendar), fireDate > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "今日清单"
            content.body = plan.text
            content.sound = .default

            var components = DateComponents()
            components.year = Int(plan.day.rawValue.prefix(4))
            components.month = Int(plan.day.rawValue.dropFirst(5).prefix(2))
            components.day = Int(plan.day.rawValue.suffix(2))
            components.hour = plan.hour
            components.minute = plan.minute

            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(
                identifier: Self.identifierPrefix + plan.day.rawValue,
                content: content,
                trigger: trigger
            )
            center.add(request)
        }
    }

    private static func fireDate(for plan: ReminderPlan, calendar: Calendar) -> Date? {
        var components = DateComponents()
        components.year = Int(plan.day.rawValue.prefix(4))
        components.month = Int(plan.day.rawValue.dropFirst(5).prefix(2))
        components.day = Int(plan.day.rawValue.suffix(2))
        components.hour = plan.hour
        components.minute = plan.minute
        return calendar.date(from: components)
    }
}

/// App 的生命周期：设通知代理、启动提醒排程。
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var pendingOpenURL: URL?
    private var readyForURLs = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 别的实例被拒之门外时，会喊我们弹一下清单窗口。
        SingleInstanceGuard.listenForActivationRequests()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        MainActor.assumeIsolated {
            // 更新后系统可能还挂着旧版小组件进程，先清掉；chronod 会按新包重新拉起。
            let versionChanged = AppModel.shared.prepareForLaunch(version: version)
            if versionChanged {
                WidgetRefresh.clearStaleWidgetProcess()
            }
            WidgetRefresh.start()
        }
        RolloverTicker.shared.start(store: AppModel.shared.store, model: AppModel.shared)
        SyncCoordinator.shared.start(model: AppModel.shared)
        MainActor.assumeIsolated { StatusItemController.shared.start(model: AppModel.shared) }
        listenForMCPWrites()
        MainActor.assumeIsolated {
            readyForURLs = true
            if let url = pendingOpenURL {
                pendingOpenURL = nil
                handleOpenURL(url)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            UpdateChecker.shared.check()
        }

        // 没打成 .app 包时系统通知不可用（开发自检），整段跳过。
        guard Bundle.main.bundleIdentifier != nil else { return }
        // 自检/排查时可以关掉提醒，避免弹系统授权框。
        guard ProcessInfo.processInfo.environment["DAILYTASK_NO_REMINDERS"] != "1" else { return }
        UNUserNotificationCenter.current().delegate = self
        ReminderScheduler.shared.start(store: AppModel.shared.store)
    }

    /// 小组件里点「今天」走 `zenday://today`：打开完整的今日清单窗口。
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme?.lowercased() == DailyTaskCrossProcess.urlScheme }) else {
            return
        }
        if readyForURLs {
            MainActor.assumeIsolated { handleOpenURL(url) }
        } else {
            pendingOpenURL = url
        }
    }

    @MainActor
    private func handleOpenURL(_ url: URL) {
        let target = (url.host ?? "").lowercased()
        guard target == "today" || url.path.lowercased().contains("today") else { return }
        WindowManager.shared.showList(day: AppModel.shared.today)
    }

    /// MCP 服务写完后发通知，App 重新读盘。
    private func listenForMCPWrites() {
        DistributedNotificationCenter.default().addObserver(
            forName: DailyTaskCrossProcess.reloadNotificationName,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AppModel.shared.reloadFromDisk()
            }
        }
        // 小组件在沙盒里，有的系统上分布式通知发不出来；达尔文通知兜底。
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            nil,
            { _, _, _, _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        AppModel.shared.reloadFromDisk()
                    }
                }
            },
            DailyTaskCrossProcess.darwinReloadName as CFString,
            nil,
            .deliverImmediately
        )
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    /// 点通知 → 打开当天的清单。
    ///
    /// 系统不允许代码把 MenuBarExtra 弹开，所以这里开一个独立的「清单」窗口。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            WindowManager.shared.showList(day: AppModel.shared.today)
        }
        completionHandler()
    }
}
