import Foundation
import SwiftUI

/// 真正的入口：先确认只有这一份在跑，再交给 SwiftUI。
@main
enum DailyTaskLauncher {
    static func main() {
        PhosphorFont.registerIfNeeded()
        guard SingleInstanceGuard.ensureSingleInstance() else {
            FileHandle.standardError.write(
                Data("每日清单已经在运行；这一份退出，并把已开的清单窗口叫出来。\n".utf8)
            )
            exit(0)
        }
        DailyTaskApp.main()
    }
}
