import Foundation
import DailyTaskKit

/// 新的一天开始时间：精确到分钟、换版本后强制重新安排。到点只换日，不再自动弹安排。
enum TimingChecks {
    private static let root = URL(fileURLWithPath: "/tmp/dailytask-checks-timing")

    static func run() throws {
        try minuteBoundary()
        try settingsRoundTrip()
        try launchReset()
        try legacyAutoPromptKeyIgnored()
        try storeUsesMinuteBoundary()
    }

    private static func minuteBoundary() {
        let before = Fixtures.date("2026-12-02", hour: 8, minute: 29)
        let onTime = Fixtures.date("2026-12-02", hour: 8, minute: 30)
        expectEqual(
            DayKey.today(now: before, boundaryHour: 8, boundaryMinute: 30),
            Fixtures.day("2026-12-01"),
            "8:29 还是前一天"
        )
        expectEqual(
            DayKey.today(now: onTime, boundaryHour: 8, boundaryMinute: 30),
            Fixtures.day("2026-12-02"),
            "8:30 起算新的一天"
        )
        expectEqual(
            DayKey.today(now: Fixtures.date("2026-12-02", hour: 0, minute: 0), boundaryHour: 0),
            Fixtures.day("2026-12-02"),
            "0:00 边界不退回前一天"
        )
        expectEqual(
            DayKey.today(
                now: Fixtures.date("2026-12-02", hour: 23, minute: 58),
                boundaryHour: 23,
                boundaryMinute: 59
            ),
            Fixtures.day("2026-12-01")
        )
        expectEqual(
            DayKey.today(
                now: Fixtures.date("2026-12-02", hour: 23, minute: 59),
                boundaryHour: 23,
                boundaryMinute: 59
            ),
            Fixtures.day("2026-12-02")
        )
    }

    private static func settingsRoundTrip() throws {
        let legacy = try JSONCoding.decode(
            AppSettings.self,
            from: Data(#"{"dayBoundaryHour":4,"lastAutoPromptDay":"2026-12-02"}"#.utf8)
        )
        expectEqual(legacy.dayBoundaryHour, 4)
        expectEqual(legacy.dayBoundaryMinute, 0, "旧设置没有分钟，按 0 分")
        expectNil(legacy.lastPlanDay, "旧设置没安排过今天")
        expectNil(legacy.lastLaunchedVersion, "旧设置没有记录启动版本")

        let custom = AppSettings(
            dayBoundaryHour: 8,
            dayBoundaryMinute: 30,
            lastPlanDay: "2026-12-02",
            lastLaunchedVersion: "0.8.1"
        )
        let decoded = try JSONCoding.decode(AppSettings.self, from: try JSONCoding.encode(custom))
        expectEqual(decoded, custom, "开始时间到分钟、版本记录都要能存下来")
        expectEqual(custom.dayBoundaryTimeText, "08:30")
    }

    private static func launchReset() {
        var settings = AppSettings(
            lastPlanDay: "2026-12-02",
            lastLaunchedVersion: "0.8.1"
        )
        expect(settings.markLaunched(version: "0.9.1"), "换版本要触发一次")
        expectNil(settings.lastPlanDay, "换版本后今天重新安排")
        expectEqual(settings.lastLaunchedVersion, "0.9.1")

        settings.lastPlanDay = "2026-12-02"
        expectFalse(settings.markLaunched(version: "0.9.1"), "同一个版本重启不再强制")
        expectEqual(settings.lastPlanDay, "2026-12-02", "同版本重启不打乱已经进入的今天")
    }

    private static func legacyAutoPromptKeyIgnored() throws {
        var settings = AppSettings(lastPlanDay: "2026-12-02")
        settings.dayBoundaryHour = 8
        let encoded = String(decoding: try JSONCoding.encode(settings), as: UTF8.self)
        expectFalse(encoded.contains("lastAutoPromptDay"), "到点自动弹窗已去掉，不再保存这个标记")

        // 旧 settings.json 里还留着这个键时照常读，不报错。
        let legacy = try JSONCoding.decode(
            AppSettings.self,
            from: Data(#"{"lastAutoPromptDay":"2026-12-02","lastPlanDay":"2026-12-02"}"#.utf8)
        )
        expectEqual(legacy.lastPlanDay, "2026-12-02", "旧文件照常读，已进入今天的标记保留")
    }

    private static func storeUsesMinuteBoundary() throws {
        let storage = MemoryStorage()
        let paths = StorePaths(root: root)
        let settings = AppSettings(dayBoundaryHour: 8, dayBoundaryMinute: 30)
        try storage.write(try JSONCoding.encode(settings), to: paths.settingsURL)

        let early = TaskStore(
            paths: paths,
            storage: storage,
            now: { Fixtures.date("2026-12-02", hour: 8, minute: 29) }
        )
        expectEqual(early.today, Fixtures.day("2026-12-01"), "8:29 算前一天")
        _ = try require(early.addPlannedTask(text: "八点半前记的", on: Fixtures.day("2026-12-01")))

        let onTime = TaskStore(
            paths: paths,
            storage: storage,
            now: { Fixtures.date("2026-12-02", hour: 8, minute: 30) }
        )
        expectEqual(onTime.today, Fixtures.day("2026-12-02"), "8:30 算新的一天")
        expectEqual(onTime.tasks(on: Fixtures.day("2026-12-01")).map(\.title), ["八点半前记的"])
        expect(onTime.tasks(on: Fixtures.day("2026-12-02")).isEmpty, "新的一天不会自动带旧任务")
    }
}
