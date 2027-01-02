import Foundation
import DailyTaskKit

/// 记录请求、返回固定响应的 URLProtocol，用来验证客户端的请求长什么样、错误怎么翻译。
/// 这只能证明「我们发的东西对不对」，真实坚果云的行为要等账号到位再测。
final class StubURLProtocol: URLProtocol {
    static var respond: ((URLRequest) -> (Int, Data))?
    static var failWith: Error?
    static var requests: [URLRequest] = []
    static var bodies: [Data] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        Self.bodies.append(Self.bodyData(of: request))

        if let error = Self.failWith {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let (status, data) = Self.respond?(request) ?? (200, Data())
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["ETag": "\"test-version\""]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func bodyData(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    static func reset() {
        respond = nil
        failWith = nil
        requests = []
        bodies = []
    }
}

enum WebDAVChecks {
    private static let multistatusXML = """
    <?xml version="1.0" encoding="utf-8"?>
    <D:multistatus xmlns:D="DAV:">
      <D:response>
        <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/</D:href>
        <D:propstat>
          <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
          <D:status>HTTP/1.1 200 OK</D:status>
        </D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/state.json</D:href>
        <D:propstat>
          <D:prop>
            <D:resourcetype/>
            <D:getcontentlength>1024</D:getcontentlength>
            <D:getlastmodified>Mon, 01 Dec 2026 13:03:00 GMT</D:getlastmodified>
          </D:prop>
          <D:status>HTTP/1.1 200 OK</D:status>
        </D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/days/</D:href>
        <D:propstat>
          <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
          <D:status>HTTP/1.1 200 OK</D:status>
        </D:propstat>
      </D:response>
    </D:multistatus>
    """

    static func run() throws {
        try parsesMultistatus()
        StubURLProtocol.reset()
        let lists = """
        <D:multistatus xmlns:D="DAV:">
          <D:response><D:href>/dav/每日清单/lists/</D:href><D:collection/></D:response>
          <D:response><D:href>/dav/每日清单/lists/%E6%97%85%E8%A1%8C/</D:href><D:collection/></D:response>
          <D:response><D:href>/dav/每日清单/lists/notes.txt</D:href></D:response>
          <D:response><D:href>/dav/每日清单/lists/other/hidden/</D:href><D:collection/></D:response>
        </D:multistatus>
        """
        StubURLProtocol.respond = { _ in (207, Data(lists.utf8)) }
        let names = try blocking { try await makeClient().listNames() }.get()
        expectEqual(names, ["旅行"])
        StubURLProtocol.reset()
        try putSendsAuthAndBody()
        try mapsErrors()
        try mkcolAndDeleteTolerateAlreadyThere()
        try ensureBuildsDirectoryChain()
        try conflictIsNotRetryable()
        try offlineIsRetryable()
        retryLadder()
        credentialsHeader()
    }

    // MARK: - 工具

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private static func makeClient() -> WebDAVClient {
        WebDAVClient(
            directory: "每日清单",
            credentials: WebDAVCredentials(account: "me@example.com", password: "app-password"),
            session: makeSession()
        )
    }

    private static func blocking<T>(_ body: @escaping () async throws -> T) -> Result<T, Error> {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<T, Error>!
        Swift.Task {
            do {
                result = .success(try await body())
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return result
    }

    // MARK: - 用例

    private static func parsesMultistatus() throws {
        let entries = try WebDAVMultistatus.parse(Data(multistatusXML.utf8))
        expectEqual(entries.count, 3, "三条 response")
        expect(entries[0].isCollection, "第一条是目录")
        expectEqual(entries[0].path, "/dav/每日清单/", "href 要解码")
        expectEqual(entries[1].name, "state.json")
        expectFalse(entries[1].isCollection, "文件不是目录")
        expectEqual(entries[1].contentLength, 1024)
        expectNotNil(entries[1].modifiedAt, "要能读出修改时间")
        expect(entries[2].isCollection, "days/ 是目录")

        // 不是 XML 时要给出人话，不崩。
        do {
            _ = try WebDAVMultistatus.parse(Data("not xml".utf8))
            expect(false, "坏 XML 应该报错")
        } catch let error as WebDAVError {
            if case .badPayload = error {
                expect(true, "坏 XML 报 badPayload")
            } else {
                expect(false, "坏 XML 应报 badPayload，实际 \(error)")
            }
        }
    }

    private static func putSendsAuthAndBody() throws {
        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (201, Data()) }
        let client = makeClient()

        let result = blocking {
            try await client.put(Data("{\"hello\":1}".utf8), to: "state.json", contentType: "application/json")
        }
        guard case .success = result else {
            expect(false, "PUT 应该成功：\(result)")
            return
        }

        let request = try require(StubURLProtocol.requests.first)
        expectEqual(request.httpMethod, "PUT")
        expectEqual(request.url?.absoluteString, "https://dav.jianguoyun.com/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/state.json")
        expectEqual(request.value(forHTTPHeaderField: "Authorization"), WebDAVCredentials(account: "me@example.com", password: "app-password").basicAuthHeader)
        expectEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        expectEqual(String(decoding: StubURLProtocol.bodies.first ?? Data(), as: UTF8.self), "{\"hello\":1}")

        // 子目录也要拼对。
        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (201, Data()) }
        _ = blocking { try await client.put(Data("x".utf8), to: "days/2026-12-01.md") }
        expectEqual(
            StubURLProtocol.requests.first?.url?.absoluteString,
            "https://dav.jianguoyun.com/dav/%E6%AF%8F%E6%97%A5%E6%B8%85%E5%8D%95/days/2026-12-01.md"
        )
    }

    private static func mapsErrors() throws {
        let client = makeClient()

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (401, Data()) }
        let unauthorized = blocking { try await client.put(Data(), to: "state.json") }
        guard case .failure(let error) = unauthorized else {
            expect(false, "401 应该失败")
            return
        }
        expectEqual(error as? WebDAVError, .unauthorized)
        expectFalse((error as? WebDAVError)?.isRetryable ?? true, "密码错不该无限重试")
        expectEqual((error as? WebDAVError)?.errorDescription, "网盘账号或密码不对")

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (429, Data()) }
        let limited = blocking { try await client.put(Data(), to: "state.json") }
        guard case .failure(let limitedError) = limited else {
            expect(false, "429 应该失败")
            return
        }
        expectEqual(limitedError as? WebDAVError, .rateLimited)
        expect((limitedError as? WebDAVError)?.isRetryable ?? false, "限流可以重试")

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (409, Data()) }
        let conflict = blocking { try await client.put(Data(), to: "state.json") }
        guard case .failure(let conflictError) = conflict else {
            expect(false, "409 应该失败")
            return
        }
        expectEqual(conflictError as? WebDAVError, .conflict)
        expectFalse((conflictError as? WebDAVError)?.isRetryable ?? true, "409 重试也没用")
        expectEqual((conflictError as? WebDAVError)?.errorDescription, "网盘不认这个目录（409），检查服务器地址和目录名")

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (500, Data()) }
        let broken = blocking { try await client.put(Data(), to: "state.json") }
        guard case .failure(let brokenError) = broken else {
            expect(false, "500 应该失败")
            return
        }
        expectEqual(brokenError as? WebDAVError, .unexpectedStatus(500))
    }

    /// 第一轮同步必须先把目录建出来，否则 PUT 会 409。
    private static func ensureBuildsDirectoryChain() throws {
        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (201, Data()) }
        let client = makeClient()

        let first = blocking { try await client.ensureCollections() }
        guard case .success = first else {
            expect(false, "建目录应该成功：\(first)")
            return
        }

        let methods = StubURLProtocol.requests.map { $0.httpMethod }
        expectEqual(methods, Array(repeating: "MKCOL", count: 6), "基础目录 + 五个子目录")
        let paths = StubURLProtocol.requests.compactMap { $0.url?.path }
        expectEqual(paths, [
            "/dav/每日清单",
            "/dav/每日清单/days",
            "/dav/每日清单/projects",
            "/dav/每日清单/inbox",
            "/dav/每日清单/inbox/done",
            "/dav/每日清单/inbox/rejected",
        ], "父目录先建，再建子目录")

        // 建过一次就不再发请求。
        StubURLProtocol.reset()
        _ = blocking { try await client.ensureCollections() }
        expectEqual(StubURLProtocol.requests.count, 0, "同一客户端只建一次")

        // 405（已存在）也能吞掉。
        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (405, Data()) }
        let again = blocking { try await client.ensureCollections(force: true) }
        if case .failure(let error) = again {
            expect(false, "405 说明目录已存在，不该报错：\(error)")
        }
    }

    /// 目录建不出来（父目录没有、地址不对）时给 409，且不无限重试。
    private static func conflictIsNotRetryable() throws {
        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (409, Data()) }
        let client = makeClient()
        let result = blocking { try await client.ensureCollections() }
        guard case .failure(let error) = result else {
            expect(false, "409 应该失败")
            return
        }
        expectEqual(error as? WebDAVError, .conflict)
        expectFalse((error as? WebDAVError)?.isRetryable ?? true, "409 不该重试")
    }

    private static func mkcolAndDeleteTolerateAlreadyThere() throws {
        let client = makeClient()

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (405, Data()) }
        let mkcol = blocking { try await client.mkcol("days") }
        if case .failure(let error) = mkcol {
            expect(false, "405 说明目录已存在，不该报错：\(error)")
        }

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (404, Data()) }
        let delete = blocking { try await client.delete("inbox/old.txt") }
        if case .failure(let error) = delete {
            expect(false, "删不存在的文件不算错：\(error)")
        }

        StubURLProtocol.reset()
        StubURLProtocol.respond = { _ in (207, Data(multistatusXML.utf8)) }
        let listing = blocking { try await client.propfind("inbox") }
        guard case .success(let entries) = listing else {
            expect(false, "PROPFIND 应该成功")
            return
        }
        expectEqual(entries.count, 3)
        expectEqual(StubURLProtocol.requests.first?.httpMethod, "PROPFIND")
        expectEqual(StubURLProtocol.requests.first?.value(forHTTPHeaderField: "Depth"), "1")
    }

    private static func offlineIsRetryable() throws {
        let client = makeClient()
        StubURLProtocol.reset()
        StubURLProtocol.failWith = URLError(.notConnectedToInternet)
        let result = blocking { try await client.put(Data(), to: "state.json") }
        guard case .failure(let error) = result else {
            expect(false, "断网应该失败")
            return
        }
        expectEqual(error as? WebDAVError, .offline)
        expect((error as? WebDAVError)?.isRetryable ?? false, "断网要能补传")
        expectEqual((error as? WebDAVError)?.errorDescription, "现在没联网，等联网后自动补传")
        StubURLProtocol.reset()
    }

    private static func retryLadder() {
        expectEqual(RetryPolicy.delay(forAttempt: 0), 5)
        expectEqual(RetryPolicy.delay(forAttempt: 1), 30)
        expectEqual(RetryPolicy.delay(forAttempt: 2), 120)
        expectEqual(RetryPolicy.delay(forAttempt: 3), 600)
        expectEqual(RetryPolicy.delay(forAttempt: 9), 600, "超过阶梯就一直是 10 分钟")
        expectEqual(RetryPolicy.maxAttempts, 10)
    }

    private static func credentialsHeader() {
        let credentials = WebDAVCredentials(account: "a@b.com", password: "secret")
        let expected = "Basic " + Data("a@b.com:secret".utf8).base64EncodedString()
        expectEqual(credentials.basicAuthHeader, expected)
    }
}
