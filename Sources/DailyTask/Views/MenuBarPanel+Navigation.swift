import SwiftUI
import AppKit
import DailyTaskKit

extension MenuBarPanel {
    /// 右上角那组：项目 / 记录 / 设置，都用图标。
    var entries: some View {
        HStack(spacing: 12) {
            if model.isViewingToday {
                Button("安排今天") { openPlanning() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.secondary)
                    .help("从总清单里挑今天要做的，或补一条")
            }
            if sync.status != .off {
                // 同步出问题时红点就是出口：点了直接去设置页改密码、重试。
                Button {
                    openMain(.settings)
                } label: {
                    Circle()
                        .fill(sync.status.isFailure ? Palette.accent : Palette.secondary)
                        .frame(width: 5, height: 5)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(sync.status.text)。点去设置。")
                .accessibilityLabel("同步状态：\(sync.status.text)")
            }
            entryIcon(.folderSimple, help: "项目") { openMain(.projects) }
            entryIcon(.chartBar, help: "记录") { openMain(.records) }
            entryIcon(.gear, help: "设置") { openMain(.settings) }
        }
    }

    /// 先把这个小窗关掉，再开主窗口。
    ///
    /// 不关的话，点完图标小窗会留在原地，得再点一下才消失（用户反馈）。
    func openMain(_ tab: MainTab) {
        let action = { WindowManager.shared.showMain(tab: tab) }
        onDismiss()
        // 等这一帧把弹窗收起来，再让主窗口拿焦点。
        DispatchQueue.main.async(execute: action)
    }

    /// 先收起小窗，再打开两列安排窗口。
    func openPlanning() {
        let action = { WindowManager.shared.showPlanning() }
        onDismiss()
        DispatchQueue.main.async(execute: action)
    }

    /// 点任务行上的项目 tag：打开主窗口项目页，直接进那个项目。
    func openProject(_ projectId: String) {
        WindowManager.shared.mainState.pendingProjectId = projectId
        openMain(.projects)
    }

    /// 右键「编辑…」：先收小窗，再开编辑弹窗。
    func edit(_ task: TaskItem) {
        let action = { WindowManager.shared.showEdit(task: task) }
        onDismiss()
        DispatchQueue.main.async(execute: action)
    }

    func entryIcon(_ icon: PhIcon, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(icon: icon, size: 14, color: Palette.secondary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
