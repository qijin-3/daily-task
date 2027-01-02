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

    @State private var lists: [String] = []
    @State private var selected = ""
    @State private var creating = false
    @State private var name = ""
    @State private var copyCurrent = false
    @State private var loading = false
    @State private var notice: String?
    @State private var problem: String?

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

            if let active = model.settings.webdav, active.enabled && hasChanges {
                Text("当前同步 · " + (active.listName ?? "默认清单"))
                    .font(Typo.hint)
                    .foregroundStyle(Palette.pen)
            }
            field("同步清单") {
                if creating {
                    TextField("新清单名称", text: $name).textFieldStyle(.roundedBorder)
                    Button("取消") { creating = false }
                } else {
                    Picker("同步清单", selection: $selected) {
                        Text("默认清单").tag("")
                        ForEach(lists, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    Button(loading ? "读取中…" : "读取网盘") { fetchLists() }
                    Button("新建") { creating = true; copyCurrent = false; name = "" }
                }
            }
            .controlSize(.small)

            if creating {
                Toggle("复制当前任务和项目", isOn: $copyCurrent).font(Typo.button)
            }
            Text(problem ?? notice ?? "两台 Mac 选择同一份清单即可同步。切换后，原清单仍保留在本机。")
                .font(Typo.hint)
                .foregroundStyle(problem == nil ? Palette.secondary : Palette.accent)
                .fixedSize(horizontal: false, vertical: true)

            field("同步方式") {
                Picker("", selection: modeBinding) {
                    ForEach(SyncMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .font(.system(size: 12))
                .frame(maxWidth: 220, alignment: .leading)
            }

            Text(modeBinding.wrappedValue.detail)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)

            if modeBinding.wrappedValue != .manual {
                field("间隔") {
                    Picker("", selection: intervalBinding) {
                        ForEach(intervalChoices, id: \.self) { minutes in
                            Text("\(minutes) 分钟").tag(minutes)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 100)
                }
            }

            HStack(spacing: 12) {
                Button(creating ? "新建并同步" : "保存并同步") { saveWebDAV() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.pen)
                Button("立即同步") { sync.syncNowFromSettings() }
                    .disabled(hasChanges)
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

            if let message = sync.lastReport?.message, message.contains("backup") {
                Text(message).font(Typo.hint).foregroundStyle(Palette.secondary)
            }
            Text("坚果云、Nextcloud、群晖等支持 WebDAV 的网盘都能用。坚果云的密码要在网页版「账户信息 → 安全选项」里生成；密码只进 macOS 钥匙串，不写进任何文件。")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(loading || sync.status == .syncing)
        .onAppear(perform: loadFields)
        .onChange(of: server) { invalidateLists() }
        .onChange(of: account) { invalidateLists() }
        .onChange(of: directory) { invalidateLists() }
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
        selected = webdav?.listName ?? ""
        lists = selected.isEmpty ? [] : [selected]
        server = webdav?.server ?? WebDAVSettings().server
        account = webdav?.account ?? ""
        directory = webdav?.directory.isEmpty == false ? (webdav?.directory ?? "每日清单") : "每日清单"
        hasSavedPassword = !account.isEmpty && SyncConfiguration.keychain.password(account: account) != nil
    }

    private var hasChanges: Bool {
        guard let saved = model.settings.webdav else { return true }
        return creating || selected != (saved.listName ?? "") || !appPassword.isEmpty
            || saved.account != account || saved.directory != directory || saved.server != server
            || !saved.enabled
    }

    private func invalidateLists() {
        guard let saved = model.settings.webdav,
              saved.account == account && saved.directory == directory && saved.server == server else {
            lists = []
            selected = ""
            notice = nil
            return
        }
    }

    private func connection() throws -> (WebDAVSettings, WebDAVClient) {
        var config = model.settings.webdav ?? WebDAVSettings()
        let raw = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw.contains("://") ? raw : "https://" + raw),
              let host = url.host, !host.isEmpty, ["http", "https"].contains(url.scheme),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            throw WebDAVError.badPayload("请检查网盘地址")
        }
        let endpoint = SyncConfiguration.normalizedServer(raw)
        config.server = endpoint.absoluteString
        config.account = account.trimmingCharacters(in: .whitespacesAndNewlines)
        config.directory = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.directory.isEmpty { config.directory = "每日清单" }
        guard !config.account.isEmpty else { throw WebDAVError.notConfigured }
        let saved = model.settings.webdav
        let canReuse = saved?.account == config.account && SyncConfiguration.normalizedServer(saved?.server ?? "") == endpoint
        let password = appPassword.isEmpty && canReuse
            ? SyncConfiguration.keychain.password(account: config.account) ?? "" : appPassword
        guard !password.isEmpty else { throw WebDAVError.badPayload("请填写网盘授权密码") }
        config.hasPassword = true
        config.enabled = true
        config.listName = selected.isEmpty ? nil : selected
        return (config, WebDAVClient(serverURL: endpoint, directory: config.directory,
            credentials: WebDAVCredentials(account: config.account, password: password)))
    }

    private func fetchLists() {
        loading = true
        problem = nil
        Swift.Task {
            defer { loading = false }
            do {
                let (_, client) = try connection()
                let names = try await client.listNames()
                lists = names
                if !selected.isEmpty && !names.contains(selected) { lists.append(selected) }
                notice = names.isEmpty ? "网盘还没有其他清单，可以新建。" : "选中后点「保存并同步」切换清单。"
            } catch { problem = error.localizedDescription }
        }
    }

    private func saveWebDAV() {
        loading = true
        problem = nil
        Swift.Task {
            defer { loading = false }
            do {
                let (draft, client) = try connection()
                var config = draft
                if creating {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard WebDAVSettings.validListName(title), title != "默认清单" else {
                        problem = "请换一个简短清单名，不含斜杠或特殊字符。"
                        return
                    }
                    guard try await !client.listNames().contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) else {
                        problem = "网盘已有同名清单，请点「读取网盘」选择。"
                        return
                    }
                    config.listName = title
                }
                guard sync.status != .syncing else { problem = "正在同步，请稍后再切换"; return }
                let switching = model.store.paths.selected(config).root != model.store.paths.root
                if switching && (WindowManager.shared.isPlanningWindowVisible ||
                    NSApp.windows.contains { $0.isVisible && $0.title == "编辑任务" }) {
                    problem = "请先结束安排或编辑，再切换清单。"
                    return
                }
                if !appPassword.isEmpty {
                    try SyncConfiguration.keychain.setPassword(appPassword, account: config.account)
                }
                try model.store.selectList(config, copyCurrent: creating && copyCurrent)
                if switching { model.backToToday() }
                appPassword = ""
                account = config.account
                server = config.server
                directory = config.directory
                selected = config.listName ?? ""
                if !selected.isEmpty && !lists.contains(selected) { lists.append(selected) }
                creating = false
                notice = nil
                hasSavedPassword = true
                sync.syncNowFromSettings()
                justSaved = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { justSaved = false }
            } catch { problem = error.localizedDescription }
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
                .frame(width: 56, alignment: .leading)
            content()
        }
    }
}
