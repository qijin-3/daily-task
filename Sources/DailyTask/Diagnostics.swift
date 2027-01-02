import AppKit
import SwiftUI
import Foundation
import DailyTaskKit

/// 排查用：`DailyTask --print-paths` 打印数据落在哪、App Group 能不能用。
///
/// 本机没有签名身份时拿不到 App Group 容器，数据会退到
/// `~/Library/Application Support/DailyTask/`——这一步要能被看见，不能靠猜。
enum Diagnostics {
    static func printIfRequested() {
        guard CommandLine.arguments.contains("--print-paths") else { return }
        let paths = TaskStore().paths
        let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: StorePaths.appGroupIdentifier
        )
        print("数据目录：\(paths.root.path)")
        print("App Group 容器：\(group?.path ?? "不可用")")
        print("state.json：\(FileManager.default.fileExists(atPath: paths.stateURL.path) ? "已存在" : "还没有")")
        print("settings.json：\(FileManager.default.fileExists(atPath: paths.settingsURL.path) ? "已存在" : "还没有")")
        exit(0)
    }

    /// 排查用：`DailyTask --login-item status|enable|disable` 看/改登录项。
    static func loginItemIfRequested() {
        guard let index = CommandLine.arguments.firstIndex(of: "--login-item"),
              index + 1 < CommandLine.arguments.count
        else { return }
        let action = CommandLine.arguments[index + 1]
        print("status-before：\(LaunchAtLogin.debugStatus)")
        do {
            switch action {
            case "enable": try LaunchAtLogin.set(true)
            case "disable": try LaunchAtLogin.set(false)
            default: break
            }
        } catch {
            print("失败：\(error.localizedDescription)")
            exit(2)
        }
        print("status-after：\(LaunchAtLogin.debugStatus)")
        exit(0)
    }

    /// 排查用：`DailyTask --sync-check` 立刻同步一次，把结果打出来再退出。
    ///
    /// 不弹界面、不看菜单栏，用来确认「钥匙串、地址、目录、权限」哪一步卡住。
    static func syncCheckIfRequested() {
        guard CommandLine.arguments.contains("--sync-check") else { return }
        let paths = StorePaths.default
        let storage = LocalFileStorage()
        let store = TaskStore(paths: paths, storage: storage)
        guard let webdav = store.settings.webdav, webdav.enabled else {
            print("同步没开：设置里打开网盘同步再试")
            exit(1)
        }
        let account = webdav.account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.isEmpty else {
            print("没填账号")
            exit(1)
        }
        guard let password = KeychainStore().password(account: account), !password.isEmpty else {
            print("钥匙串里没有 \(account) 的密码：回设置里重填一次")
            exit(2)
        }
        let client = WebDAVClient(
            serverURL: SyncConfiguration.normalizedServer(webdav.server),
            directory: webdav.remoteDirectory,
            credentials: WebDAVCredentials(account: account, password: password)
        )
        let service = SyncService(store: store, client: client, paths: store.paths, storage: storage)
        print("同步：\(client.serverURL.absoluteString) → \(webdav.remoteDirectory)")

        let semaphore = DispatchSemaphore(value: 0)
        var summary = ""
        Swift.Task {
            do {
                let report = try await service.runOnce()
                var parts = ["上传 \(report.uploadedFiles.count) 个文件"]
                if !report.inboxFiles.isEmpty { parts.append("收件箱 \(report.inboxFiles.count) 个") }
                if report.addedTaskCount > 0 { parts.append("新增 \(report.addedTaskCount) 条任务") }
                if report.rejectedLineCount > 0 { parts.append("看不懂 \(report.rejectedLineCount) 行") }
                if let message = report.message { parts.append(message) }
                summary = "成功：" + parts.joined(separator: "，")
            } catch {
                summary = "失败：" + ((error as? WebDAVError)?.errorDescription ?? error.localizedDescription)
            }
            semaphore.signal()
        }
        semaphore.wait()
        print(summary)
        exit(summary.hasPrefix("成功") ? 0 : 3)
    }

    /// 排查用：`DailyTask --dump-state` 打印今天算哪天、有多少任务、各在哪天。
    static func dumpStateIfRequested() {
        guard CommandLine.arguments.contains("--dump-state") else { return }
        let paths = TaskStore().paths
        let storage = LocalFileStorage()
        guard let data = try? storage.read(paths.stateURL) else {
            print("没有 state.json：\(paths.stateURL.path)")
            exit(2)
        }
        let state = (try? JSONCoding.decode(AppState.self, from: data))
        let store = TaskStore(paths: paths, storage: storage)
        print("数据目录：\(paths.root.path)")
        print("今天：\(store.today.rawValue)  边界小时：\(store.settings.dayBoundaryHour)")
        print("state.json 任务数：\(state?.tasks.count ?? -1)  lastRollover：\(state?.lastRollover.rawValue ?? "-")")
        if let state {
            let byDate = Dictionary(grouping: state.tasks, by: { $0.date.rawValue })
            for day in byDate.keys.sorted() {
                print("  \(day): \(byDate[day]?.count ?? 0) 条")
                for task in byDate[day] ?? [] {
                    print("    [\(task.status.rawValue)] \(task.title)  group=\(task.group.rawValue) carried=\(task.carried)")
                }
            }
        }
        print("视图里今天的条数：\(store.tasks(on: store.today).count)")
        print(String(decoding: data, as: UTF8.self))
        exit(0)
    }

    /// 排查用：`DailyTask --probe-refresh <目录>`
    ///
    /// 复现「加了任务但列表不刷新」：开一个按内容定高的窗口，加一条，再抓一张。
    @MainActor
    static func probeRefreshIfRequested() {
        guard CommandLine.arguments.contains("--probe-refresh") else { return }
        let outputDirectory = CommandLine.arguments.count > 2 && CommandLine.arguments[1] == "--probe-refresh"
            ? CommandLine.arguments[2]
            : "/tmp"

        MainActor.assumeIsolated {
            let model = AppModel.shared
            let hosting = NSHostingView(rootView: MenuBarPanel(model: model))
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: Metrics.panelWidth, height: 120),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.contentView = hosting

            capture(hosting: hosting, panel: panel, outputDirectory: outputDirectory, name: "refresh-1-before")

            _ = model.addTask(text: "刷新测试")
            print("加了一条后内存里今天的条数：\(model.dayTasks.count)")

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                MainActor.assumeIsolated {
                    capture(hosting: hosting, panel: panel, outputDirectory: outputDirectory, name: "refresh-2-after")
                    exit(0)
                }
            }
        }
    }

    @MainActor
    private static func capture(
        hosting: NSHostingView<MenuBarPanel>,
        panel: NSPanel,
        outputDirectory: String,
        name: String
    ) {
        panel.setContentSize(hosting.fittingSize)
        panel.layoutIfNeeded()
        let model = AppModel.shared
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/\(name).png"))
        }
        print("\(name): 高 \(hosting.bounds.height) 今天 \(model.today.rawValue) 条数 \(model.dayTasks.count) viewDate \(model.viewDate.rawValue)")
    }

    /// 排查用：`DailyTask --probe-window`
    ///
    /// 按 MenuBarExtra 的方式给窗口定尺寸（内容需要多高就多高），然后抓图。
    /// 用来复现「菜单栏弹窗里任务不显示」。
    static func probeWindowIfRequested() {
        guard CommandLine.arguments.contains("--probe-window") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let hosting = NSHostingView(rootView: MenuBarPanel(model: AppModel.shared))
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: Metrics.panelWidth, height: 120),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.contentView = hosting
            panel.setContentSize(hosting.fittingSize)
            panel.layoutIfNeeded()

            let fitting = hosting.fittingSize
            print("fittingSize=\(fitting)  panel.contentView.frame=\(String(describing: panel.contentView?.frame))")

            let outputPath = CommandLine.arguments.count > 2 && CommandLine.arguments[1] == "--probe-window"
                ? CommandLine.arguments[2]
                : "/tmp/dailytask-window.png"
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                if let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: outputPath))
                    print("已抓：\(outputPath) bounds=\(hosting.bounds)")
                }
            }
            exit(0)
        }
    }

    /// 排查用：`DailyTask --probe-panel <输出png>`
    ///
    /// 先排一个 common 模式的定时器抓图，再点菜单栏图标。
    /// 点开会进模态循环，只有 common 模式的定时器能在里面跑。
    @MainActor
    static func probePanelIfRequested() {
        guard CommandLine.arguments.contains("--probe-panel") else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        print("probe-panel：进入，等 1.5 秒")
        fflush(stdout)
        let outputPath = CommandLine.arguments.count > 2 && CommandLine.arguments[1] == "--probe-panel"
            ? CommandLine.arguments[2]
            : "/tmp/dailytask-panel.png"

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            print("probe-panel：1.5 秒到")
            fflush(stdout)
            guard let statusWindow = NSApplication.shared.windows.first(where: { $0.level.rawValue == 25 }),
                  let content = statusWindow.contentView
            else {
                print("找不到状态栏窗口")
                exit(3)
            }

            // 定时器直接在主线程上抓图：不进 main queue，模态循环里也能跑。
            let timer = Timer(timeInterval: 3.0, repeats: false) { _ in
                MainActor.assumeIsolated {
                        let model = AppModel.shared
                        print("面板打开时：今天 \(model.today.rawValue) 条数 \(model.dayTasks.count) viewDate \(model.viewDate.rawValue)")
                        var captured = false
                        for window in NSApplication.shared.windows {
                            print("window=\(window.className) level=\(window.level.rawValue) visible=\(window.isVisible) frame=\(window.frame)")
                            // 弹层和状态栏图标可能同为 level 25，只排除图标本身。
                            guard window !== statusWindow, window.isVisible,
                                  let view = window.contentView, view.bounds.height > 40
                            else { continue }
                            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                                view.cacheDisplay(in: view.bounds, to: rep)
                                if let png = rep.representation(using: .png, properties: [:]) {
                                    try? png.write(to: URL(fileURLWithPath: outputPath))
                                    print("已抓面板：\(outputPath) size=\(view.bounds.size)")
                                    captured = true
                                }
                            }
                        }
                    if !captured { print("没找到面板窗口") }
                    fflush(stdout)
                    exit(0)
                }
            }
            RunLoop.main.add(timer, forMode: .common)

            if let button = firstButton(in: content) {
                print("点状态栏按钮")
                button.performClick(nil)
            } else {
                print("找不到状态栏按钮")
            }
        }
    }

    private static func firstButton(in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.action != nil || button.target != nil {
            return button
        }
        for subview in view.subviews {
            if let found = firstButton(in: subview) { return found }
        }
        return nil
    }

    /// 排查用：`DailyTask --probe-hold`
    ///
    /// 和 --probe-panel 一样点菜单栏图标打开面板，但打开之后**不退出**，
    /// 保持进程和面板都活着，方便外部工具（GCU）点击面板里的控件做交互验证。
    /// 验证完手动 kill 掉这个进程。
    @MainActor
    static func probeHoldIfRequested() {
        guard CommandLine.arguments.contains("--probe-hold") else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let statusWindow = NSApplication.shared.windows.first(where: { $0.level.rawValue == 25 }),
                  let content = statusWindow.contentView,
                  let button = firstButton(in: content)
            else {
                print("找不到状态栏按钮")
                return
            }
            print("probe-hold：打开面板并保持，进程不退出")
            button.performClick(nil)
        }
    }

    /// 排查用：`DailyTask --probe-dismiss [close|orderout|none]`
    ///
    /// 点开面板 → 收起 → 再点开，确认还能打开。合成点击偶尔不生效，所以带重试。
    @MainActor
    static func probeDismissIfRequested() {
        guard CommandLine.arguments.contains("--probe-dismiss") else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        let mode = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "none"

        func panel() -> NSWindow? {
            NSApplication.shared.windows.first {
                String(describing: type(of: $0)).contains("MenuBarExtraWindow")
            }
        }
        func statusButton() -> NSButton? {
            guard let w = NSApplication.shared.windows.first(where: { $0.level.rawValue == 25 }),
                  let c = w.contentView else { return nil }
            return firstButton(in: c)
        }

        func openPanel(attempt: Int = 0, done: @escaping (Bool) -> Void) {
            NSApp.activate(ignoringOtherApps: true)
            statusButton()?.performClick(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let visible = panel()?.isVisible ?? false
                if visible || attempt >= 3 {
                    done(visible)
                } else {
                    openPanel(attempt: attempt + 1, done: done)
                }
            }
        }

        print("模式：\(mode)  dismiss 自检=\(ProcessInfo.processInfo.environment["DAILYTASK_DISMISS_TEST"] ?? "关")")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            openPanel { opened in
                print("A 第一次打开：\(opened)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    print("  1.5 秒后（dismiss 自检触发后）：\(panel()?.isVisible ?? false)")
                    switch mode {
                    case "orderout": panel()?.orderOut(nil)
                    case "close": panel()?.close()
                    default: break
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        print("B 收起后：isVisible=\(panel()?.isVisible ?? false)")
                        openPanel { reopened in
                            print("C 再点一次：\(reopened)")
                            exit(0)
                        }
                    }
                }
            }
        }
    }

    /// 排查用：`DailyTask --probe-status <输出png>` 只抓菜单栏那一个图标。
    @MainActor
    static func probeStatusIfRequested() {
        guard CommandLine.arguments.contains("--probe-status") else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        let outputPath = CommandLine.arguments.count > 2 && CommandLine.arguments[1] == "--probe-status"
            ? CommandLine.arguments[2]
            : "/tmp/dailytask-status.png"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard let window = NSApplication.shared.windows.first(where: { $0.level.rawValue == 25 }),
                  let view = window.contentView
            else {
                print("找不到菜单栏窗口")
                exit(3)
            }
            print("菜单栏窗口尺寸：\(window.frame)")
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                print("抓图失败")
                exit(4)
            }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outputPath))
                print("已抓：\(outputPath)")
            }
            exit(0)
        }
    }

    /// 排查用：`DailyTask --status-check` 启动 2 秒后打印 App 自己的窗口，
    /// 用来确认菜单栏图标（状态栏窗口，layer 25）真的建出来了。
    static func checkStatusItemIfRequested() {
        guard CommandLine.arguments.contains("--status-check") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            let windows = NSApplication.shared.windows
            let statusWindows = windows.filter { $0.level.rawValue == 25 }
            for window in windows {
                print("window class=\(window.className) level=\(window.level.rawValue) visible=\(window.isVisible) frame=\(window.frame)")
            }
            print("状态栏窗口数：\(statusWindows.count)")
            exit(statusWindows.isEmpty ? 2 : 0)
        }
    }
}
