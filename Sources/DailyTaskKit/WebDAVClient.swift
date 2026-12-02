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

/// 失败原因要说人话，界面上直接显示（TESTING「坚果云密码错：显示明确的失败原因，不无限重试」）。
public enum WebDAVError: LocalizedError, Equatable {
    case notConfigured
    case unauthorized
    case notFound
    case rateLimited
    case offline
    case unexpectedStatus(Int)
    case badPayload(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "还没填坚果云账号"
        case .unauthorized:
            return "坚果云的账号或应用密码不对"
        case .notFound:
            return "坚果云上找不到这个目录"
        case .rateLimited:
            return "坚果云暂时限流，过一会儿再试"
        case .offline:
            return "现在没联网，等联网后自动补传"
        case .unexpectedStatus(let code):
            return "坚果云返回了 \(code)"
        case .badPayload(let detail):
            return "坚果云返回的内容看不懂：\(detail)"
        }
    }

    /// 值不值得再试。
    public var isRetryable: Bool {
        switch self {
        case .offline, .rateLimited, .unexpectedStatus:
            return true
        case .notConfigured, .unauthorized, .notFound, .badPayload:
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

/// 坚果云 WebDAV 的最小客户端：PUT、PROPFIND、MKCOL、DELETE。
///
/// 只做同步要用的四个动作，不做通用 WebDAV 库。
public final class WebDAVClient {
    public let directoryURL: URL
    public let credentials: WebDAVCredentials
    private let session: URLSession

    public init(
        serverURL: URL = URL(string: "https://dav.jianguoyun.com/dav/")!,
        directory: String,
        credentials: WebDAVCredentials,
        session: URLSession = .shared
    ) {
        var url = serverURL
        for component in directory.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        self.directoryURL = url
        self.credentials = credentials
        self.session = session
    }

    public func url(for path: String) -> URL {
        guard !path.isEmpty else { return directoryURL }
        var url = directoryURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        return url
    }

    /// 上传/覆盖一个文件。
    public func put(_ data: Data, to path: String, contentType: String = "text/plain; charset=utf-8") async throws {
        var request = URLRequest(url: url(for: path))
        request.httpMethod = "PUT"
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
    public func move(from source: String, to destination: String) async throws {
        var request = URLRequest(url: url(for: source))
        request.httpMethod = "MOVE"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue(url(for: destination).absoluteString, forHTTPHeaderField: "Destination")
        request.setValue("T", forHTTPHeaderField: "Overwrite")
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
        var request = URLRequest(url: url(for: path))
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
            return data
        case 401, 403:
            throw WebDAVError.unauthorized
        case 404:
            throw WebDAVError.notFound
        case 405:
            throw WebDAVError.unexpectedStatus(405)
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
