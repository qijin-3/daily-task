import Foundation
import AppKit

/// 版本检测：启动后问一次 GitHub 最新 release，比当前版本新就在设置里提示。
///
/// 仓库是公开的，不需要 token。断网、限流、没有 release 都静默跳过。
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var latestVersion: String?
    @Published private(set) var releaseURL: URL?

    let currentVersion: String = {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }()

    private var checked = false

    func check() {
        guard !checked else { return }
        checked = true
        guard ProcessInfo.processInfo.environment["DAILYTASK_NO_UPDATE_CHECK"] != "1" else { return }
        guard let url = URL(string: "https://api.github.com/repos/qijin-3/daily-task/releases/latest") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = object["tag_name"] as? String
            else { return }
            let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let html = (object["html_url"] as? String).flatMap(URL.init)
            DispatchQueue.main.async {
                guard Self.isNewer(latest, than: self.currentVersion) else { return }
                self.latestVersion = latest
                self.releaseURL = html
            }
        }.resume()
    }

    /// 只比数字段：0.2.0 < 0.10.0。
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let left = index < a.count ? a[index] : 0
            let right = index < b.count ? b[index] : 0
            if left != right { return left > right }
        }
        return false
    }
}
