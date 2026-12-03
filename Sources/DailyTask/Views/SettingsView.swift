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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            reminderCard
            boundaryCard
            WebDAVSettingsCard(model: model, sync: sync)
            dataCard
            footerRow
        }
        .onAppear {
            refreshAuthorization()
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

    private var authorizationText: String {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return "通知权限：已允许"
        case .denied: return "通知权限：被拒绝，收不到提醒"
        case .notDetermined: return "通知权限：还没申请"
        @unknown default: return "通知权限：未知"
        }
    }

    // MARK: - 边界小时

    private var boundaryCard: some View {
        SettingsCard(title: "新的一天从几点开始") {
            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { model.settings.dayBoundaryHour },
                    set: { newValue in model.updateSettings { $0.dayBoundaryHour = newValue } }
                )) {
                    ForEach(0...6, id: \.self) { hour in
                        Text("凌晨 \(hour) 点").tag(hour)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
                Spacer()
            }
            Text("默认凌晨 4 点。在那之前记的事，还算前一天。")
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
            Button("退出每日清单") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(Palette.tertiary)
            Spacer()
            if let latest = updates.latestVersion {
                Button("有新版本 \(latest)") {
                    if let url = updates.releaseURL { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Palette.accent)
            }
            Button(updates.state == .checking ? "检查中…" : "检查更新") {
                updates.check(force: true)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(Palette.secondary)
            .disabled(updates.state == .checking)
            .help("去 GitHub 看有没有新版本")
            if updates.state == .upToDate {
                Text("已是最新")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.tertiary)
            } else if updates.state == .failed {
                Text("检查失败")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.accent)
            }
            Text("版本 \(updates.currentVersion) · 菜单栏版")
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
