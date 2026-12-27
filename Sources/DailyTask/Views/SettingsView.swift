import SwiftUI
import AppKit
import UserNotifications
import DailyTaskKit

/// 设置：提醒、一天从几点算起、数据位置。
struct SettingsScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var sync = SyncCoordinator.shared
    @ObservedObject private var updates = UpdateChecker.shared

    @State private var authorization: UNAuthorizationStatus = .notDetermined
    @State private var launchEnabled = LaunchAtLogin.isEnabled
    @State private var launchMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            reminderCard
            boundaryCard
            listCard
            launchCard
            WebDAVSettingsCard(model: model, sync: sync)
            dataCard
            footerRow
        }
        .onAppear {
            refreshAuthorization()
            launchEnabled = LaunchAtLogin.isEnabled
        }
    }

    // MARK: - 提醒

    private var reminderCard: some View {
        SettingsCard(title: "晚间提醒") {
            Toggle(isOn: Binding(
                get: { model.settings.reminderEnabled },
                set: { newValue in
                    model.updateSettings { $0.reminderEnabled = newValue }
                    ReminderScheduler.shared.scheduleIfNeeded(force: true)
                }
            )) {
                Text("每天提醒一次")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            HStack(spacing: 8) {
                Text("提醒时间")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                DatePicker(
                    "",
                    selection: reminderTime,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .datePickerStyle(.stepperField)
                .frame(width: 96)
                .disabled(!model.settings.reminderEnabled)
                Spacer()
            }

            // 权限没问题就不显示这一行；只在收不到通知时给出口。
            if authorization == .denied || authorization == .notDetermined {
                HStack(spacing: 8) {
                    Text(authorizationText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(authorization == .denied ? Palette.accent : Palette.tertiary)
                    Spacer()
                    Button("去开启") { openNotificationSettings() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.accent)
                }
            }
        }
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = model.settings.reminderHour
                components.minute = model.settings.reminderMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { newValue in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                model.updateSettings {
                    $0.reminderHour = components.hour ?? 21
                    $0.reminderMinute = components.minute ?? 0
                }
                ReminderScheduler.shared.scheduleIfNeeded(force: true)
            }
        )
    }

    private var boundaryTime: Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = model.settings.dayBoundaryHour
                components.minute = model.settings.dayBoundaryMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { newValue in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                model.updateSettings {
                    $0.dayBoundaryHour = components.hour ?? 4
                    $0.dayBoundaryMinute = components.minute ?? 0
                }
            }
        )
    }

    private var authorizationText: String {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return "通知权限：已允许"
        case .denied: return "通知权限：被拒绝，收不到提醒"
        case .notDetermined: return "通知权限：还没申请"
        @unknown default: return "通知权限：未知"
        }
    }

    // MARK: - 清单显示

    private var listCard: some View {
        SettingsCard(title: "清单显示") {
            HStack(spacing: 8) {
                Text("菜单栏显示")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                Picker("", selection: Binding(
                    get: { model.settings.menuBarCountMode },
                    set: { newValue in model.updateSettings { $0.menuBarCountMode = newValue } }
                )) {
                    ForEach(MenuBarCountMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                Spacer()
            }

            HStack(spacing: 8) {
                Text("每天的重点最多 \(TaskStore.dailyImportantLimit) 个")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                Spacer()
                Button("重新安排今天") {
                    model.reopenPlanning()
                    WindowManager.shared.showPlanning()
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.accent)
                    .help("打开两列安排窗口，重新挑今天要做的")
            }

            HStack(spacing: 8) {
                Text("菜单栏图标被系统藏起来时")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                Spacer()
                Button("重新显示菜单栏图标") {
                    StatusItemController.shared.reinstall()
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.accent)
                    .help("清掉旧的菜单栏项再建一个，并强制显示")
            }

            Text("没做完的事留在总清单里，不会自动排进下一天。总清单最多放 \(TaskStore.totalOpenLimit) 条未完成。")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 开机自启

    private var launchCard: some View {
        SettingsCard(title: "启动") {
            Toggle(isOn: Binding(
                get: { launchEnabled },
                set: { newValue in
                    do {
                        try LaunchAtLogin.set(newValue)
                        launchEnabled = LaunchAtLogin.isEnabled
                        launchMessage = LaunchAtLogin.needsApproval
                            ? "还需要去「系统设置 → 通用 → 登录项」里允许一次。"
                            : nil
                    } catch {
                        launchEnabled = LaunchAtLogin.isEnabled
                        launchMessage = "设置失败：\(error.localizedDescription)"
                    }
                }
            )) {
                Text("登录 Mac 后自动打开")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            if let launchMessage {
                Text(launchMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if LaunchAtLogin.needsApproval {
                Text("还需要去「系统设置 → 通用 → 登录项」里允许一次。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.tertiary)
            }

            Text("只注册登录项，不改系统其他设置。")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
        }
    }

    // MARK: - 边界小时

    private var boundaryCard: some View {
        SettingsCard(title: "新的一天开始时间") {
            HStack(spacing: 8) {
                Text("每天")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                DatePicker("", selection: boundaryTime, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.stepperField)
                .frame(width: 96)
                Spacer()
            }
            Text("到点就算新的一天开始，不会自动弹窗。在那之前记的事还算前一天。")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
        }
    }

    // MARK: - 数据

    private var dataCard: some View {
        SettingsCard(title: "数据位置") {
            Text(model.store.paths.root.path)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Palette.secondary)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            HStack(spacing: 10) {
                Button("在访达中打开") {
                    NSWorkspace.shared.open(model.store.paths.root)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Palette.accent)
                Spacer()
                Text("想清空重来：scripts/reset-data.sh")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.tertiary)
            }
        }
    }

    /// 菜单栏 App 没有 Dock 图标，得给一个明确的退出入口。
    private var footerRow: some View {
        HStack {
            Button("退出今日清单") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(Palette.tertiary)
            Spacer()
            if let latest = updates.latestVersion {
                Text("有新版本 \(latest)")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.accent)
                Button("立即更新") { updates.installLatest() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .disabled(updates.installState != .idle)
                switch updates.installState {
                case .downloading:
                    Text("正在下载…").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
                case .installing:
                    Text("正在安装…").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
                case .failed(let message):
                    Text("更新失败：\(message)").font(.system(size: 11)).foregroundStyle(Palette.accent)
                case .idle:
                    EmptyView()
                }
            }
            Button(updates.state == .checking ? "检查中…" : "检查更新") {
                updates.check(force: true)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(Palette.secondary)
            .disabled(updates.state == .checking)
            .help("检查有没有新版本")
            if updates.state == .upToDate {
                Text("已是最新")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.tertiary)
            } else if updates.state == .failed {
                Text("检查失败")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.accent)
            }
            Text("版本 \(updates.currentVersion) · 菜单栏 + 小组件")
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiary)
        }
        .padding(.top, 4)
    }

    // MARK: - 零件

    private func refreshAuthorization() {
        // 没打成 .app 包时系统通知不可用（开发自检），跳过。
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = settings.authorizationStatus
            DispatchQueue.main.async { authorization = status }
        }
    }

    private func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
