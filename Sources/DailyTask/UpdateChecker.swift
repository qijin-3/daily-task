import Foundation
import AppKit

/// 版本检测：启动后问一次 GitHub 最新 release，比当前版本新就在设置里提示。
///
/// 仓库是公开的，不需要 token。断网、限流、没有 release 都静默跳过。
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    enum CheckState: Equatable {
        case idle
        case checking
        case upToDate
        case failed
    }

    enum InstallState: Equatable {
        case idle
        case downloading
        case installing
        case failed(String)
    }

    @Published private(set) var latestVersion: String?
    @Published private(set) var releaseURL: URL?
    @Published private(set) var state: CheckState = .idle
    @Published private(set) var installState: InstallState = .idle
    private var zipURL: URL?

    let currentVersion: String = {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }()

    private var checked = false

    func check(force: Bool = false) {
        if !force && checked { return }
        checked = true
        guard ProcessInfo.processInfo.environment["DAILYTASK_NO_UPDATE_CHECK"] != "1" else { return }
        guard let url = URL(string: "https://api.github.com/repos/qijin-3/daily-task/releases/latest") else {
            state = .failed
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        state = .checking

        URLSession.shared.dataTask(with: request) { data, _, _ in
            DispatchQueue.main.async {
                guard let data,
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = object["tag_name"] as? String
                else {
                    self.state = .failed
                    return
                }
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let html = (object["html_url"] as? String).flatMap(URL.init)
                let assets = object["assets"] as? [[String: Any]] ?? []
                let zip = assets.first { asset in
                    (asset["name"] as? String)?.hasSuffix(".zip") == true
                }.flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init) }
                if Self.isNewer(latest, than: self.currentVersion) {
                    self.latestVersion = latest
                    self.releaseURL = html
                    self.zipURL = zip
                    self.state = .idle
                } else {
                    self.latestVersion = nil
                    self.releaseURL = nil
                    self.state = .upToDate
                }
            }
        }.resume()
    }

    /// 下载新版本、替换 App、自动重开；不用再手动下载安装包。
    func installLatest() {
        guard let zipURL else {
            installState = .failed("这个版本没有可下载的 zip")
            return
        }
        guard installState != .downloading, installState != .installing else { return }
        installState = .downloading

        URLSession.shared.downloadTask(with: zipURL) { [weak self] temp, response, error in
            guard let self else { return }
            guard let temp, error == nil else {
                DispatchQueue.main.async { self.installState = .failed(error?.localizedDescription ?? "下载失败") }
                return
            }
            DispatchQueue.main.async { self.installState = .installing }
            self.unpackAndReplace(zip: temp)
        }.resume()
    }

    private func unpackAndReplace(zip: URL) {
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("zenday-update-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let zipCopy = work.appendingPathComponent("update.zip")
        try? FileManager.default.removeItem(at: zipCopy)
        do {
            try FileManager.default.copyItem(at: zip, to: zipCopy)
        } catch {
            installState = .failed("下载的文件存不下来")
            return
        }

        let unpack = Process()
        unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unpack.arguments = ["-x", "-k", zipCopy.path, work.path]
        do {
            try unpack.run()
            unpack.waitUntilExit()
        } catch {
            installState = .failed("解压失败")
            return
        }

        guard let newApp = (try? FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil))?
            .first(where: { $0.pathExtension == "app" })
        else {
            installState = .failed("压缩包里没有 App")
            return
        }

        let current = Bundle.main.bundlePath
        let pid = ProcessInfo.processInfo.processIdentifier
        let quote = { (path: String) -> String in
            "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf \(quote(current))
        cp -R \(quote(newApp.path)) \(quote(current))
        xattr -dr com.apple.quarantine \(quote(current)) 2>/dev/null || true
        rm -rf \(quote(work.path))
        open \(quote(current))
        """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script]
        do {
            try helper.run()
        } catch {
            installState = .failed("启动更新脚本失败")
            return
        }
        NSApp.terminate(nil)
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
