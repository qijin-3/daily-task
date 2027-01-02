import Foundation
import DailyTaskKit

enum ExportChecks {
    private static func makeClient() -> WebDAVClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return WebDAVClient(
            directory: "每日清单",
            credentials: WebDAVCredentials(account: "me@example.com", password: "app-password"),
            session: URLSession(configuration: configuration)
        )
    }

    private static func runSync(_ service: SyncService) -> Result<SyncReport, Error> {
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<SyncReport, Error>!
        Swift.Task {
            do {
                outcome = .success(try await service.runOnce())
            } catch {
                outcome = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return outcome
    }

    static func run() throws {
        let project = Project(id: "p_daily", name: "日常", createdAt: Fixtures.date("2026-11-28"))
        let state = AppState(
            lastRollover: Fixtures.day("2026-12-01"),
            device: "test-mac",
            projects: [project],
            tasks: [
                Fixtures.task("交报销单", on: "2026-12-01", group: .important, carried: 1, projectId: "p_daily"),
                Fixtures.task("买牛奶", on: "2026-12-01", id: "t_20261201_0002"),
            ]
        )
        let snapshot = DaySnapshot(
            date: Fixtures.day("2026-11-30"),
            planned: 2,
            done: 1,
            items: [
                .init(taskId: "a", title: "回邮件", group: .important, result: .done),
                .init(taskId: "b", title: "交报销单", group: .important, projectId: "p_daily", result: .carried,
                      carriedTo: Fixtures.day("2026-12-01"), carriedDays: 1),
            ]
        )

        let files = try LocalExporter.files(state: state, snapshots: [snapshot], today: Fixtures.day("2026-12-01"))
        let paths = files.map(\.path).sorted()
        expectEqual(paths, [
            "SCHEMA.md",
            "days/2026-11-30.md",
            "projects/日常.md",
            "state.json",
            "today.md",
        ], "要生成这五份文件")

        let today = try require(files.first { $0.path == "today.md" })
        let todayText = String(decoding: today.data, as: UTF8.self)
        expect(todayText.contains("# 2026-12-01 周二 · 完成 0/2"))
        expect(todayText.contains("- [ ] 交报销单 #日常"))
        expectFalse(todayText.contains("顺延"), "新版 today.md 不再写顺延")

        let day = try require(files.first { $0.path == "days/2026-11-30.md" })
        expect(String(decoding: day.data, as: UTF8.self).contains("- [ ] 交报销单 #日常"))
        expectFalse(String(decoding: day.data, as: UTF8.self).contains("顺延"), "新版日子记录不再写顺延")

        let projectFile = try require(files.first { $0.path == "projects/日常.md" })
        expect(String(decoding: projectFile.data, as: UTF8.self).contains("# 日常 · 1 条任务 · 0 条完成"))

        let stateFile = try require(files.first { $0.path == "state.json" })
        expectEqual(stateFile.contentType, "application/json; charset=utf-8")
        let decoded = try JSONCoding.decode(AppState.self, from: stateFile.data)
        expectEqual(decoded.tasks.count, 2, "state.json 要能原样读回来")

        expectEqual(LocalExporter.safeFileName("日常"), "日常")
        expectEqual(LocalExporter.safeFileName("工作/项目:一"), "工作_项目_一")
        expectEqual(LocalExporter.safeFileName(""), "未命名")

        // 落到本地目录。
        let storage = MemoryStorage()
        let storePaths = StorePaths(root: URL(fileURLWithPath: "/tmp/dailytask-export"))
        try LocalExporter.write(files: files, paths: storePaths, storage: storage)
        for path in paths {
            expect(storage.exists(storePaths.root.appendingPathComponent(path)), "\(path) 要写进数据目录")
        }
    }
}

enum SyncChecks {
    private static let inboxListing = """
    <?xml version="1.0" encoding="utf-8"?>
    <D:multistatus xmlns:D="DAV:">
      <D:response>
        <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/inbox/</D:href>
        <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/inbox/a.txt</D:href>
        <D:propstat><D:prop><D:resourcetype/></D:prop></D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/inbox/b.txt</D:href>
        <D:propstat><D:prop><D:resourcetype/></D:prop></D:propstat>
      </D:response>
    </D:multistatus>
    """

    private static func makeClient() -> WebDAVClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return WebDAVClient(
            directory: "每日清单",
            credentials: WebDAVCredentials(account: "me@example.com", password: "app-password"),
            session: URLSession(configuration: configuration)
        )
    }

    private static func runSync(_ service: SyncService) -> Result<SyncReport, Error> {
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<SyncReport, Error>!
        Swift.Task {
            do {
                outcome = .success(try await service.runOnce())
            } catch {
                outcome = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return outcome
    }

    static func run() throws {
        let storage = MemoryStorage()
        let paths = StorePaths(root: URL(fileURLWithPath: "/tmp/dailytask-sync"))
        let store = TaskStore(
            paths: paths,
            storage: storage,
            now: { Fixtures.date("2026-12-01", hour: 9) }
        )

        let client = makeClient()

        StubURLProtocol.reset()
        StubURLProtocol.respond = { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""
            switch method {
            case "PROPFIND":
                return (207, Data(inboxListing.utf8))
            case "GET":
                if path.hasSuffix("state.json") { return (404, Data()) }
                if path.hasSuffix("a.txt") {
                    return (200, Data("- [重要] 交报销单 #日常\n- 回复王工的邮件\n".utf8))
                }
                return (200, Data("- #只有项目名\n".utf8))
            case "MOVE":
                return (201, Data())
            default:
                return (201, Data())
            }
        }

        let service = SyncService(store: store, client: client, paths: paths, storage: storage)
        let outcome = runSync(service)

        guard case .success(let report) = outcome else {
            expect(false, "同步应该跑通：\(String(describing: outcome))")
            return
        }

        expect(report.uploadedFiles.contains("state.json"), "state.json 要传")
        expect(report.uploadedFiles.contains("today.md"), "today.md 要传")
        expect(report.uploadedFiles.contains("SCHEMA.md"), "SCHEMA.md 要传")
        expectEqual(report.inboxFiles.sorted(), ["a.txt", "b.txt"], "要收到两个 inbox 文件")
        expectEqual(report.addedTaskCount, 2, "a.txt 里两行都是任务")
        expectEqual(report.rejectedLineCount, 1, "b.txt 那行看不懂")
        expectEqual(report.message, "agent 加了 2 条，有 1 行没看懂")

        // 任务真的进了总清单，来源标 agent；新任务不自动排进今天。
        let added = store.openTasks()
        expectEqual(added.count, 2)
        expect(added.allSatisfy { $0.focusDate == nil }, "agent 新加的任务只进总清单")
        expect(store.tasks(on: Fixtures.day("2026-12-01")).isEmpty, "今天的清单没有被自动塞进来")
        expectEqual(added.first(where: { $0.title == "交报销单" })?.group, .important)
        expectEqual(added.first(where: { $0.title == "交报销单" })?.source, .agent)
        expectEqual(store.projectName(for: added.first(where: { $0.title == "交报销单" })?.projectId), "日常", "项目不存在要自动建")

        // 归档：处理完的挪走，看不懂的整份挪到 rejected/。
        let moves = StubURLProtocol.requests
            .filter { $0.httpMethod == "MOVE" }
            .compactMap { $0.value(forHTTPHeaderField: "Destination") }
            .map { $0.removingPercentEncoding ?? $0 }
        expect(moves.contains { $0.hasSuffix("/inbox/done/a.txt") }, "a.txt 要挪到 done/，实际：\(moves)")
        expect(moves.contains { $0.hasSuffix("/inbox/rejected/b.txt") }, "b.txt 要挪到 rejected/")

        // 本地也生成了给 agent 看的文件。
        expect(storage.exists(paths.root.appendingPathComponent("today.md")), "本地要留一份 today.md")
        expect(storage.exists(paths.root.appendingPathComponent("SCHEMA.md")), "本地要留一份 SCHEMA.md")

        // 密码错：直接抛出来，界面显示人话。
        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (401, Data()) }
        let failing = SyncService(store: store, client: client, paths: paths, storage: storage)
        var failure: Error?
        let second = DispatchSemaphore(value: 0)
        Swift.Task {
            do { _ = try await failing.runOnce() } catch { failure = error }
            second.signal()
        }
        second.wait()
        expectEqual(failure as? WebDAVError, .unauthorized)

        StubURLProtocol.reset()
        try onlyChangedFilesAreUploaded()
        try multipleLists()
    }

    private static func multipleLists() throws {
        let storage = MemoryStorage()
        let paths = StorePaths(root: URL(fileURLWithPath: "/tmp/lists-test"))
        let a = TaskStore(paths: paths, storage: storage)
        _ = a.addTask(text: "默认任务")
        var config = WebDAVSettings(account: "me@example.com", enabled: true)
        config.listName = "工作"
        try a.selectList(config)
        expect(a.state.tasks.isEmpty)
        let row = try require(a.addPlannedTask(text: "同步"))
        let project = try require(a.addProject(named: "项目"))
        a.setProject(row.id, to: project.id)
        let reloaded = TaskStore(paths: paths, storage: storage)
        expectEqual(reloaded.settings.webdav?.listName, "工作")
        expectEqual(reloaded.tasks(on: a.today).first?.id, row.id)
        config.listName = "私人"
        try a.selectList(config, copyCurrent: true)
        expectEqual(a.state.tasks.first?.id, row.id)
        _ = a.toggleDone(row.id)
        config.listName = nil
        try a.selectList(config)
        expectEqual(a.state.tasks.map(\.title), ["默认任务"])
        config.listName = "工作"
        try a.selectList(config)
        expectFalse(a.state.tasks[0].isDone, "切回原清单时不混入副本勾选")
        expectFalse(WebDAVSettings.validListName("../bad"), "拒绝路径")
        expectFalse(WebDAVSettings.validListName("a/b"), "拒绝路径")
        let b = TaskStore(paths: StorePaths(root: URL(fileURLWithPath: "/tmp/lists-b")), storage: storage)
        try b.selectList(config)
        let session = URLSessionConfiguration.ephemeral
        session.protocolClasses = [StubURLProtocol.self]
        let client = WebDAVClient(serverURL: URL(string: "https://example.com/dav/")!, directory: config.remoteDirectory, credentials: makeClient().credentials,
                                  session: URLSession(configuration: session))
        func sync(_ store: TaskStore) throws -> SyncReport {
            try runSync(SyncService(store: store, client: client, paths: store.paths, storage: storage)).get()
        }
        StubURLProtocol.reset()
        defer { StubURLProtocol.reset() }
        var remote: Data?
        var reject = false
        StubURLProtocol.respond = { request in
            if request.httpMethod == "PROPFIND" { return (404, Data()) }
            if request.url?.lastPathComponent == "state.json" {
                if request.httpMethod == "GET" { return (remote == nil ? 404 : 200, remote ?? Data()) }
                if request.httpMethod == "PUT" {
                    let header = remote == nil ? "If-None-Match" : "If-Match"
                    guard !reject, request.value(forHTTPHeaderField: header) == (remote == nil ? "*" : "\"test-version\"") else { return (412, Data()) }
                    remote = StubURLProtocol.bodies.last
                }
            }
            return (201, Data())
        }
        _ = try sync(a)
        _ = try sync(b)
        expectEqual(b.task(withID: row.id)?.projectId, project.id)
        _ = b.toggleDone(row.id)
        _ = try sync(b)
        _ = a.addTask(text: "本机新增")
        _ = try sync(a)
        expectEqual(a.task(withID: row.id)?.isDone, true)
        _ = try sync(b)
        expectEqual(b.state.tasks.count, 2)
        _ = a.updateText(row.id, title: "A")
        _ = b.updateText(row.id, title: "B")
        _ = try sync(b)
        let report = try sync(a)
        expect(report.message?.contains("backup") == true)
        expectEqual(a.task(withID: row.id)?.title, "B")
        a.deleteTask(row.id)
        reject = true
        do { _ = try sync(a); expect(false, "应拒绝过期写入") }
        catch WebDAVError.unexpectedStatus(412) {}
        reject = false
        _ = try sync(a)
        _ = try sync(b)
        expectEqual(b.state.tasks.first(where: { $0.id == row.id })?.status, .deleted)
        remote = Data("broken".utf8)
        do { _ = try sync(a); expect(false, "不能覆盖损坏的清单") }
        catch is DecodingError {}
        expectEqual(remote, Data("broken".utf8))
    }

    /// 内容没变就不重复传：省请求，避开坚果云限流。
    private static func onlyChangedFilesAreUploaded() throws {
        let emptyListing = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/inbox/</D:href>
            <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat>
          </D:response>
        </D:multistatus>
        """

        let storage = MemoryStorage()
        let paths = StorePaths(root: URL(fileURLWithPath: "/tmp/dailytask-sync-unchanged"))
        let store = TaskStore(
            paths: paths,
            storage: storage,
            now: { Fixtures.date("2026-12-01", hour: 9) }
        )
        _ = store.addTask(text: "买牛奶")

        StubURLProtocol.reset()
        var state: Data?
        StubURLProtocol.respond = { request in
            if request.httpMethod == "PROPFIND" { return (207, Data(emptyListing.utf8)) }
            if request.httpMethod == "GET" { return (state == nil ? 404 : 200, state ?? Data()) }
            if request.httpMethod == "MOVE" {
                guard request.value(forHTTPHeaderField: "Overwrite") == "F" else { return (409, Data()) }
            }
            if request.httpMethod == "PUT", request.url?.pathExtension == "json" {
                state = StubURLProtocol.bodies.last
            }
            return (201, Data())
        }

        let service = SyncService(store: store, client: makeClient(), paths: paths, storage: storage)
        let first = runSync(service)
        guard case .success(let firstReport) = first else {
            expect(false, "第一次同步应该成功")
            return
        }
        expect(firstReport.uploadedFiles.contains("state.json"), "第一次要传 state.json")
        let putsAfterFirst = StubURLProtocol.requests.filter { $0.httpMethod == "PUT" }.count
        expect(putsAfterFirst >= 3, "第一次至少传 state.json / today.md / SCHEMA.md")

        let second = runSync(service)
        guard case .success(let secondReport) = second else {
            expect(false, "第二次同步应该成功")
            return
        }
        expect(secondReport.uploadedFiles.isEmpty, "内容没变就不该再传，实际传了：\(secondReport.uploadedFiles)")
        expectEqual(
            StubURLProtocol.requests.filter { $0.httpMethod == "PUT" }.count,
            putsAfterFirst,
            "PUT 次数不该增加"
        )

        // 改了内容就要重传。
        _ = store.addTask(text: "再记一条")
        let third = runSync(service)
        guard case .success(let thirdReport) = third else {
            expect(false, "第三次同步应该成功")
            return
        }
        expect(thirdReport.uploadedFiles.contains("state.json"), "内容变了要重传 state.json")
        expectFalse(thirdReport.uploadedFiles.contains("today.md"), "只记到总清单的任务不改 today.md")

        _ = store.addPlannedTask(text: "排进今天", on: Fixtures.day("2026-12-01"))
        let fourth = runSync(service)
        guard case .success(let fourthReport) = fourth else {
            expect(false, "第四次同步应该成功")
            return
        }
        expect(fourthReport.uploadedFiles.contains("today.md"), "排进今天的任务改了 today.md，要重传")
        StubURLProtocol.reset()
    }
}
