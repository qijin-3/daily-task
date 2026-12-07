# 架构与数据格式

本文档回答"怎么实现"：形态、模块、数据、同步、agent 协议、风险和未定项。产品要什么见 `PRD.html`；怎么做测试见 `docs/TESTING.md`。

## 1. 形态

- 一个 Xcode 工程，三个 target：
  - `DailyTask`：菜单栏 App（`MenuBarExtra`），点开是清单窗口；同时提供项目视图、记录、设置。
  - `DailyTaskWidget`：WidgetKit 扩展，桌面上看今天 + 点勾。**暂缓（2026-12-01）**：本机没有 Xcode，用户确认先只做菜单栏，等 Xcode 到位再补；Kit 与数据格式不用改。
  - `DailyTaskKit`：App 与 Widget 共用的本地 Swift Package（模型、存储、顺延、文本编解码、WebDAV 客户端）。不依赖 SwiftUI，可单测。
- 最低系统：macOS 14（桌面小组件与交互式小组件都要求 14；`MenuBarExtra` 要求 13）。用户机器是 macOS 26/27，按 14 编译即可。
- 分发：自签名，装在本机。不进 App Store，不做沙盒限制之外的额外隔离。Widget 需要 App Group 才能读到同一份数据。
- 依赖方向：`DailyTask` → `DailyTaskKit` ← `DailyTaskWidget`。Kit 里不出现 `import SwiftUI`。

### 1.1 工程与构建（当前状态，2026-12-01）

本机只有 Command Line Tools、**没有 Xcode**，所以先用 Swift Package 组织，等 Xcode 到位再接成正式工程：

```
Package.swift
Sources/DailyTaskKit/      共享库：模型、存储、顺延、快照、文本协议、WebDAV
Sources/DailyTask/         菜单栏 App（SwiftUI，不含业务规则）
Sources/DailyTaskChecks/   单元校验程序（本机没有 XCTest）
Support/Info.plist         组装 .app 用
scripts/                   构建、校验、界面预览、安装、重置数据
```

- App 由 `scripts/build-app.sh` 组装成 `.build/ZenDay.app`，固定证书签名后直接跑；命令见 `AGENTS.md`「运行与检查」。
- 数据目录：菜单栏版用 `~/Library/Application Support/DailyTask/`。不再用 App Group 容器——macOS 26 上每次替换 ad-hoc 签名的新版本，容器的保护记录会失效，`open()` 一直卡住，App 起不来，其他进程也读不了。小组件暂缓；等有 Xcode 和稳定签名再切回 App Group（见 §7）。
- 还没做的：`.xcodeproj`、`DailyTaskWidget` target、签名团队、`xcodebuild test`。

## 2. 数据

### 2.1 位置

`~/Library/Application Support/DailyTask/`。菜单栏版独占；小组件以后另开容器。

```
state.json                 全部任务与项目（真源）
settings.json              提醒时间、界面开关、WebDAV 账号（不含密码）
days/YYYY-MM-DD.json       每天的记录（快照，只读）
days/YYYY-MM-DD.md         同一天的文本版（导出，给人和 agent）
today.md                   今天的清单（导出）
projects/项目名.md          每个项目一份（导出）
SCHEMA.md                  字段说明（导出，agent 先看这份）
sync-state.json            本机同步账本：上次传过的文件指纹，不往坚果云传
backup/                    同步覆盖前的远端旧版
```

带「导出」的几份由 `LocalExporter` 从真源生成，不是第二份真源；删了会重新长出来。

### 2.2 state.json

```json
{
  "version": 1,
  "updatedAt": "2026-12-01T21:03:00+08:00",
  "lastRollover": "2026-12-01",
  "device": "jin-mac",
  "projects": [
    { "id": "p_daily", "name": "日常", "createdAt": "2026-11-28T10:00:00+08:00" }
  ],
  "tasks": [
    {
      "id": "t_20261129_7f3a",
      "title": "交报销单",
      "group": "important",
      "projectId": "p_daily",
      "date": "2026-12-01",
      "originDate": "2026-11-29",
      "carried": 2,
      "status": "open",
      "createdAt": "2026-11-29T09:12:00+08:00",
      "doneAt": null,
      "source": "me"
    }
  ]
}
```

- `group`：`important` | `normal` | `watching`（重要 / 正常 / 关注）。旧数据里的 `other` 读成 `normal`，下次保存会写成新值。界面上「关注」默认收起。
- `projectId`：可空，空的任务归「收集箱」。
- `date`：任务当前所在的那一天，顺延时改这个字段。
- `carried`：已经顺延过几次。
- `status`：`open` | `done` | `deleted`。删除是软删，保留 `deleted` 便于排查，界面上不显示。
- `source`：`me` | `agent`，界面据此标注「来自 agent」。
- `id` 一旦生成就不再变，agent 靠它指代某一条。

### 2.3 days/YYYY-MM-DD.json

关门快照，只读，只记计划和完成（用户已明确：不记改动过程）。

```json
{
  "date": "2026-12-01",
  "planned": 7,
  "done": 2,
  "items": [
    { "taskId": "t_20261201_01", "title": "回邮件给张总", "group": "important", "projectId": "p_daily", "result": "done" },
    { "taskId": "t_20261129_7f3a", "title": "交报销单", "group": "important", "projectId": "p_daily", "result": "carried", "carriedTo": "2026-12-02", "carriedDays": 3 }
  ]
}
```

- `result`：`done` | `carried` | `deleted`。
- `carriedDays`：到那天为止**累计**顺延了几天。按上面的例子实现（任务 `carried` 是 2、次日快照里 `carriedDays` 是 3），校验见 `DailyTaskChecks`。
- 什么都没写的那天也要有一份，`planned: 0, done: 0, items: []`。这是 R12 的要求。

### 2.4 写入约定

- 一律"写临时文件 + rename"原子替换，避免半截 JSON。
- App 与 Widget 都会写（勾选），写之前拿 `NSFileCoordinator` 的写协调；拿不到就重试一次，不静默丢。
- 任何写操作后：更新 `updatedAt` → 触发 Widget `reloadAllTimelines()` → 触发一次同步去抖。

## 3. 跨天顺延

- 边界小时可配，默认 4 点：`today = now.hour < 4 ? 昨天 : 今天`。
- 触发时机：启动、系统唤醒、定时每 5 分钟、任何一次写操作之前。
- 算法：
  1. 若 `lastRollover == today` 直接返回（幂等第一道闸）。
  2. 找到所有 `status == open && date < today` 的任务，`carried += 天数差`，`date = today`。
  3. 为 `date..today` 之间每个缺快照的日期补一份快照（见下）。
  4. `lastRollover = today`，落盘。
- 补历史快照：App 没运行的那几天无从得知真实状态，按"当天仍在今天的任务"反推，把 `result` 标成 `carried`。这是近似，不是事实；在快照里加 `"estimated": true` 标出来。
- 不做"拖太久自动挪走"：用户明确要求一直顺延（R3）。

## 4. 同步（任意 WebDAV）

- 服务器与目录：用户在设置里自己填，默认坚果云 `https://dav.jianguoyun.com/dav/`、目录 `每日清单/`。坚果云、Nextcloud、群晖等支持 WebDAV 的网盘都能用；地址没写协议就补 `https://`，结尾自动补斜杠，目录可以多级（`备份/每日清单`）。
- 认证：账号 + **授权密码**（坚果云是「应用密码」，不是登录密码）。密码进 Keychain（服务名 `com.jin.dailytask.webdav`，按账号取），`settings.json` 只存地址、账号、目录和同步方式。
- 同步方式（2026-12-03 用户要求，三选一）：
  - 自动（默认）：本机改动后停 5 秒合并上传；另按间隔（默认 10 分钟）检查 `inbox/`。
  - 手动：只在点「立即同步」时跑，失败也不偷偷重试。
  - 定时：按间隔跑，可选 5/10/15/30/60 分钟。
- 第一轮同步先建目录：沿 `serverURL/目录` 逐级 `MKCOL`，再建 `days`、`projects`、`inbox`、`inbox/done`、`inbox/rejected`。目录不存在时直接 PUT 会得到 409，所以这一步的错误不能吞。同一客户端建过一次就跳过。
- 只传变了的：本地 `sync-state.json` 记每个文件的指纹，指纹一样就不发请求。
- 拉取：每次同步 `PROPFIND` 查 `inbox/` 有没有新文件。
- 冲突：本机为准。覆盖远端前先把远端旧版落到 `backup/文件名 + 时间戳`。
- 失败：离线、限流、5xx 按 5s/30s/2min/10min 退避，最多 10 次；401、409 之类直接显示原因，不重试。菜单栏显示同步状态，失败不打断使用。
- 限流：合并去抖 + 只传变化文件，避免高频小请求。
- 现状（2026-12-03）：已在真实坚果云上跑通，首次同步会建目录并上传；agent 放 `inbox/` 的文件能变成任务并归档到 `inbox/done/`。手动自检：`./.build/debug/DailyTask --sync-check`。

## 5. agent 协议（MCP 见 §8）

读（任何工具，哪怕 `curl`）：

- `state.json`：全量任务，机器读。
- 每天一份 `today.md`（同步时生成，给人也给 agent 看）。
- `days/YYYY-MM-DD.md`：那天的计划和完成。

写（只往 inbox 丢新文件，不改已有文件）：

```
inbox/agent-20261201-2130-8f2a.txt
```

内容一行一条，语法和大家手输的一样：

```
- [重要] 周五前交报销 #日常
- 回复王工的邮件
```

- `[重要]` / `[关注]` 可选，缺省归「正常」。
- `#项目名` 可选，项目不存在就自动建；项目的修改只在编辑弹窗里做（点任务上的项目标签或右键「编辑…」）；界面的文字输入不再解析 `#`。agent 投递的 inbox 文本仍认 `#项目名`。
- 其余是标题。任何非空行都会被当成标题；只有去掉 `[重要]`、列表符号和 `#项目名` 之后没内容，才算「没看懂」，整份文件挪进 `inbox/rejected/`。

App 侧处理：

1. 同步周期里读到 `inbox/*.txt`，逐行解析成任务（`source: "agent"`，`date` 取今天）。
2. 处理成功的文件移到 `inbox/done/`；解析失败的单行写进 `inbox/rejected/` 并在界面提示「agent 有 1 条没看懂」。
3. 界面上给一次轻提示：「agent 加了 2 条」。

幂等靠"处理后移走文件"，不靠内容比对；所以 agent 重复上传同一个文件会被处理两次，命名里带时间戳和随机串即可避免。

## 6. 提醒

- `UNUserNotificationCenter`，每天一次，默认 21:00，可改。
- 文案带当时的数量：「今天还有 3 件事没做完 · 要不要更新一下清单？」
- 数量是排通知时算好的，不是发送时算的。所以每次数据变化和每次启动都要重排未来 7 天的通知；算不出就不带数字，只说「要不要更新一下今天的清单」。
- 点通知直接打开清单。系统不允许代码把 `MenuBarExtra` 弹开，所以点通知打开的是一个独立的「清单」窗口（内容和小窗一样，标题栏可关）。首次启动请求权限；被拒绝时在设置里给一个"去系统设置打开"的入口，不反复弹。

## 7. 桌面小组件（暂缓）

> 2026-12-01：用户确认先只做菜单栏，这一节保留设计，暂不实现。等装好 Xcode 再按这里做。

- 只读同一个 App Group 容器；App 每次写完调用 `WidgetCenter.shared.reloadAllTimelines()`。
- 交互：`Button(intent:)` + `AppIntent`，勾选直接改 `state.json`（走同一把文件锁），再回写给 App。
- 系统会节流刷新，别指望秒级同步；小组件显示的是"最后一次写入后"的状态，可以接受。
- 永不显示别的日期：小组件只看今天，日期切换是 App 里的功能。

## 8. 已知取舍与风险

| 点 | 处理 | 风险 |
|---|---|---|
| 签名 | 自签名，本机安装 | 免费账号签名约 7 天过期需要重签；长期用建议付费开发者账号 |
| 网盘限流 | 去抖 + 只传变化 | 短时间内大量改动可能被限速，出现"暂时没同步" |
| 小组件刷新 | 系统节流 | 勾选后小组件可能延迟几秒到几分钟才变 |
| 并发写 | 文件锁 + 原子替换 | 锁拿不到时保留重试，仍失败要在界面说清，不静默丢 |
| 补历史快照 | 按"仍在今天的任务"反推 | 标 `estimated: true`，不当成事实 |
| 单写者假设 | Mac 是唯一正式写入方；同一份数据目录只允许开一个 App 实例（启动时在数据目录抢 `.instance.lock` 文件锁，第二份自行退出并唤醒已开那份） | 以后多台 Mac 同时用要重新设计冲突处理，本期不做 |

## 9. 未定项

- `design.md` 尚未生成（要不要把原型里这套视觉提取成设计规范，等用户确认）。
- 工程初始化：Xcode 工程、Bundle ID、App Group ID、签名团队尚未创建，等执行者建好后补进 `AGENTS.md` 的"运行与检查"。
- 产品名：中文「今日清单」，英文「ZenDay」；bundle id 仍是 `com.jin.dailytask`。

## 8. MCP（AI 控制）

- 可执行文件 `DailyTaskMCP` 打包在 `ZenDay.app/Contents/MacOS/`，用 stdio + 行分隔 JSON-RPC 说话（MCP 2024-11-05）。
- 读写同一个数据目录（`~/Library/Application Support/DailyTask/`），不依赖 App 是否在跑。
- 工具：`today_summary`、`list_tasks`、`add_task`、`complete_task`、`reopen_task`、`set_group`、`set_project`、`list_projects`、`create_project`、`get_task`。
- 写操作先抢 `.mcp.lock` 文件锁，再走 `TaskStore`，写盘后发 `com.jin.dailytask.reloadFromDisk` 分布式通知；App 收到后 `reloadFromDisk()`，界面刷新并触发一次同步。
- 并发边界：App 和 MCP 同时写仍可能后写覆盖，v1 接受；日常操作量很小。更稳的做法（App 内 socket）留到以后。
- 配置示例（AI 客户端里填 command）：

```json
{"mcpServers":{"daily-task":{"command":"/Users/你的用户名/Applications/ZenDay.app/Contents/MacOS/DailyTaskMCP"}}}
```

## 9. 每日规划、条数与重要上限

- 每天第一次打开先出 `PlanTodayView`：只列今天还没做完的任务，可加任务、可跳过；完成后把 `settings.lastPlanDay` 记成今天。设置里「今天重新规划」会清掉它。
- 「关注」不参与 0/N：`TaskStore.progress` 过滤 `.watching`；顶部条数也用同一口径。
- 菜单栏数字由 `settings.menuBarCountMode` 控制：`hidden` / `progress`（完成/总数）/ `remaining`（只显示未完成）；旧设置里的 `showMenuBarCount` 会自动迁移。
- `settings.importantLimit`（默认 6）限制某天「重要」未完成任务数：`addTask` 和 `setGroup` 都检查，超了拒绝并给一句「重要任务太多了，请先想清楚」。
- 签名：`scripts/build-app.sh` 优先用本机自签名证书「DailyTask Dev」（导入一次，钥匙串授权才能跨版本记住），没有就退回 ad-hoc。

## 10. 快捷分组与开机自启

- 输入框（清单底部和规划页）打了 `#` 之后，`ProjectToken.trailing` 取末尾那段：列出匹配的分组，可选中；没有匹配时给「新建分组「x」」。
- 选中后草稿只留标题，分组作为待挂项目在下一次提交时一起写入（`addTask(text:group:projectId:)`）。
- 开机自启用 `SMAppService.mainApp` 注册登录项；设置里开关，状态为 `requiresApproval` 时提示去系统设置允许。

## 11. 菜单栏与更新

- 菜单栏图标由 `StatusItemController` 用 `NSStatusBar` 自己建：左键弹 `NSPopover`（里面是 `MenuBarPanel`），右键弹 `NSMenu`（打开清单 / 设置 / 重启 / 退出）。不再用 SwiftUI `MenuBarExtra`。
- 数字和图标在 `AppModel.objectWillChange` 时刷新。
- 重启：起一个 `/bin/sh` 等当前进程退出后 `open` 同一路径。
- 一键更新：`UpdateChecker` 从 release 资产里找 `.zip`，下载到临时目录，`ditto -x -k` 解压，起一个脚本等 App 退出后替换 bundle、去 quarantine、重开。

## 12. 版本检测

- 版本号在 `Support/Info.plist` 的 `CFBundleShortVersionString`；当前 0.2.0。
- 启动 3 秒后请求 `https://api.github.com/repos/qijin-3/daily-task/releases/latest`；比当前版本新就在设置页底部显示「有新版本 x.y.z」，点开 release 页面。设置页底部另有「检查更新」按钮，可随时手动查（检查中 / 已是最新 / 检查失败）。
- 仓库必须公开，否则匿名 API 拿不到；断网、限流、没有 release 都静默跳过。
