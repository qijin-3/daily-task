import AppKit
import SwiftUI
import Combine
import DailyTaskKit

/// 菜单栏图标：左键弹清单，右键出菜单（打开清单 / 设置 / 重启 / 退出）。
@MainActor
final class StatusItemController: NSObject {
    static let shared = StatusItemController()

    private var item: NSStatusItem?
    private var popover: NSPopover?
    private var hosting: NSHostingController<MenuBarPanel>?
    private weak var model: AppModel?
    private var cancellables = Set<AnyCancellable>()
    private var visibilityGeneration = 0

    func start(model: AppModel) {
        guard item == nil else {
            item?.isVisible = true
            return
        }
        self.model = model
        installStatusItem(model: model)
        scheduleVisibilityCheck(generation: visibilityGeneration, attempt: 0)
    }

    /// 设置里的「重新显示菜单栏图标」：清掉旧的再建一个新的，并强制显示。
    func reinstall() {
        rebuildStatusItem()
        scheduleVisibilityCheck(generation: visibilityGeneration, attempt: 1)
    }

    private func rebuildStatusItem() {
        close()
        cancellables.removeAll()
        if let item {
            NSStatusBar.system.removeStatusItem(item)
        }
        item = nil
        visibilityGeneration += 1
        guard let model else { return }
        installStatusItem(model: model)
    }

    private func installStatusItem(model: AppModel) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.isVisible = true
        if let button = status.button {
            button.image = symbol(done: false)
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "今日清单"
        }
        item = status

        cancellables.removeAll()
        model.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &cancellables)

        refresh()
    }

    /// 更新后系统偶尔会把旧的菜单栏项藏起来或留在看不见的位置；启动后确认它真的挂上了，
    /// 不行就重建（最多两次，避免影响正常启动）。
    private func scheduleVisibilityCheck(generation: Int, attempt: Int) {
        let delay: TimeInterval = attempt == 0 ? 1.2 : 1.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, generation == self.visibilityGeneration, let status = self.item else { return }
            status.isVisible = true
            let button = status.button
            let attached = button?.window != nil && (button?.bounds.width ?? 0) > 1
            if attached || attempt >= 2 {
                if !attached {
                    NSLog("ZenDay 菜单栏图标仍未挂上（visible=%@ window=%@ width=%.1f）",
                          String(describing: status.isVisible),
                          String(describing: button?.window != nil),
                          button?.bounds.width ?? 0)
                }
                return
            }
            self.rebuildStatusItem()
            self.scheduleVisibilityCheck(generation: self.visibilityGeneration, attempt: attempt + 1)
        }
    }

    private func symbol(done: Bool) -> NSImage? {
        let name = done ? "checkmark.circle.fill" : "checkmark.circle"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "今日清单")
            ?? NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "今日清单")
            ?? fallbackSymbol(done: done)
        image.isTemplate = true
        return image
    }

    /// 系统图标取不到时自己画一个 18pt 的模板图标，保证菜单栏里看得见。
    private func fallbackSymbol(done: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.setStroke()
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 3.5, dy: 3.5))
            circle.lineWidth = 1.4
            circle.stroke()
            if done {
                let check = NSBezierPath()
                check.lineWidth = 1.6
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                check.move(to: NSPoint(x: 5.8, y: 9))
                check.line(to: NSPoint(x: 8.1, y: 6.6))
                check.line(to: NSPoint(x: 12.3, y: 11.4))
                check.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func refresh() {
        guard let model, let button = item?.button else { return }
        button.image = symbol(done: model.allDone)
        switch model.settings.menuBarCountMode {
        case .hidden:
            button.title = ""
        case .progress:
            button.title = model.progress.total > 0
                ? " \(model.progress.done)/\(model.progress.total)"
                : ""
        case .remaining:
            button.title = " \(max(model.progress.total - model.progress.done, 0))"
        }
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            toggle()
        }
    }

    func toggle() {
        if let popover, popover.isShown {
            close()
            return
        }
        _ = showPopover()
    }

    @discardableResult
    private func showPopover() -> Bool {
        guard let button = item?.button, button.window != nil, let model, !(popover?.isShown ?? false)
        else { return false }
        let panel = MenuBarPanel(model: model) { [weak self] in self?.close() }
        let controller = NSHostingController(rootView: panel)
        controller.view.layoutSubtreeIfNeeded()

        let pop = NSPopover()
        pop.contentViewController = controller
        pop.behavior = .transient
        pop.animates = false
        pop.contentSize = NSSize(
            width: Metrics.panelWidth,
            height: max(controller.view.fittingSize.height, 320)
        )
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

        popover = pop
        hosting = controller

        // 内容高度是异步量出来的，下一帧再校一次。
        DispatchQueue.main.async { [weak self] in
            guard let self, let pop = self.popover, pop.isShown, let h = self.hosting else { return }
            let height = h.view.fittingSize.height
            if height > 40 {
                pop.contentSize = NSSize(width: Metrics.panelWidth, height: height)
            }
        }
        return true
    }

    func close() {
        popover?.performClose(nil)
        popover = nil
        hosting = nil
    }

    /// 排查用：当前菜单栏项有没有挂到状态栏窗口上。
    var isAttached: Bool {
        item?.isVisible == true && item?.button?.window != nil && (item?.button?.bounds.width ?? 0) > 1
    }

    /// 弹窗内容切换后（例如点了「延续昨天」），按新内容重新贴合高度。
    func fitPopoverIfShown() {
        guard let popover, popover.isShown, let hosting else { return }
        hosting.view.layoutSubtreeIfNeeded()
        let height = max(hosting.view.fittingSize.height, 320)
        popover.contentSize = NSSize(width: Metrics.panelWidth, height: height)
    }

    // MARK: - 右键菜单

    private func showMenu() {
        guard let button = item?.button else { return }
        close()

        let menu = NSMenu()
        add(to: menu, title: "打开清单", action: #selector(openList))
        menu.addItem(.separator())
        add(to: menu, title: "设置…", action: #selector(openSettings), key: ",")
        menu.addItem(.separator())
        add(to: menu, title: "重启", action: #selector(restart))
        add(to: menu, title: "退出今日清单", action: #selector(quit), key: "q")

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func add(to menu: NSMenu, title: String, action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func openList() {
        close()
        WindowManager.shared.showList(day: AppModel.shared.today)
    }

    @objc private func openSettings() {
        close()
        WindowManager.shared.showMain(tab: .settings)
    }

    /// 退出后马上重开：等旧进程真的退出，再 open 新的一份。
    @objc private func restart() {
        close()
        let pid = ProcessInfo.processInfo.processIdentifier
        let path = Bundle.main.bundlePath
        let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let script = "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; open \(quoted)"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        try? process.run()
        NSApp.terminate(nil)
    }

    @objc private func quit() {
        close()
        NSApp.terminate(nil)
    }
}
