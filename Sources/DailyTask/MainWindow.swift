import SwiftUI
import AppKit
import DailyTaskKit

/// 主窗口里的三块：项目、记录、设置。
enum MainTab: String, CaseIterable, Identifiable {
    case projects
    case records
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .projects: return "项目"
        case .records: return "记录"
        case .settings: return "设置"
        }
    }
}

/// 主窗口里正在看哪一块。窗口只建一次，切页只改这里。
@MainActor
final class MainWindowState: ObservableObject {
    @Published var tab: MainTab = .projects
    /// 从清单里点项目 tag 跳过来时要打开的项目；项目页读完就清空。
    @Published var pendingProjectId: String?
}

/// 管窗口：菜单栏小窗之外，还有一个主窗口和「清单」窗口。
///
/// 系统不允许代码把 MenuBarExtra 弹开，所以点通知时打开独立的「清单」窗口。
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    let mainState = MainWindowState()
    private var mainWindow: NSWindow?
    private var listWindow: NSWindow?
    private var planningWindow: NSWindow?

    var isPlanningWindowVisible: Bool {
        planningWindow?.isVisible == true
    }

    func showMain(tab: MainTab) {
        mainState.tab = tab
        let window = mainWindow ?? makeMainWindow()
        mainWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showList(day: DayKey) {
        AppModel.shared.goTo(day)
        let window = listWindow ?? makeListWindow()
        listWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // 内容可能刚从问候页换成今天的清单，或从过去某天换回今天；下一帧把高度重新贴合内容。
        DispatchQueue.main.async { [weak self] in
            self?.fitListWindow()
        }
    }

    /// 每天先安排的两列窗口。
    func showPlanning() {
        let window = planningWindow ?? makePlanningWindow()
        planningWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 「进入今天」：结束安排，回到今天的清单。
    fileprivate func finishPlanningJourney() {
        let model = AppModel.shared
        model.goTo(model.today)
        model.finishPlanning()
        planningWindow?.close()
        showList(day: model.today)
    }

    /// 清单窗口内容切换后（例如点了「延续昨天」），把窗口高度重新贴合内容。
    func fitListWindowIfVisible() {
        guard let window = listWindow, window.isVisible else { return }
        fitListWindow()
    }

    /// 右键任务 → 编辑：一个小窗口，改标题和项目。
    func showEdit(task: TaskItem) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 190),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "编辑任务"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: EditTaskView(model: AppModel.shared, task: task) {
                window.close()
            }
        )
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeMainWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "今日清单"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: MainWindow(model: AppModel.shared, state: mainState))
        return window
    }

    private func makeListWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.panelWidth, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "今日清单"
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: MenuBarPanel(model: AppModel.shared) { [weak window] in
            window?.close()
        })
        window.contentView = hosting
        let fitting = hosting.fittingSize
        window.setContentSize(NSSize(width: Metrics.panelWidth, height: max(fitting.height, 260)))
        window.center()
        return window
    }

    /// 贴着小窗内容的宽度和高度；列表滚动区自己有上限，不会无限长高。
    private func fitListWindow() {
        guard let window = listWindow,
              let hosting = window.contentView as? NSHostingView<MenuBarPanel>
        else { return }
        hosting.layoutSubtreeIfNeeded()
        let height = max(hosting.fittingSize.height, 260)
        window.setContentSize(NSSize(width: Metrics.panelWidth, height: height))
    }

    private func makePlanningWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "安排今天"
        window.minSize = NSSize(width: 900, height: 560)
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(
            rootView: PlanWindowView(model: AppModel.shared) { [weak self] in
                self?.finishPlanningJourney()
            }
        )
        return window
    }
}

/// 主窗口：只放项目、记录、设置（日常使用不进这里）。
struct MainWindow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: MainWindowState

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch state.tab {
                    case .projects:
                        ProjectScreen(model: model)
                    case .records:
                        RecordScreen(model: model) { day in
                            WindowManager.shared.showList(day: day)
                        }
                    case .settings:
                        SettingsScreen(model: model)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 520, minHeight: 480)
        .background(Palette.paper)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("今日清单")
                .font(Typo.windowTitle)
                .foregroundStyle(Palette.ink)
            Spacer()
            // 分段卡片页签：浅灰轨道上，选中的是白底描边小卡。
            HStack(spacing: 2) {
                ForEach(MainTab.allCases) { tab in
                    Button {
                        state.tab = tab
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 12, weight: state.tab == tab ? .semibold : .regular))
                            .foregroundStyle(state.tab == tab ? Palette.ink : Palette.tertiary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(state.tab == tab ? Palette.paper : Color.clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .strokeBorder(state.tab == tab ? Palette.hairline : Color.clear, lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 9).fill(Palette.tabTrack))
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}
