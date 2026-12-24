import Foundation
import DailyTaskKit

/// 新的一天开始时间：精确到分钟、到点弹安排的判断、换版本后强制重新安排。
enum TimingChecks {
    private static let root = URL(fileURLWithPath: "/tmp/dailytask-checks-timing")

    static func run() throws {
        try minuteBoundary()
        try settingsRoundTrip()
        try launchReset()
        try autoPromptGate()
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
        let legacy = try JSONCoding.decode(AppSettings.self, from: Data(#"{"dayBoundaryHour":4}"#.utf8))
        expectEqual(legacy.dayBoundaryHour, 4)
        expectEqual(legacy.dayBoundaryMinute, 0, "旧设置没有分钟，按 0 分")
        expectNil(legacy.lastAutoPromptDay, "旧设置没有记录自动弹窗")
        expectNil(legacy.lastLaunchedVersion, "旧设置没有记录启动版本")

        let custom = AppSettings(
            dayBoundaryHour: 8,
            dayBoundaryMinute: 30,
            lastPlanDay: "2026-12-02",
            lastAutoPromptDay: "2026-12-02",
            lastLaunchedVersion: "0.8.1"
        )
        let decoded = try JSONCoding.decode(AppSettings.self, from: try JSONCoding.encode(custom))
        expectEqual(decoded, custom, "开始时间到分钟、版本记录都要能存下来")
        expectEqual(custom.dayBoundaryTimeText, "08:30")
    }

    private static func launchReset() {
        var settings = AppSettings(
            lastPlanDay: "2026-12-02",
            lastAutoPromptDay: "2026-12-02",
            lastLaunchedVersion: "0.8.1"
        )
        expect(settings.markLaunched(version: "0.9.0"), "换版本要触发一次")
        expectNil(settings.lastPlanDay, "换版本后今天重新安排")
        expectNil(settings.lastAutoPromptDay, "换版本后允许自动弹一次")
        expectEqual(settings.lastLaunchedVersion, "0.9.0")

        settings.lastPlanDay = "2026-12-02"
        settings.lastAutoPromptDay = "2026-12-02"
        expectFalse(settings.markLaunched(version: "0.9.0"), "同一个版本重启不再强制")
        expectEqual(settings.lastPlanDay, "2026-12-02", "同版本重启不打乱已经进入的今天")
    }

    private static func autoPromptGate() {
        var settings = AppSettings()
        let today = Fixtures.day("2026-12-02")
        let tomorrow = Fixtures.day("2026-12-03")
        expect(settings.shouldAutoPrompt(on: today), "今天还没安排，应该弹")
        settings.markAutoPrompt(on: today)
        expectFalse(settings.shouldAutoPrompt(on: today), "同一天只弹一次")
        expect(settings.shouldAutoPrompt(on: tomorrow), "新的一天又能弹")

        settings.lastPlanDay = tomorrow.rawValue
        expectFalse(settings.shouldAutoPrompt(on: tomorrow), "已经进入今天就不再弹")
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
        _ = try require(early.addTask(text: "八点半前记的"))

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
