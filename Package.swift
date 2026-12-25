// swift-tools-version:5.9
import Foundation
import PackageDescription

// 每日清单：Swift Package。
// 工程用 SwiftPM 组织：
// - DailyTaskKit：共享库（模型、存储、顺延、快照、文本协议、WebDAV），不依赖 SwiftUI，可单测。
// - DailyTask：菜单栏 App。由 scripts/build-app.sh 组装成 .app 包。
// - DailyTaskWidget：桌面小组件扩展（WidgetKit），由 scripts/build-widget.sh 组装成 .appex。
//   AppIntents 的 @Parameter 宏在装有 Xcode 的 Mac 上才有；没有 Xcode 时跳过这个 target，
//   菜单栏 App 和单测照常能构建。

let appIntentsMacros = "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libAppIntentsMacros.dylib"
var targets: [Target] = [
    .target(name: "DailyTaskKit", path: "Sources/DailyTaskKit"),
    .executableTarget(
        name: "DailyTask",
        dependencies: ["DailyTaskKit"],
        path: "Sources/DailyTask"
    ),
    // 用自带校验程序跑单元检查：
    //   swift run DailyTaskChecks
    .executableTarget(
        name: "DailyTaskChecks",
        dependencies: ["DailyTaskKit"],
        path: "Sources/DailyTaskChecks"
    ),
    // 给 AI 客户端用的 MCP 服务（stdio + JSON-RPC），打包进 App。
    .executableTarget(
        name: "DailyTaskMCP",
        dependencies: ["DailyTaskKit"],
        path: "Sources/DailyTaskMCP"
    ),
]

if FileManager.default.fileExists(atPath: appIntentsMacros) {
    targets.append(
        .executableTarget(
            name: "DailyTaskWidget",
            dependencies: ["DailyTaskKit"],
            path: "Sources/DailyTaskWidget",
            swiftSettings: [.unsafeFlags(["-load-plugin-library", appIntentsMacros])],
            // 扩展的入口是 Foundation 的 NSExtensionMain，不是命令行程序的 main。
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        )
    )
}

let package = Package(
    name: "DailyTask",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DailyTaskKit", targets: ["DailyTaskKit"]),
        .executable(name: "DailyTask", targets: ["DailyTask"]),
    ],
    targets: targets
)
