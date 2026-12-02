import SwiftUI
import AppKit
import UserNotifications
import DailyTaskKit

/// 设置：提醒、一天从几点算起、数据位置。
struct SettingsScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var sync = SyncCoordinator.shared

    @State private var authorization: UNAuthorizationStatus = .notDetermined
    @State private var account = ""
    @State private var directory = "每日清单"
    @State private var appPassword = ""
    @State private var hasSavedPassword = false
    @State private var justSaved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            reminderCard
            boundaryCard
            webdavCard
            dataCard
            footerRow
        }
        .onAppear {
            refreshAuthorization()
            loadWebDAVFields()
        }
    }

    // MARK: - 提醒

    private var reminderCard: some View {
        card(title: "晚间提醒") {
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
        card(title: "新的一天从几点开始") {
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

    // MARK: - 坚果云

    private var webdavCard: some View {
        card(title: "坚果云同步") {
            Toggle(isOn: Binding(
                get: { model.settings.webdav?.enabled ?? false },
                set: { newValue in
                    model.updateSettings { settings in
                        var webdav = settings.webdav ?? WebDAVSettings()
                        webdav.enabled = newValue
                        settings.webdav = webdav
                    }
                    sync.refreshStatus()
                    if newValue { sync.syncNowFromSettings() }
                }
            )) {
                Text("同步到坚果云")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            HStack(spacing: 8) {
                Text("账号").font(.system(size: 13)).foregroundStyle(Palette.secondary).frame(width: 64, alignment: .leading)
                TextField("登录邮箱", text: $account)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }
            HStack(spacing: 8) {
                Text("目录").font(.system(size: 13)).foregroundStyle(Palette.secondary).frame(width: 64, alignment: .leading)
                TextField("每日清单", text: $directory)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }
            HStack(spacing: 8) {
                Text("应用密码").font(.system(size: 13)).foregroundStyle(Palette.secondary).frame(width: 64, alignment: .leading)
                SecureField(hasSavedPassword ? "已存进钥匙串，要换就重填" : "不是登录密码", text: $appPassword)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }

            HStack(spacing: 12) {
                Button("保存并同步") { saveWebDAV() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.accent)
                Button("立即同步") { sync.syncNowFromSettings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                if justSaved {
                    Text("已保存")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.secondary)
                }
                Spacer()
                Text(sync.status.text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(sync.status.isFailure ? Palette.accent : Palette.tertiary)
            }

            Text("应用密码在坚果云网页版「账户信息 → 安全选项」里生成，不是登录密码。密码只进 macOS 钥匙串，不写进任何文件。")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
        }
    }

    private func loadWebDAVFields() {
        let webdav = model.settings.webdav
        account = webdav?.account ?? ""
        directory = webdav?.directory.isEmpty == false ? (webdav?.directory ?? "每日清单") : "每日清单"
        hasSavedPassword = !account.isEmpty && SyncConfiguration.keychain.password(account: account) != nil
    }

    private func saveWebDAV() {
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDirectory = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty else {
            sync.refreshStatus()
            return
        }
        if !appPassword.isEmpty {
            try? SyncConfiguration.keychain.setPassword(appPassword, account: trimmedAccount)
            appPassword = ""
        }
        let hasPassword = SyncConfiguration.keychain.password(account: trimmedAccount) != nil
        model.updateSettings { settings in
            var webdav = settings.webdav ?? WebDAVSettings()
            webdav.account = trimmedAccount
            webdav.directory = trimmedDirectory.isEmpty ? "每日清单" : trimmedDirectory
            webdav.hasPassword = hasPassword
            webdav.enabled = true
            settings.webdav = webdav
        }
        hasSavedPassword = hasPassword
        sync.refreshStatus()
        sync.syncNowFromSettings()
        justSaved = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            justSaved = false
        }
    }

    // MARK: - 数据

    private var dataCard: some View {
        card(title: "数据位置") {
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
            Text("版本 0.1.0 · 菜单栏版")
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiary)
        }
        .padding(.top, 4)
    }

    // MARK: - 零件

    /// 设置页用卡片分组（2026-12-02 用户明确要求）：白底、细描边、圆角，无阴影。
    private func card<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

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
