# 今日清单（ZenDay）：项目执行入口

macOS 菜单栏 + 桌面小组件的每日任务工具。数据存纯文本，同步到 WebDAV 网盘（默认坚果云），供本机 App 和另一台机器上的 agent 共同读写。

## 开始条件

动手前先读覆盖本轮范围的 `PRD.html`（同目录）。PRD 缺失或核心验收不清时，先把需求补进 PRD；已有明确内容直接引用，不重复编写。

架构与数据格式以 `ARCHITECTURE.md` 为准。要偏离已定架构（数据格式、同步策略、agent 协议）时，先在对话里说清楚并更新该文档，不要悄悄改。

## 按任务读取

- 实现、修复、验证、交付：读 `docs/TESTING.md`（本项目测试门槛就在这一份，另有 AGENTS 的执行约定）。
- 界面、交互、文案、动效、Visual 审查：读 `docs/FRONTEND.md`；视觉参数以 `design.md` 为准（小组件也用其中的颜色与状态规范）。
- 数据、同步、agent 文件协议：读 `ARCHITECTURE.md` 对应章节，别凭印象猜字段名。

## PRD 与阅读偏好

本项目用户有 ADHD，持续遵守：结论先行、短句子、一条一行、少术语、不用英文缩写堆砌。PRD 用 Basecoat 阅读外壳，保持安静简洁；原型风格独立，在 PRD 里用 iframe 隔离。

维护文档时不要把首版范围、关键验收、待决问题塞进折叠区深处；默认展开的部分要能独立看懂。

## 项目事实

- 本地目录：`/Users/mac_jin/Documents/Side Project/Daily-Task`。
- 平台：macOS，原生 SwiftUI。三个模块/可执行 target：菜单栏 App、WidgetKit 桌面小组件、共享库。
- 数据归属：本机 `~/Library/Application Support/DailyTask/` 为唯一真源；WebDAV 网盘是镜像与 agent 交换区。桌面小组件通过沙盒的 home-relative 例外直接读写同一个目录，不用 App Group。
- 不面向 App Store，自签名分发，只给用户自己用。
- 本机已装 Xcode（`/Applications/Xcode.app`），但许可协议还没同意，默认 `swift` 会退出；脚本自动退回 Command Line Tools 的 Swift（`scripts/env.sh`）。工程用 Swift Package 组织（见 `ARCHITECTURE.md`「工程与构建」），没有 `.xcodeproj`；小组件 target 已实现，构建时从 Xcode 目录加载 AppIntents 宏插件。

## 首版范围与开发计划

范围共 7 项，全部见 `PRD.html` 的「本次做什么」；验收 R1–R49 在「验收」和后面的补充表里（最新修正见「@today 快捷命令与安排窗口昨日增强（2026-12-27）」）。开发按下面 4 个切片推进：

| 切片 | 做什么 | 完成条件 |
|---|---|---|
| 1 | 共享库 + 本地数据 + 跨天快照 + 每天先安排 + 清单界面 + 隐藏已完成 | R1–R3、R7、R13、R16、R18、R29–R34、R48 走通，数据能落盘并在重启后还在 |
| 2 | 项目视图 + 晚间提醒 + 日期切换 | R4–R5、R11–R12、R49 走通 |
| 3 | WebDAV 同步 + agent 读与写 | R8–R10 在真实网盘目录上跑通，断网可用、恢复后补传 |
| 4 | 桌面小组件（2026-12-25 已实现：小号/中号/大号 2:2、点勾、点今天打开清单、更新后清旧进程、App 刷新） | R6、R45、R46、R47 走通，含重启 Mac 后状态与勾选 |

关键风险：网盘限流与请求频率、小组件刷新节流、App 与小组件同时写同一份数据的并发。这三处必须按真实环境测，模拟通过不算数。

## 运行与检查

下面的命令都在本机跑通过（2026-12-25 更新）。

- 构建：`swift build`（脚本会自动选能用的 Swift）。打成能双击的 App：`scripts/build-app.sh`，产物 `.build/ZenDay.app`，里面嵌好 `Contents/PlugIns/ZenDayWidget.appex`（含 `Metadata.appintents` 和沙盒签名）；只打小组件：`scripts/build-widget.sh`；打 dmg：`scripts/build-dmg.sh`，产物 `.build/ZenDay-<版本>.dmg`。**改了小组件界面或交互要加 `Support/WidgetInfo.plist` 的 `CFBundleVersion`**，否则 chronod 会用旧快照缓存。
- 单元校验：`scripts/test.sh`（等于 `swift run DailyTaskChecks`）。本机没有 XCTest，所以用包内自带的校验程序；全部通过退出码 0，有失败打印位置。
- 界面自查：`scripts/render-previews.sh`，图片出在 `docs/screens/rendered/`。小组件另用桌面实际添加后看效果。
- 装到本机：`scripts/install.sh`，复制到 `~/Applications` 再打开。要用户明确说装才跑。
- 重置本地数据：`scripts/reset-data.sh`，把数据目录整体挪到旁边留备份。
- 数据在哪：`./.build/debug/DailyTask --print-paths`。现在落在 `~/Library/Application Support/DailyTask/`。
- 确认菜单栏图标真的建出来了：`./.build/debug/DailyTask --status-check`。
- 排查时想跳过系统通知授权：启动前设 `DAILYTASK_NO_REMINDERS=1`。
- 配网盘：打开 App → 设置 → 网盘同步（WebDAV），填地址、账号、目录、授权密码。坚果云的地址是 `https://dav.jianguoyun.com/dav/`，应用密码在后台「安全选项」里生成。密码只进钥匙串。
- 同步自检：`./.build/debug/DailyTask --sync-check`，打印一次同步的结果，不进界面。
- 同一个数据目录只能开一份：再开会自动退出，并把已开那份的清单窗口叫出来。自检要并存多份时，启动前设 `DAILYTASK_ALLOW_MULTIPLE=1`。

还缺的（以后可选）：`.xcodeproj`、签名团队、`xcodebuild test`。当前用 SwiftPM + 自带 `DailyTaskChecks`；Xcode 许可未同意前，`scripts/env.sh` 会退回 Command Line Tools。

## 审查与发布

- 每个切片完成后，另起一轮方案、文案、交互与代码审查，对照 PRD 验收和 `docs/TESTING.md` 的覆盖记录。
- 关键验收没验证或失败时，不标"可发布"。
- 不发布到 App Store，不做自动更新。构建产物装到用户本机即可；合并与安装都以用户当时的明确指令为准。

## 维护

需求归 `PRD.html`，架构与数据格式归 `ARCHITECTURE.md`，视觉参数归 `design.md`，前端实施规则归 `docs/FRONTEND.md`，验证门槛归 `docs/TESTING.md`。本文件只保留入口和项目例外，不复制正文。

## DSH 事项记录

项目 ID：`daily-tasks`；项目名称：每日清单。

需要用户决定、补充信息、处理阻塞或验收时，读共享 skill：`/Users/mac_jin/Documents/项目管理/skills/dsh-record/SKILL.md`，用 `daily-tasks:<事项>` 作稳定 ref。工作台只记录，状态变化不构成执行授权；用户手动安排后续。
