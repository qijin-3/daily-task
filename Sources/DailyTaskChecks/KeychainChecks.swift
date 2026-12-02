import Foundation
import DailyTaskKit

enum KeychainChecks {
    static func run() throws {
        // 用临时 service 名，跑完删掉，不碰真实条目。
        let store = KeychainStore(service: "com.jin.dailytask.checks.\(UUID().uuidString)")
        let account = "checks@example.com"
        defer { store.deletePassword(account: account) }

        expectNil(store.password(account: account), "一开始没有密码")

        try store.setPassword("app-password-1", account: account)
        expectEqual(store.password(account: account), "app-password-1", "存进去要能读回来")

        // 再存一次是覆盖，不是重复添加。
        try store.setPassword("app-password-2", account: account)
        expectEqual(store.password(account: account), "app-password-2", "覆盖旧密码")

        store.deletePassword(account: account)
        expectNil(store.password(account: account), "删掉后读不到")

        // 空账号不该去碰钥匙串。
        expectNil(store.password(account: ""), "空账号返回 nil")
    }
}
