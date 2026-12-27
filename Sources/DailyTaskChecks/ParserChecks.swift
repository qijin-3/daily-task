import Foundation
import DailyTaskKit

enum ParserChecks {
    static func run() throws {
        try watchingGroup()
        try projectToken()
        try todayCommand()
        let plain = try require(TaskTextParser.parse(line: "买牛奶"))
        expectEqual(plain.title, "买牛奶")
        expectEqual(plain.group, .normal, "没选重要性就归正常")
        expectNil(plain.projectName, "没写 # 就没有项目")

        let important = try require(TaskTextParser.parse(line: "- [重要] 周五前交报销 #日常"))
        expectEqual(important.group, .important)
        expectEqual(important.title, "周五前交报销", "项目名要从标题里拿掉")
        expectEqual(important.projectName, "日常")

        let checkbox = try require(TaskTextParser.parse(line: "- [ ] 回复王工的邮件"))
        expectEqual(checkbox.title, "回复王工的邮件")

        let numbered = try require(TaskTextParser.parse(line: "1. 整理桌面"))
        expectEqual(numbered.title, "整理桌面")

        let fullWidth = try require(TaskTextParser.parse(line: "【重要】确认场地"))
        expectEqual(fullWidth.group, .important)
        expectEqual(fullWidth.title, "确认场地")

        let defaultGroup = try require(TaskTextParser.parse(line: "写周报", defaultGroup: .important))
        expectEqual(defaultGroup.group, .important, "没写 [重要] 时用外面选的分组")

        // 看不懂的行要能识别出来，交给 rejected/。
        expectNil(TaskTextParser.parse(line: ""), "空行不是任务")
        expectNil(TaskTextParser.parse(line: "   "), "空白行不是任务")
        expectNil(TaskTextParser.parse(line: "# 2026-12-01 周一 · 完成 3/8"), "标题行不是任务")
        expectNil(TaskTextParser.parse(line: "---"), "分隔线不是任务")
        expectNil(TaskTextParser.parse(line: "- [ ]"), "只有勾选框不是任务")
        expectNil(TaskTextParser.parse(line: "- #日常"), "只有项目名不是任务")

        let idPattern = try NSRegularExpression(pattern: "^t_[0-9]{8}_[0-9a-f]{4}$")
        let id = TaskID.make(on: Fixtures.day("2026-12-01"))
        expect(idPattern.firstMatch(in: id, range: NSRange(location: 0, length: id.utf16.count)) != nil, "编号格式应为 t_20261201_7f3a，实际 \(id)")
    }

    private static func watchingGroup() throws {
        let watched = try require(TaskTextParser.parse(line: "[关注] 学 Swift"))
        expectEqual(watched.group, .watching, "[关注] 归关注")
        expectEqual(watched.title, "学 Swift")

        let fullWidth = try require(TaskTextParser.parse(line: "【关注】看看新框架"))
        expectEqual(fullWidth.group, .watching)

        expectEqual(TaskGroup.normal.next, .important, "默认正常，点一下变重点")
        expectEqual(TaskGroup.important.next, .watching)
        expectEqual(TaskGroup.watching.next, .normal, "关注之后绕回正常")

        let legacy = try JSONCoding.decode(TaskGroup.self, from: Data("\"other\"".utf8))
        expectEqual(legacy, .normal, "旧数据 other 按正常读")
    }

    private static func projectToken() throws {
        let m = try require(ProjectToken.trailing(in: "买牛奶 #日常"))
        expectEqual(m.base, "买牛奶")
        expectEqual(m.query, "日常")
        expectNil(ProjectToken.trailing(in: "买牛奶"), "没有 # 就没有项目")
        expectNil(ProjectToken.trailing(in: "提醒 # 明天"), "中间带空格的不算项目")
        let empty = try require(ProjectToken.trailing(in: "#"))
        expectEqual(empty.query, "", "# 后面为空时用来列全部项目")
        let only = try require(ProjectToken.trailing(in: "#日常"))
        expectEqual(only.base, "")
    }

    private static func todayCommand() throws {
        let leading = try require(TaskTextParser.parse(line: "@today 买菜"))
        expectEqual(leading.title, "买菜", "@today 不能留在标题里")
        expect(leading.focusToday, "输入 @today 要标记进今天")

        let trailing = try require(TaskTextParser.parse(line: "交报销单 @today"))
        expectEqual(trailing.title, "交报销单")
        expect(trailing.focusToday, "末尾的 @today 也要认")

        let attached = try require(TaskTextParser.parse(line: "买菜@today"))
        expectEqual(attached.title, "买菜", "中文后面紧跟 @today 也能当命令")
        expect(attached.focusToday, "紧跟中文的 @today 也要认")

        let upperAndFullWidth = try require(TaskTextParser.parse(line: "＠TODAY 写周报"))
        expectEqual(upperAndFullWidth.title, "写周报", "大小写和全角 @ 都认")
        expect(upperAndFullWidth.focusToday, "全角和大写 @today 也要认")

        let withGroupAndProject = try require(TaskTextParser.parse(line: "@today [重要] 买菜 @today #日常"))
        expectEqual(withGroupAndProject.title, "买菜")
        expectEqual(withGroupAndProject.group, .important)
        expectEqual(withGroupAndProject.projectName, "日常")
        expect(withGroupAndProject.focusToday, "分组和项目一起写时 @today 也要认")

        let middle = try require(TaskTextParser.parse(line: "整理 @today 桌面"))
        expectEqual(middle.title, "整理 桌面", "命令在中间也能拿掉")
        expect(middle.focusToday, "中间的 @today 也要认")

        expectNil(TaskTextParser.parse(line: "@today"), "只有命令没有标题不算任务")
        expectNil(TaskTextParser.parse(line: "- [ ] @today"), "只有勾选框和命令不算任务")
        expectNil(TaskTextParser.parse(line: "@today ---"), "只有命令和分隔线不算任务")

        let email = try require(TaskTextParser.parse(line: "发邮件给 name@today.com"))
        expectEqual(email.title, "发邮件给 name@today.com", "邮箱地址不算命令")
        expectFalse(email.focusToday, "邮箱地址不触发进今天")

        expect(TaskTextParser.containsTodayCommand(in: "买菜 @today"), "containsTodayCommand 要认 @today")
        expectFalse(TaskTextParser.containsTodayCommand(in: "买菜 @todayx"), "命令后面的字母要算同一个词")
        expectEqual(TaskTextParser.strippingTodayCommand(in: "@today 买菜 #日常"), "买菜 #日常")
        expectEqual(TaskTextParser.strippingTodayCommand(in: "买菜 @today"), "买菜")
        expectEqual(TaskTextParser.strippingTodayCommand(in: "买菜"), "买菜")
    }
}
