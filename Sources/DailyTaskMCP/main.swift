import Foundation
import DailyTaskKit

/// 今日清单（ZenDay）的 MCP 服务：stdio + JSON-RPC。
///
/// AI 客户端把 `DailyTaskMCP` 当命令启动，就能读今天的清单、加任务、勾完成、
/// 改重要性/项目。写入落在本机数据目录，写完通知正在跑的 App 重新读盘。
final class MCPServer {
    static let version = "0.10.2"
    private let paths = StorePaths.default
    private let storage = LocalFileStorage()

    func run() {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            handle(line: trimmed)
        }
    }

    // MARK: - 消息

    private func handle(line: String) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = message["method"] as? String
        else {
            write(error: -32700, message: "看不懂这条 JSON", id: nil)
            return
        }

        let id = message["id"]
        let params = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let protocolVersion = params["protocolVersion"] as? String ?? "2024-11-05"
            result([
                "protocolVersion": protocolVersion,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "zen-day", "version": Self.version],
            ], id: id)

        case "notifications/initialized", "notifications/cancelled":
            break

        case "ping":
            result([:], id: id)

        case "tools/list":
            result(["tools": Self.tools], id: id)

        case "tools/call":
            guard let name = params["name"] as? String else {
                write(error: -32602, message: "缺少工具名", id: id)
                return
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            callTool(name: name, arguments: arguments, id: id)

        default:
            write(error: -32601, message: "没有这个方法：\(method)", id: id)
        }
    }

    private func callTool(name: String, arguments: [String: Any], id: Any?) {
        do {
            let text = try execute(name: name, arguments: arguments)
            result(["content": [["type": "text", "text": text]]], id: id)
        } catch let error as MCPToolError {
            write(error: -32602, message: error.message, id: id)
        } catch {
            write(error: -32603, message: error.localizedDescription, id: id)
        }
    }

    // MARK: - 工具

    private func execute(name: String, arguments: [String: Any]) throws -> String {
        switch name {
        case "today_summary":
            return try withStore { store in
                let day = try day(from: arguments["date"], fallback: store.today)
                let tasks = store.tasks(on: day).filter { $0.status != .deleted }
                let done = tasks.filter(\.isDone).count
                return jsonString([
                    "date": day.rawValue,
                    "total": tasks.count,
                    "done": done,
                    "open": tasks.count - done,
                    "tasks": tasks.map { taskJSON($0, store: store) },
                ])
            }

        case "list_tasks":
            return try withStore { store in
                let day = try day(from: arguments["date"], fallback: store.today)
                let includeDone = arguments["include_done"] as? Bool ?? true
                let tasks = store.tasks(on: day)
                    .filter { $0.status != .deleted && (includeDone || !$0.isDone) }
                return jsonString([
                    "date": day.rawValue,
                    "tasks": tasks.map { taskJSON($0, store: store) },
                ])
            }

        case "list_unfinished":
            return try withStore { store in
                let tasks = store.openTasks()
                return jsonString([
                    "total": tasks.count,
                    "limit": TaskStore.totalOpenLimit,
                    "tasks": tasks.map { taskJSON($0, store: store) },
                ])
            }

        case "add_task":
            let title = (arguments["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw MCPToolError("title 不能为空") }
            return try withStore { store in
                let taskGroup = try group(from: arguments["group"])
                let day = try day(from: arguments["date"], fallback: store.today)
                let project = (arguments["project"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let parsed = ParsedTaskLine(
                    title: title,
                    group: taskGroup,
                    projectName: (project?.isEmpty ?? true) ? nil : project
                )
                guard let task = store.addTask(parsed: parsed, date: day) else {
                    throw MCPToolError(store.lastErrorMessage ?? "加任务失败")
                }
                notifyApp()
                return jsonString(taskJSON(task, store: store))
            }

        case "complete_task":
            let id = try requiredID(arguments)
            return try withStore { store in
                guard let task = store.task(withID: id) else { throw MCPToolError("找不到这条任务") }
                if !task.isDone {
                    guard store.toggleDone(id) else {
                        throw MCPToolError(store.lastErrorMessage ?? "完成失败")
                    }
                    notifyApp()
                }
                return jsonString(taskJSON(store.task(withID: id) ?? task, store: store))
            }

        case "reopen_task":
            let id = try requiredID(arguments)
            return try withStore { store in
                guard let task = store.task(withID: id) else { throw MCPToolError("找不到这条任务") }
                if task.isDone {
                    guard store.toggleDone(id) else {
                        throw MCPToolError(store.lastErrorMessage ?? "恢复失败")
                    }
                    notifyApp()
                }
                return jsonString(taskJSON(store.task(withID: id) ?? task, store: store))
            }

        case "set_group":
            let id = try requiredID(arguments)
            let taskGroup = try group(from: arguments["group"])
            return try withStore { store in
                guard let task = store.task(withID: id) else { throw MCPToolError("找不到这条任务") }
                guard store.setGroup(id, to: taskGroup) else {
                    throw MCPToolError(store.lastErrorMessage ?? "改分组失败")
                }
                notifyApp()
                return jsonString(taskJSON(store.task(withID: id) ?? task, store: store))
            }

        case "set_project":
            let id = try requiredID(arguments)
            return try withStore { store in
                guard let task = store.task(withID: id) else { throw MCPToolError("找不到这条任务") }
                let raw = arguments["project"] as? String
                let projectId: String?
                if let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    projectId = store.addProject(named: raw)?.id
                } else {
                    projectId = nil
                }
                store.setProject(id, to: projectId)
                notifyApp()
                return jsonString(taskJSON(store.task(withID: id) ?? task, store: store))
            }

        case "list_projects":
            return try withStore { store in
                jsonString([
                    "projects": store.state.projects.map { ["id": $0.id, "name": $0.name] },
                ])
            }

        case "create_project":
            let name = (arguments["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw MCPToolError("name 不能为空") }
            return try withStore { store in
                guard let project = store.addProject(named: name) else {
                    throw MCPToolError("建项目失败")
                }
                notifyApp()
                return jsonString(["id": project.id, "name": project.name])
            }

        case "get_task":
            let id = try requiredID(arguments)
            return try withStore { store in
                guard let task = store.task(withID: id) else { throw MCPToolError("找不到这条任务") }
                return jsonString(taskJSON(task, store: store))
            }

        default:
            throw MCPToolError("没有这个工具：\(name)")
        }
    }

    // MARK: - 数据

    private func withStore<T>(_ body: (TaskStore) throws -> T) throws -> T {
        let lock = FileLock(path: paths.root.appendingPathComponent(".mcp.lock"))
        defer { lock.release() }
        let directory = paths.root
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = TaskStore(paths: paths, storage: storage)
        return try body(store)
    }

    private func day(from raw: Any?, fallback: DayKey) throws -> DayKey {
        guard let text = raw as? String, !text.isEmpty else { return fallback }
        guard let day = DayKey(rawValue: text) else { throw MCPToolError("日期要写成 YYYY-MM-DD") }
        return day
    }

    private func group(from raw: Any?) throws -> TaskGroup {
        guard let text = raw as? String, !text.isEmpty else { return .normal }
        switch text {
        case "important", "重要": return .important
        case "normal", "正常", "其他": return .normal
        case "watching", "关注": return .watching
        default: throw MCPToolError("group 只能是 important / normal / watching")
        }
    }

    private func requiredID(_ arguments: [String: Any]) throws -> String {
        guard let id = arguments["id"] as? String, !id.isEmpty else {
            throw MCPToolError("缺少任务 id")
        }
        return id
    }

    private func taskJSON(_ task: Task, store: TaskStore? = nil) -> [String: Any] {
        var dict: [String: Any] = [
            "id": task.id,
            "title": task.title,
            "group": task.group.rawValue,
            "status": task.status.rawValue,
            "date": task.date.rawValue,
            "focusDate": task.focusDate?.rawValue ?? NSNull(),
            "carried": task.carried,
            "source": task.source.rawValue,
        ]
        if let projectId = task.projectId {
            dict["projectId"] = projectId
            dict["projectName"] = store?.projectName(for: projectId) ?? NSNull()
        }
        return dict
    }

    private func notifyApp() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.jin.dailytask.reloadFromDisk"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    // MARK: - 输出

    private func jsonString(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }

    private func result(_ payload: [String: Any], id: Any?) {
        send(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": payload])
    }

    private func write(error code: Int, message: String, id: Any?) {
        send(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    private func send(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }

    // MARK: - 工具表

    private static let tools: [[String: Any]] = [
        [
            "name": "today_summary",
            "description": "看某一天的清单：排了几条、做完几条、还剩哪些。默认今天。",
            "inputSchema": [
                "type": "object",
                "properties": ["date": ["type": "string", "description": "YYYY-MM-DD，默认今天"]],
            ],
        ],
        [
            "name": "list_tasks",
            "description": "列出某一天的任务。默认今天，默认包含已完成的。",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "date": ["type": "string", "description": "YYYY-MM-DD，默认今天"],
                    "include_done": ["type": "boolean", "description": "默认 true"],
                ],
            ],
        ],
        [
            "name": "list_unfinished",
            "description": "列出总清单里所有没做完的（跨天，最多 99 条）。只想看今天要做的，用 today_summary 或 list_tasks。",
            "inputSchema": ["type": "object", "properties": [:]],
        ],
        [
            "name": "add_task",
            "description": "加一条任务到总清单（不会自动进今天；进今天要用户在安排窗口挑或右键添加到今日）。默认正常重要性；可以挂项目。",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "group": ["type": "string", "enum": ["important", "normal", "watching"]],
                    "project": ["type": "string"],
                    "date": ["type": "string", "description": "记入总清单的日期 YYYY-MM-DD，默认今天；不是排进那天的清单"],
                ],
                "required": ["title"],
            ],
        ],
        [
            "name": "complete_task",
            "description": "把一条任务标记完成。",
            "inputSchema": [
                "type": "object",
                "properties": ["id": ["type": "string"]],
                "required": ["id"],
            ],
        ],
        [
            "name": "reopen_task",
            "description": "把完成的任务改回未完成。",
            "inputSchema": [
                "type": "object",
                "properties": ["id": ["type": "string"]],
                "required": ["id"],
            ],
        ],
        [
            "name": "set_group",
            "description": "改重要性：important / normal / watching。",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "string"],
                    "group": ["type": "string", "enum": ["important", "normal", "watching"]],
                ],
                "required": ["id", "group"],
            ],
        ],
        [
            "name": "set_project",
            "description": "把任务挂到项目；project 传空字符串就收回收集箱。",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "string"],
                    "project": ["type": "string"],
                ],
                "required": ["id"],
            ],
        ],
        [
            "name": "list_projects",
            "description": "列出所有项目。",
            "inputSchema": ["type": "object", "properties": [:]],
        ],
        [
            "name": "create_project",
            "description": "新建一个项目。",
            "inputSchema": [
                "type": "object",
                "properties": ["name": ["type": "string"]],
                "required": ["name"],
            ],
        ],
        [
            "name": "get_task",
            "description": "按 id 看一条任务。",
            "inputSchema": [
                "type": "object",
                "properties": ["id": ["type": "string"]],
                "required": ["id"],
            ],
        ],
    ]
}

struct MCPToolError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// 简单文件锁：同一个数据目录的 MCP 请求排队处理。
final class FileLock {
    private var descriptor: Int32 = -1

    init(path: URL) {
        descriptor = open(path.path, O_CREAT | O_RDWR, 0o644)
        if descriptor >= 0 {
            flock(descriptor, LOCK_EX)
        }
    }

    func release() {
        guard descriptor >= 0 else { return }
        flock(descriptor, LOCK_UN)
        close(descriptor)
        descriptor = -1
    }

    deinit { release() }
}

MCPServer().run()
