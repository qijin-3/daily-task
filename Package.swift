// swift-tools-version:5.9
import PackageDescription

// 每日清单：Swift Package。
// 本机只有 Command Line Tools，没有 Xcode，所以工程先用 SwiftPM 组织：
// - DailyTaskKit：共享库（模型、存储、顺延、快照、文本协议、WebDAV），不依赖 SwiftUI，可单测。
// - DailyTask：菜单栏 App。由 scripts/build-app.sh 组装成 .app 包。
// 装好 Xcode 后再把这两个 target 接进 Xcode 工程（见 ARCHITECTURE.md「工程与构建」）。
let package = Package(
    name: "DailyTask",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DailyTaskKit", targets: ["DailyTaskKit"]),
        .executable(name: "DailyTask", targets: ["DailyTask"]),
    ],
    targets: [
        .target(name: "DailyTaskKit", path: "Sources/DailyTaskKit"),
        .executableTarget(
            name: "DailyTask",
            dependencies: ["DailyTaskKit"],
            path: "Sources/DailyTask"
        ),
        // 本机只有 Command Line Tools，没有 XCTest，所以用自带校验程序跑单元测试：
        //   swift run DailyTaskChecks
        // 装好 Xcode 后可以换成 swift test（见 docs/TESTING.md）。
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
)
