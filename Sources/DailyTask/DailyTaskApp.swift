import SwiftUI
import AppKit
import DailyTaskKit

struct DailyTaskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    init() {
        // 开发自检：
        //   DailyTask --render-previews <目录>  把界面渲成图片后退出
        //   DailyTask --print-paths             打印数据落在哪
        //   DailyTask --status-check            确认菜单栏图标建出来了
        PreviewRenderer.renderIfRequested()
        Diagnostics.printIfRequested()
        Diagnostics.syncCheckIfRequested()
        Diagnostics.loginItemIfRequested()
        Diagnostics.dumpStateIfRequested()
        Diagnostics.checkStatusItemIfRequested()
        Diagnostics.probeStatusIfRequested()
        Diagnostics.probeDismissIfRequested()
        Diagnostics.probeRefreshIfRequested()
        Diagnostics.probeWindowIfRequested()
        Diagnostics.probePanelIfRequested()
        Diagnostics.probeHoldIfRequested()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPanel(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// 菜单栏图标：用 Logo.svg 生成的模板图，跟随系统深浅色。
enum MenuBarGlyph {
    static let image: NSImage? = {
        guard let image = NSImage(named: "MenuBarIcon") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 16, height: 16)
        return image
    }()
}

/// 菜单栏上的图标和计数。
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            // 菜单栏这一格由系统按模板渲染，自定义字体图标会变成白块，
            // 所以这里保留系统符号；App 里面的图标才用 Phosphor。
            if let glyph = MenuBarGlyph.image {
                Image(nsImage: glyph)
                    .resizable()
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: model.allDone ? "checkmark.circle.fill" : "checkmark.circle")
            }
            if model.settings.showMenuBarCount, model.progress.total > 0 {
                Text("\(model.progress.done)/\(model.progress.total)")
                    .monospacedDigit()
            }
        }
        .accessibilityLabel("今日清单，今天完成 \(model.progress.done) / \(model.progress.total)")
    }
}

extension AppModel {
    /// 今天做完没：菜单栏图标用。
    var allDone: Bool {
        let progress = store.progress(on: store.today)
        return progress.total > 0 && progress.done == progress.total
    }

    /// 今天的状态，菜单栏用（和 viewDate 无关）。
    var progress: (done: Int, total: Int) { store.progress(on: store.today) }
}
