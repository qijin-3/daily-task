import SwiftUI
import DailyTaskKit

/// 设置里的网盘卡片：任意 WebDAV 服务器 + 同步方式。
///
/// 地址、账号、目录、密码要点「保存并同步」才落盘；
/// 同步方式和间隔选了就生效，不用再点保存。
struct WebDAVSettingsCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var sync: SyncCoordinator

    @State private var server = ""
    @State private var account = ""
    @State private var directory = "每日清单"
    @State private var appPassword = ""
    @State private var hasSavedPassword = false
    @State private var justSaved = false

    private let intervalOptions = [5, 10, 15, 30, 60]

    var body: some View {
        SettingsCard(title: "网盘同步（WebDAV）") {
            Toggle(isOn: enabledBinding) {
                Text("开启同步")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            field("地址") {
                TextField("https://dav.jianguoyun.com/dav/", text: $server)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }
            field("账号") {
                TextField("登录邮箱或用户名", text: $account)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }
            field("目录") {
                TextField("每日清单", text: $directory)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }
            field("密码") {
                SecureField(
                    hasSavedPassword ? "已存进钥匙串，要换就重填" : "网盘的授权密码，不是登录密码",
                    text: $appPassword
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
            }

            Picker("同步方式", selection: modeBinding) {
                ForEach(SyncMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .font(.system(size: 12))

            Text(modeBinding.wrappedValue.detail)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)

            if modeBinding.wrappedValue != .manual {
                HStack(spacing: 8) {
                    Text("间隔")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                    Picker("", selection: intervalBinding) {
                        ForEach(intervalChoices, id: \.self) { minutes in
                            Text("\(minutes) 分钟").tag(minutes)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 100)
                    Spacer()
                }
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

            Text("坚果云、Nextcloud、群晖等支持 WebDAV 的网盘都能用。坚果云的密码要在网页版「账户信息 → 安全选项」里生成；密码只进 macOS 钥匙串，不写进任何文件。")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear(perform: loadFields)
    }

    // MARK: - 存储

    private var enabledBinding: Binding<Bool> {
        Binding(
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
        )
    }

    private var modeBinding: Binding<SyncMode> {
        Binding(
            get: { model.settings.webdav?.syncMode ?? .automatic },
            set: { newValue in
                model.updateSettings { settings in
                    var webdav = settings.webdav ?? WebDAVSettings()
                    webdav.syncMode = newValue
                    settings.webdav = webdav
                }
                sync.applySettings()
            }
        )
    }

    private var intervalBinding: Binding<Int> {
        Binding(
            get: { model.settings.webdav?.intervalMinutes ?? 10 },
            set: { newValue in
                model.updateSettings { settings in
                    var webdav = settings.webdav ?? WebDAVSettings()
                    webdav.intervalMinutes = newValue
                    settings.webdav = webdav
                }
                sync.applySettings()
            }
        )
    }

    /// 设置里存的间隔不在预设里也要能显示出来。
    private var intervalChoices: [Int] {
        let current = intervalBinding.wrappedValue
        var values = intervalOptions
        if !values.contains(current) {
            values.append(current)
            values.sort()
        }
        return values
    }

    private func loadFields() {
        let webdav = model.settings.webdav
        server = webdav?.server ?? WebDAVSettings().server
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
        let serverURL = SyncConfiguration.normalizedServer(server).absoluteString
        model.updateSettings { settings in
            var webdav = settings.webdav ?? WebDAVSettings()
            webdav.server = serverURL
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

    // MARK: - 零件

    private func field<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
                .frame(width: 44, alignment: .leading)
            content()
        }
    }
}
