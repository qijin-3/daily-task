import Foundation

// MARK: - 凭据

public struct WebDAVCredentials: Sendable {
    public var account: String
    public var password: String

    public init(account: String, password: String) {
        self.account = account
        self.password = password
    }

    public var basicAuthHeader: String {
        let raw = Data("\(account):\(password)".utf8).base64EncodedString()
        return "Basic \(raw)"
    }
}

// MARK: - 错误

/// 失败原因要说人话，界面上直接显示；不写网盘返回的原始英文。
public enum WebDAVError: LocalizedError, Equatable {
    case notConfigured
    case unauthorized
    case notFound
    case rateLimited
    case offline
    /// 409：目录建不出来，通常是地址或目录名不对。
    case conflict
    case unexpectedStatus(Int)
    case badPayload(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "还没填网盘账号"
        case .unauthorized:
            return "网盘账号或密码不对"
        case .notFound:
            return "网盘上找不到这个目录"
        case .rateLimited:
            return "网盘暂时限流，过一会儿再试"
        case .offline:
            return "现在没联网，等联网后自动补传"
        case .conflict:
            return "网盘不认这个目录（409），检查服务器地址和目录名"
        case .unexpectedStatus(412): return "另一台设备刚改了清单，请重新同步"
        case .unexpectedStatus(let code):
            return "网盘返回了 \(code)"
        case .badPayload(let detail):
            return "网盘返回的内容看不懂：\(detail)"
        }
    }

    /// 值不值得再试。
    public var isRetryable: Bool {
        switch self {
        case .offline, .rateLimited, .unexpectedStatus:
            return true
        case .notConfigured, .unauthorized, .notFound, .conflict, .badPayload:
            return false
        }
    }
}

// MARK: - 目录项

public struct WebDAVEntry: Equatable, Sendable {
    public var path: String
    public var isCollection: Bool
    public var contentLength: Int?
    public var modifiedAt: Date?

    public init(path: String, isCollection: Bool, contentLength: Int? = nil, modifiedAt: Date? = nil) {
        self.path = path
        self.isCollection = isCollection
        self.contentLength = contentLength
        self.modifiedAt = modifiedAt
    }

    public var name: String {
        (path as NSString).lastPathComponent
    }
}

// MARK: - 重试

/// 离线队列的退避：5s / 30s / 2min / 10min，最多 10 次（ARCHITECTURE.md §4）。
public enum RetryPolicy {
    public static let maxAttempts = 10
    private static let ladder: [TimeInterval] = [5, 30, 120, 600]

    public static func delay(forAttempt attempt: Int) -> TimeInterval {
        guard attempt >= 0 else { return ladder[0] }
        if attempt < ladder.count { return ladder[attempt] }
        return ladder[ladder.count - 1]
    }
}

// MARK: - 客户端

/// 通用 WebDAV 的最小客户端：PUT、PROPFIND、MKCOL、GET、MOVE、DELETE。
///
/// 坚果云、Nextcloud、群晖等支持 WebDAV 的网盘都用同一套请求；
/// 服务器地址和目录都由设置提供，不写死某一家。
public final class WebDAVClient {
    public let serverURL: URL
    public let directory: String
    public let directoryURL: URL
    public let credentials: WebDAVCredentials
    private let session: URLSession
    /// 目录建过一次就够；设置改了会换新客户端。
    private var collectionsReady = false

    public init(
        serverURL: URL = URL(string: "https://dav.jianguoyun.com/dav/")!,
        directory: String,
        credentials: WebDAVCredentials,
        session: URLSession = .shared
    ) {
        self.serverURL = serverURL
        self.directory = directory
        self.credentials = credentials
        self.session = session

        var url = serverURL
        for component in Self.components(of: directory) {
            url.appendPathComponent(component)
        }
        self.directoryURL = url
    }

    /// 目录名可能写成 `每日清单` 或 `备份/每日清单`；过滤掉空段和 `..`。
    private static func components(of path: String) -> [String] {
        path.split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    public func url(for path: String) -> URL {
        guard !path.isEmpty else { return directoryURL }
        var url = directoryURL
        for component in Self.components(of: path) {
            url.appendPathComponent(component)
        }
        return url
    }

    /// 把配置里的目录和同步用到的子目录建出来。
    ///
    /// 这一步不能省：目录不存在时 PUT 会返回 409（父目录没有），
    /// 以前把 MKCOL 的错误吞掉了，界面上就只看到「网盘返回了 409」。
    public func ensureCollections(force: Bool = false) async throws {
        guard force || !collectionsReady else { return }

        var url = serverURL
        for component in Self.components(of: directory) {
            url.appendPathComponent(component)
            try await mkcol(absolute: url)
        }
        for sub in ["days", "projects", "inbox", "inbox/done", "inbox/rejected"] {
            try await mkcol(sub)
        }
        collectionsReady = true
    }

    public func listNames() async throws -> [String] {
        let entries: [WebDAVEntry]
        do { entries = try await propfind("lists") }
        catch WebDAVError.notFound { return [] }
        let prefix = url(for: "lists").path
        let names = entries.compactMap { entry -> String? in
            guard entry.isCollection else { return nil }
            let path = entry.path.hasPrefix("/") ? entry.path : (URL(string: entry.path)?.path ?? "")
            let parent = (path as NSString).deletingLastPathComponent
            guard parent == prefix, WebDAVSettings.validListName(entry.name) else { return nil }
            return entry.name
        }
        return Set(names).sorted()
    }

    func readState() async throws -> (Data, String?)? {
        var request = URLRequest(url: url(for: "state.json"), cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await responseData(request)
            return (data, response.value(forHTTPHeaderField: "ETag"))
        } catch WebDAVError.notFound { return nil }
    }

    func writeState(_ data: Data, condition: String) async throws {
        let path = LocalExporter.statePath
        // 坚果云忽略 If-None-Match: *，首写用禁止覆盖的 MOVE。
        if condition == "*", serverURL.host == "dav.jianguoyun.com" {
            let staging = "initial-\(UUID().uuidString).json"
            try await put(data, to: staging, contentType: "application/json")
            do { try await move(from: staging, to: path, overwrite: false) }
            catch {
                try? await delete(staging)
                if error as? WebDAVError == .conflict { throw WebDAVError.unexpectedStatus(412) }
                throw error
            }
        } else {
            try await put(data, to: path, contentType: "application/json", condition: condition)
        }
    }

    /// 上传/覆盖一个文件。
    public func put(_ data: Data, to path: String, contentType: String = "text/plain; charset=utf-8", condition: String? = nil) async throws {
        var request = URLRequest(url: url(for: path))
        request.httpMethod = "PUT"
        if let condition {
            request.setValue(condition, forHTTPHeaderField: condition == "*" ? "If-None-Match" : "If-Match")
        }
        request.httpBody = data
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        _ = try await send(request)
    }

    /// 下载一个文件。
    public func get(_ path: String) async throws -> Data {
        var request = URLRequest(url: url(for: path))
        request.httpMethod = "GET"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        return try await send(request)
    }

    /// 服务端挪文件（inbox 归档用）。
    public func move(from source: String, to destination: String, overwrite: Bool = true) async throws {
        var request = URLRequest(url: url(for: source))
        request.httpMethod = "MOVE"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue(url(for: destination).absoluteString, forHTTPHeaderField: "Destination")
        request.setValue(overwrite ? "T" : "F", forHTTPHeaderField: "Overwrite")
        _ = try await send(request)
    }

    /// 列目录（深度 1）。
    public func propfind(_ path: String, depth: String = "1") async throws -> [WebDAVEntry] {
        var request = URLRequest(url: url(for: path))
        request.httpMethod = "PROPFIND"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue(depth, forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:resourcetype/>
            <D:getcontentlength/>
            <D:getlastmodified/>
          </D:prop>
        </D:propfind>
        """.utf8)
        let data = try await send(request)
        return try WebDAVMultistatus.parse(data)
    }

    public func mkcol(_ path: String) async throws {
        try await mkcol(absolute: url(for: path))
    }

    private func mkcol(absolute url: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "MKCOL"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        do {
            _ = try await send(request)
        } catch WebDAVError.unexpectedStatus(405) {
            // 已经存在，不算错。
        }
    }

    public func delete(_ path: String) async throws {
        var request = URLRequest(url: url(for: path))
        request.httpMethod = "DELETE"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        do {
            _ = try await send(request)
        } catch WebDAVError.notFound {
            // 没了就是想要的结果。
        }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try await responseData(request).0
    }

    private func responseData(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .notConnectedToInternet || error.code == .networkConnectionLost || error.code == .timedOut {
                throw WebDAVError.offline
            }
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVError.badPayload("不是 HTTP 响应")
        }
        switch http.statusCode {
        case 200..<300:
            return (data, http)
        case 401, 403:
            throw WebDAVError.unauthorized
        case 404:
            throw WebDAVError.notFound
        case 405:
            throw WebDAVError.unexpectedStatus(405)
        case 409:
            throw WebDAVError.conflict
        case 429, 503:
            throw WebDAVError.rateLimited
        default:
            throw WebDAVError.unexpectedStatus(http.statusCode)
        }
    }
}

// MARK: - multistatus 解析

/// 解析 PROPFIND 的 `multistatus`。坚果云返回带命名空间的 XML。
public enum WebDAVMultistatus {
    public static func parse(_ data: Data) throws -> [WebDAVEntry] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw WebDAVError.badPayload(parser.parserError?.localizedDescription ?? "XML 解析失败")
        }
        return delegate.entries
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        private(set) var entries: [WebDAVEntry] = []
        private var currentHref: String?
        private var currentIsCollection = false
        private var currentLength: Int?
        private var currentModified: Date?
        private var buffer = ""

        private let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            return formatter
        }()

        /// 带命名空间前缀时 elementName 是 `D:href` 这样，取最后一段比。
        private func localName(_ name: String) -> String {
            name.split(separator: ":").last.map(String.init) ?? name
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            buffer = ""
            switch localName(elementName) {
            case "response":
                currentHref = nil
                currentIsCollection = false
                currentLength = nil
                currentModified = nil
            case "collection":
                currentIsCollection = true
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            buffer += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            switch localName(elementName) {
            case "href":
                currentHref = text
            case "getcontentlength":
                currentLength = Int(text)
            case "getlastmodified":
                currentModified = dateFormatter.date(from: text)
            case "response":
                if let href = currentHref {
                    entries.append(
                        WebDAVEntry(
                            path: href.removingPercentEncoding ?? href,
                            isCollection: currentIsCollection,
                            contentLength: currentLength,
                            modifiedAt: currentModified
                        )
                    )
                }
            default:
                break
            }
            buffer = ""
        }
    }
}
