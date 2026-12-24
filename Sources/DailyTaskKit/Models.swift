import Foundation

// MARK: - 枚举

/// 三档：重点、正常、关注。关注默认收起。
public enum TaskGroup: String, Codable, CaseIterable, Sendable {
    case important
    case normal
    case watching

    public var displayName: String {
        switch self {
        case .important: return "重点"
        case .normal: return "正常"
        case .watching: return "关注"
        }
    }

    /// 清单里的先后顺序：重要的放最上面，关注的垫底。
    public var sortOrder: Int {
        switch self {
        case .important: return 0
        case .normal: return 1
        case .watching: return 2
        }
    }

    /// 输入框旁边点一下切到下一档：正常 → 重点 → 关注 → 正常。
    public var next: TaskGroup {
        switch self {
        case .normal: return .important
        case .important: return .watching
        case .watching: return .normal
        }
    }

    /// 「关注」默认收起，眼不见心不烦。
    public var isCollapsedByDefault: Bool { self == .watching }

    /// 旧数据里是 `other`，读进来按「正常」处理。
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "important": self = .important
        case "normal", "other": self = .normal
        case "watching": self = .watching
        default: self = .normal
        }
    }
}

public enum TaskStatus: String, Codable, Sendable {
    case open
    case done
    /// 软删除：数据里留着，界面上不显示。
    case deleted
}

public enum TaskSource: String, Codable, Sendable {
    case me
    case agent
}

// MARK: - 任务

public struct Task: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var group: TaskGroup
    /// 空表示归「收集箱」。
    public var projectId: String?
    /// 任务加入总清单的那一天，加入后不再改。
    public var date: DayKey
    /// 排进哪一天的清单；nil 表示只在总清单里，不占某一天。
    public var focusDate: DayKey?
    /// 第一次出现的那一天。
    public var originDate: DayKey
    /// 旧版自动顺延留下的次数，只读保留，新版本不再改它。
    public var carried: Int
    /// 手工顺序：越小越靠前。拖动排序改这个字段。
    public var sort: Int
    public var status: TaskStatus
    public var createdAt: Date
    public var doneAt: Date?
    public var source: TaskSource

    public init(
        id: String,
        title: String,
        group: TaskGroup,
        projectId: String? = nil,
        date: DayKey,
        focusDate: DayKey? = nil,
        originDate: DayKey? = nil,
        carried: Int = 0,
        sort: Int = 0,
        status: TaskStatus = .open,
        createdAt: Date = Date(),
        doneAt: Date? = nil,
        source: TaskSource = .me
    ) {
        self.id = id
        self.title = title
        self.group = group
        self.projectId = projectId
        self.date = date
        self.focusDate = focusDate
        self.originDate = originDate ?? date
        self.carried = carried
        self.sort = sort
        self.status = status
        self.createdAt = createdAt
        self.doneAt = doneAt
        self.source = source
    }

    public var isDone: Bool { status == .done }

    /// 界面上显示的「顺延 2 天」；没顺延过返回 nil。
    public var carriedLabel: String? {
        carried > 0 ? "顺延 \(carried) 天" : nil
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, group, projectId, date, focusDate, originDate, carried, sort, status
        case createdAt, doneAt, source
    }

    /// 手写编解码：字段名与 ARCHITECTURE.md 一致，空值也写成 null，agent 读起来一眼看到字段。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        group = try container.decode(TaskGroup.self, forKey: .group)
        projectId = try container.decodeIfPresent(String.self, forKey: .projectId)
        date = try container.decode(DayKey.self, forKey: .date)
        // 旧版没有 focusDate：它当时所在的那一天就是排进清单的那一天。
        if container.contains(.focusDate) {
            focusDate = try container.decodeIfPresent(DayKey.self, forKey: .focusDate)
        } else {
            focusDate = date
        }
        originDate = try container.decodeIfPresent(DayKey.self, forKey: .originDate) ?? date
        carried = try container.decodeIfPresent(Int.self, forKey: .carried) ?? 0
        sort = try container.decodeIfPresent(Int.self, forKey: .sort) ?? 0
        status = try container.decodeIfPresent(TaskStatus.self, forKey: .status) ?? .open
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        doneAt = try container.decodeIfPresent(Date.self, forKey: .doneAt)
        source = try container.decodeIfPresent(TaskSource.self, forKey: .source) ?? .me
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(group, forKey: .group)
        try container.encode(projectId, forKey: .projectId)
        try container.encode(date, forKey: .date)
        try container.encode(focusDate, forKey: .focusDate)
        try container.encode(originDate, forKey: .originDate)
        try container.encode(carried, forKey: .carried)
        try container.encode(sort, forKey: .sort)
        try container.encode(status, forKey: .status)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(doneAt, forKey: .doneAt)
        try container.encode(source, forKey: .source)
    }
}

// MARK: - 项目

public struct Project: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var createdAt: Date

    public init(id: String, name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

// MARK: - 全量状态（state.json）

public struct AppState: Codable, Equatable, Sendable {
    /// 2 = 每天先安排：任务多了 focusDate，未完成的不再自动进今天。
    public static let currentVersion = 2

    public var version: Int
    public var updatedAt: Date
    /// 上一次顺延算到哪一天（幂等闸）。
    public var lastRollover: DayKey
    public var device: String
    public var projects: [Project]
    public var tasks: [Task]

    public init(
        version: Int = AppState.currentVersion,
        updatedAt: Date = Date(),
        lastRollover: DayKey,
        device: String = AppState.defaultDeviceName,
        projects: [Project] = [],
        tasks: [Task] = []
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.lastRollover = lastRollover
        self.device = device
        self.projects = projects
        self.tasks = tasks
    }

    public static var defaultDeviceName: String {
        let name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let cleaned = name.replacingOccurrences(of: ".local", with: "")
        return cleaned.isEmpty ? "mac" : cleaned
    }
}

// MARK: - 设置（settings.json，不含密码）

/// 同步方式。默认自动：本机一改就传，另外定时看一眼网盘上有没有新任务。
public enum SyncMode: String, Codable, CaseIterable, Sendable {
    case automatic
    case manual
    case scheduled

    public var title: String {
        switch self {
        case .automatic: return "自动"
        case .manual: return "手动"
        case .scheduled: return "定时"
        }
    }

    public var detail: String {
        switch self {
        case .automatic: return "改动后自动上传；也会定时检查网盘上的新任务"
        case .manual: return "只有点「立即同步」时才同步"
        case .scheduled: return "按下面的间隔定时同步"
        }
    }
}

public struct WebDAVSettings: Codable, Equatable, Sendable {
    /// 任意 WebDAV 服务器地址，默认坚果云。
    public var server: String
    public var account: String
    /// 网盘上的目录，默认 `每日清单`；可以多级，如 `备份/每日清单`。
    public var directory: String
    public var enabled: Bool
    /// 是否已经往钥匙串里存过密码。
    public var hasPassword: Bool
    public var syncMode: SyncMode
    /// 自动模式下检查网盘、定时模式下同步的间隔（分钟）。
    public var intervalMinutes: Int

    public init(
        server: String = "https://dav.jianguoyun.com/dav/",
        account: String = "",
        directory: String = "每日清单",
        enabled: Bool = false,
        hasPassword: Bool = false,
        syncMode: SyncMode = .automatic,
        intervalMinutes: Int = 10
    ) {
        self.server = server
        self.account = account
        self.directory = directory
        self.enabled = enabled
        self.hasPassword = hasPassword
        self.syncMode = syncMode
        self.intervalMinutes = Self.clampInterval(intervalMinutes)
    }

    private enum CodingKeys: String, CodingKey {
        case server, account, directory, enabled, hasPassword, syncMode, intervalMinutes
    }

    /// 旧版 settings.json 没有同步方式和间隔，读不到就按默认值走。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        server = try container.decodeIfPresent(String.self, forKey: .server)
            ?? "https://dav.jianguoyun.com/dav/"
        account = try container.decodeIfPresent(String.self, forKey: .account) ?? ""
        directory = try container.decodeIfPresent(String.self, forKey: .directory) ?? "每日清单"
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        hasPassword = try container.decodeIfPresent(Bool.self, forKey: .hasPassword) ?? false
        syncMode = try container.decodeIfPresent(SyncMode.self, forKey: .syncMode) ?? .automatic
        intervalMinutes = Self.clampInterval(
            try container.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 10
        )
    }

    private static func clampInterval(_ minutes: Int) -> Int {
        min(max(minutes, 1), 1440)
    }
}

/// 菜单栏数字怎么显示。
public enum MenuBarCountMode: String, Codable, CaseIterable, Sendable {
    case hidden
    case progress
    case remaining

    public var title: String {
        switch self {
        case .hidden: return "不显示"
        case .progress: return "完成/总数"
        case .remaining: return "只显示未完成"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    /// 一天从几点几分开始算，默认 4:00。也是每天自动弹出安排的时间。
    public var dayBoundaryHour: Int
    public var dayBoundaryMinute: Int
    public var reminderHour: Int
    public var reminderMinute: Int
    public var reminderEnabled: Bool
    /// 「隐藏已完成」只是显示开关，关掉 App 再开还记得。
    public var hideCompleted: Bool
    /// 菜单栏图标后面显示什么数字。
    public var menuBarCountMode: MenuBarCountMode
    /// 最近一次点过「进入今天」的日期；每天第一次打开先出问候页。
    public var lastPlanDay: String?
    /// 最近一次自动弹过每日安排的日期，避免同一天反复弹。
    public var lastAutoPromptDay: String?
    /// 最近一次启动 App 时的版本号；换版本后强制重新安排一次。
    public var lastLaunchedVersion: String?
    public var webdav: WebDAVSettings?

    public init(
        dayBoundaryHour: Int = 4,
        dayBoundaryMinute: Int = 0,
        reminderHour: Int = 21,
        reminderMinute: Int = 0,
        reminderEnabled: Bool = true,
        hideCompleted: Bool = false,
        menuBarCountMode: MenuBarCountMode = .progress,
        lastPlanDay: String? = nil,
        lastAutoPromptDay: String? = nil,
        lastLaunchedVersion: String? = nil,
        webdav: WebDAVSettings? = nil
    ) {
        self.dayBoundaryHour = dayBoundaryHour
        self.dayBoundaryMinute = dayBoundaryMinute
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.reminderEnabled = reminderEnabled
        self.hideCompleted = hideCompleted
        self.menuBarCountMode = menuBarCountMode
        self.lastPlanDay = lastPlanDay
        self.lastAutoPromptDay = lastAutoPromptDay
        self.lastLaunchedVersion = lastLaunchedVersion
        self.webdav = webdav
    }

    private enum CodingKeys: String, CodingKey {
        case dayBoundaryHour, dayBoundaryMinute, reminderHour, reminderMinute, reminderEnabled
        case hideCompleted, menuBarCountMode, lastPlanDay, lastAutoPromptDay, lastLaunchedVersion, webdav
        case showMenuBarCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dayBoundaryHour = min(max(try container.decodeIfPresent(Int.self, forKey: .dayBoundaryHour) ?? 4, 0), 23)
        dayBoundaryMinute = min(max(try container.decodeIfPresent(Int.self, forKey: .dayBoundaryMinute) ?? 0, 0), 59)
        reminderHour = try container.decodeIfPresent(Int.self, forKey: .reminderHour) ?? 21
        reminderMinute = try container.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? 0
        reminderEnabled = try container.decodeIfPresent(Bool.self, forKey: .reminderEnabled) ?? true
        hideCompleted = try container.decodeIfPresent(Bool.self, forKey: .hideCompleted) ?? false
        if let mode = try container.decodeIfPresent(MenuBarCountMode.self, forKey: .menuBarCountMode) {
            menuBarCountMode = mode
        } else {
            let legacy = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarCount) ?? true
            menuBarCountMode = legacy ? .progress : .hidden
        }
        lastPlanDay = try container.decodeIfPresent(String.self, forKey: .lastPlanDay)
        lastAutoPromptDay = try container.decodeIfPresent(String.self, forKey: .lastAutoPromptDay)
        lastLaunchedVersion = try container.decodeIfPresent(String.self, forKey: .lastLaunchedVersion)
        webdav = try container.decodeIfPresent(WebDAVSettings.self, forKey: .webdav)
    }

    public var reminderTimeText: String {
        String(format: "%02d:%02d", reminderHour, reminderMinute)
    }

    public var dayBoundaryTimeText: String {
        String(format: "%02d:%02d", dayBoundaryHour, dayBoundaryMinute)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dayBoundaryHour, forKey: .dayBoundaryHour)
        try container.encode(dayBoundaryMinute, forKey: .dayBoundaryMinute)
        try container.encode(reminderHour, forKey: .reminderHour)
        try container.encode(reminderMinute, forKey: .reminderMinute)
        try container.encode(reminderEnabled, forKey: .reminderEnabled)
        try container.encode(hideCompleted, forKey: .hideCompleted)
        try container.encode(menuBarCountMode, forKey: .menuBarCountMode)
        try container.encodeIfPresent(lastPlanDay, forKey: .lastPlanDay)
        try container.encodeIfPresent(lastAutoPromptDay, forKey: .lastAutoPromptDay)
        try container.encodeIfPresent(lastLaunchedVersion, forKey: .lastLaunchedVersion)
        try container.encodeIfPresent(webdav, forKey: .webdav)
    }
}

public extension AppSettings {
    /// 换了新版本（或第一次装）后，今天要重新安排一次；同版本重启不再重复。
    @discardableResult
    mutating func markLaunched(version: String) -> Bool {
        guard lastLaunchedVersion != version else { return false }
        lastLaunchedVersion = version
        lastPlanDay = nil
        lastAutoPromptDay = nil
        return true
    }

    /// 今天还没安排，也还没自动弹过，就该在到点时弹一次。
    func shouldAutoPrompt(on day: DayKey) -> Bool {
        lastPlanDay != day.rawValue && lastAutoPromptDay != day.rawValue
    }

    mutating func markAutoPrompt(on day: DayKey) {
        lastAutoPromptDay = day.rawValue
    }
}

// MARK: - 每日快照（days/YYYY-MM-DD.json，只读）

public struct DaySnapshot: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public enum Result: String, Codable, Sendable {
            case done
            case carried
            case deleted
        }

        public var taskId: String
        public var title: String
        public var group: TaskGroup
        public var projectId: String?
        public var result: Result
        /// 旧版快照里顺延去了哪天；新版不再自动顺延，也不再写这两个字段。
        public var carriedTo: DayKey?
        /// 旧版的累计顺延天数，只读保留。
        public var carriedDays: Int?

        public init(
            taskId: String,
            title: String,
            group: TaskGroup,
            projectId: String? = nil,
            result: Result,
            carriedTo: DayKey? = nil,
            carriedDays: Int? = nil
        ) {
            self.taskId = taskId
            self.title = title
            self.group = group
            self.projectId = projectId
            self.result = result
            self.carriedTo = carriedTo
            self.carriedDays = carriedDays
        }
    }

    public var date: DayKey
    public var planned: Int
    public var done: Int
    public var items: [Item]
    /// 补出来的快照不是事实，标出来。
    public var estimated: Bool?

    public init(date: DayKey, planned: Int, done: Int, items: [Item], estimated: Bool? = nil) {
        self.date = date
        self.planned = planned
        self.done = done
        self.items = items
        self.estimated = estimated
    }
}
