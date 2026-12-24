import Foundation

/// 单元校验入口：`swift run DailyTaskChecks`
///
/// 本机只有 Command Line Tools（没有 Xcode、没有 XCTest），所以自己跑断言。
/// 全部通过退出码 0；有失败退出码 1，并把失败位置打印出来。
let groups: [(String, () throws -> Void)] = [
    ("日期边界", DayKeyChecks.run),
    ("跨天与快照", RolloverChecks.run),
    ("每天先安排与总清单", PlanChecks.run),
    ("开始时间与安排弹窗", TimingChecks.run),
    ("回看分组与排序", HistoryChecks.run),
    ("存储与读写", StoreChecks.run),
    ("一行文字解析", ParserChecks.run),
    ("晚间提醒文案", ReminderChecks.run),
    ("给 agent 的文本", MarkdownChecks.run),
    ("inbox 投递", InboxChecks.run),
    ("坚果云 WebDAV 请求", WebDAVChecks.run),
    ("导出给 agent 的文件", ExportChecks.run),
    ("一次同步（本地桩）", SyncChecks.run),
    ("钥匙串存密码", KeychainChecks.run),
]

let started = Date()
for (name, body) in groups {
    runGroup(name, body)
}
let elapsed = Date().timeIntervalSince(started)

print("")
print("———— 每日清单 · 单元校验 ————")
if Checks.failures.isEmpty {
    print("通过 \(Checks.passed) 项断言，0 失败。")
    print(String(format: "用时 %.2fs", elapsed))
    exit(0)
} else {
    print("通过 \(Checks.passed) 项断言，失败 \(Checks.failures.count) 项：")
    for failure in Checks.failures {
        print("  ✗ \(failure)")
    }
    exit(1)
}
