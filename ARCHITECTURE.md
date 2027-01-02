# 架构与数据格式

本文档回答"怎么实现"：形态、模块、数据、同步、agent 协议、风险和未定项。产品要什么见 `PRD.html`；怎么做测试见 `docs/TESTING.md`。

## 1. 形态

- 三个模块/可执行 target，用 SwiftPM 组织：
  - `DailyTask`：菜单栏 App（`NSStatusItem` 弹小窗），点开是清单窗口；同时提供项目视图、记录、设置。
  - `DailyTaskWidget`：WidgetKit 扩展，桌面上看今天 + 点勾；做小号 1:1、中号 2:1、大号 2:2（2026-12-25 补上；苹果 Mac 系统小组件不支持 1:2 竖版和内部滚动）。
  - `DailyTaskKit`：App 与 Widget 共用的本地库（模型、存储、跨天快照、文本编解码、WebDAV 客户端、跨进程通知约定）。不依赖 SwiftUI、不 import WidgetKit，可单测。
- 最低系统：macOS 14（桌面小组件与交互式小组件都要求 14）。用户机器是 macOS 26/27，按 14 编译即可。
- 分发：自签名，装在本机。不进 App Store，不做沙盒限制之外的额外隔离。Widget 需要 App Group 才能读到同一份数据。
- 依赖方向：`DailyTask` → `DailyTaskKit` ← `DailyTaskWidget`。Kit 里不出现 `import SwiftUI`。

### 1.1 工程与构建（当前状态，2026-12-25）

工程用 Swift Package 组织，还没有 `.xcodeproj`：

```
Package.swift
Sources/DailyTaskKit/      共享库：模型、存储、快照、文本协议、WebDAV
Sources/DailyTask/         菜单栏 App（SwiftUI，不含业务规则）
Sources/DailyTaskWidget/   桌面小组件扩展（WidgetKit + AppIntents）
Sources/DailyTaskChecks/   单元校验程序（本机没有 XCTest）
Support/Info.plist         组装 .app 用
Support/WidgetInfo.plist   组装 .appex 用
Support/Widget.entitlements 小组件的沙盒 + 数据目录例外
scripts/                   构建、校验、界面预览、安装、重置数据
```

- App 由 `scripts/build-app.sh` 组装成 `.build/ZenDay.app`，固定证书签名后直接跑；命令见 `AGENTS.md`「运行与检查」。
- 小组件由 `scripts/build-widget.sh` 编译成 `.build/ZenDayWidget.appex`，`build-app.sh` 把它嵌到 `ZenDay.app/Contents/PlugIns/`，再用带沙盒权限的签名签好；外面重签 App 时不再 `--deep`，免得冲掉小组件的 entitlements。
- 小组件用 Xcode 自带的 Swift 6.4 工具链（`/Applications/Xcode.app/.../Toolchains/XcodeDefault.xctoolchain/usr/bin/swift`，直接调用，不走会检查许可的 `/usr/bin` 包装）构建，产出 `.swiftconstvalues`；再跑 `appintentsmetadataprocessor` 生成 `Metadata.appintents` 放进 `.appex/Contents/Resources/`。**没有这份元数据，小组件里的勾选按钮点了会报「There is no metadata for ToggleTaskIntent」**。命令行入口要链接 `-e _NSExtensionMain`（Package.swift 的 linkerSettings），不是普通命令行 `main`。
- **改了小组件代码要同步加 `Support/WidgetInfo.plist` 的 `CFBundleVersion`**（当前 25）：版本号不变时 chronod 会继续用旧快照缓存，桌面看起来像新界面没生效。安装后如旧扩展进程还在，可退出重开 App/等 chronod 重启扩展；本轮用 `kill` 旧扩展进程验证过。
- 本机 Xcode 已装（`/Applications/Xcode.app`），但许可协议还没同意，默认 `swift` 会直接退出；`scripts/env.sh` 发现这种情况就退回 Command Line Tools 的 Swift。AppIntents 的 `@Parameter` 宏仍从 Xcode 里的 `libAppIntentsMacros.dylib` 加载；没有 Xcode 的机器构建时跳过小组件，App 和单测照常。
- 数据目录：App 与小组件都用 `~/Library/Application Support/DailyTask/`。不再用 App Group 容器——macOS 26 上每次替换 ad-hoc 签名的新版本，容器的保护记录会失效，`open()` 一直卡住，App 起不来，其他进程也读不了。小组件通过沙盒的 home-relative 例外读同一个目录（见 §7），不迁数据。
- 还没做的：`.xcodeproj`、签名团队、`xcodebuild test`。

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
  "version": 2,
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
      "focusDate": "2026-12-01",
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
- `date`：任务加入总清单的那一天，加入后不再改。
- `focusDate`：排进哪一天的清单；`null` 表示只在总清单里，不占某一天。每天第一次安排时，选中的任务写入今天。
- `originDate`：第一次出现的那一天。
- `carried`：旧版自动顺延的次数，只读保留；新版不再改它，也不再显示「顺延 N 天」。
- `status`：`open` | `done` | `deleted`。删除是软删，保留 `deleted` 便于排查，界面上不显示。
- `source`：`me` | `agent`，界面据此标注「来自 agent」。
- `id` 一旦生成就不再变，agent 靠它指代某一条。

### 2.2.1 总清单与每日上限

- 总清单 = 全部 `status == "open"` 的任务，跨天累计，最多 **99** 条。到 99 后 `addTask` 拒绝并给一句人话。
- 每天的清单 = `focusDate == 当天` 的任务（已删除的不算）。只显示这些，过去的未完成项不会自动出现。
- **新任务默认只在总清单**（`focusDate: null`）。`addTask` 文本没带 `@today` 时只建总清单任务，不自动进今天；文本带 `@today`（`TaskTextParser` 的 `ParsedTaskLine.focusToday`）则直接建到并排进今天，标题里不保留命令。要排进某天还可走 `addPlannedTask`（安排窗口左列、查看未来某天时提前排）或 `setFocus`（安排窗口右列点选、右键「添加到今日」、延续昨天/全部加到今天）。
- 每天排进清单、还没做完的 `important`（界面上叫「重点」）最多 **3** 个。`addPlannedTask`（带焦点时）、`setFocus`、`setGroup`、`moveTask` 都按 `focusDate` 检查；只在总清单里的 `important` 不限数量、不占每天名额。
- 总清单里 `important` 的数量不限：不同天、或没排进某天的，都各算各的。
- 每天重点上限是规则，不是设置项。旧 `settings.json` 里的 `importantLimit` 不再读取。

### 2.3 days/YYYY-MM-DD.json

关门快照，只读，只记计划和完成（用户已明确：不记改动过程）。

```json
{
  "date": "2026-12-01",
  "planned": 2,
  "done": 2,
  "items": [
    { "taskId": "t_20261201_01", "title": "回邮件给张总", "group": "important", "projectId": "p_daily", "result": "done" },
    { "taskId": "t_20261201_02", "title": "交报销单", "group": "important", "projectId": "p_daily", "result": "carried" }
  ]
}
```

- `result`：`done` | `carried` | `deleted`。新版里 `carried` 只表示「那天排过、没做完」，不再表示自动顺延到第二天。
- 旧快照里的 `carriedTo` / `carriedDays` 还读得懂，不再新写。新版任务留在总清单里，不自动排到后面的日子。
- 什么都没写的那天也要有一份，`planned: 0, done: 0, items: []`。这是 R12 的要求。

### 2.4 写入约定

- 一律"写临时文件 + rename"原子替换，避免半截 JSON。
- App 与 Widget 都会写（勾选），写之前拿 `NSFileCoordinator` 的写协调；拿不到就重试一次，不静默丢。
- 任何写操作后：更新 `updatedAt` → 触发 Widget `reloadAllTimelines()` → 触发一次同步去抖。

## 3. 跨天与每日快照

- 开始时间可配到分钟，默认 4:00：`dayStart = 当天 00:00 + dayBoundaryHour / dayBoundaryMinute`；`now < dayStart` 算昨天，否则算今天。
- 触发时机：启动、系统唤醒、定时每 5 分钟、任何一次写操作之前。
- 算法：
  1. 若 `lastRollover == today` 直接返回（幂等第一道闸）。
  2. **不改任何任务**：没做完的保持原来的 `focusDate`，继续留在总清单里；不自动搬进今天。
  3. 为 `lastRollover..<today` 之间每个缺快照的日期补一份快照。
  4. `lastRollover = today`，落盘。
- 快照只收 `focusDate == 那天` 的任务：`done` 记完成，`open` 记 `carried`（含义变成「那天没做完」），`deleted` 记删除。没排进那天的任务，任何一天的快照里都不出现。
- 补历史快照是近似，不是事实：App 没运行的那几天，完成状态可能不是当天留下的。`"estimated": true` 标出来。
- 不自动挪走、不改成别的日期。想让昨天没做完的今天继续做，走「延续昨天」或安排窗口。

### 3.1 迁移（AppState.version 1 → 2）

旧版每天自动把所有 `open` 任务挪到今天。升级时只做一次：

1. 解码旧的 `state.json`：任务没有 `focusDate` 时，先把 `date` 当作 `focusDate`。
2. 先跑一次跨天补快照（这时旧任务还在原日期的清单里，昨天的账不会丢）。
3. 把 `open` 且 `focusDate <= today` 的任务 `focusDate` 改成 `null`，放回总清单；`done`、`deleted` 和 `focusDate > today` 的未来安排保留。
4. `settings.lastPlanDay` 清空，今天重新走一次「每天先安排」。
5. `state.version = 2`，落盘。之后再启动不再迁移。

### 3.2 每天先安排

- 每天第一次点开菜单栏图标（`settings.lastPlanDay != today`）只出问候页：一句「新的一天开始了，你想怎么安排？」，右上角「延续昨天」，下面「开始安排」。
- 「开始安排」打开两列的 `PlanWindowView`（独立窗口，`980×640`，可调大）。
- 左列：今天排进来的（`focusDate == today`，只看没做完的）、底部输入框、「进入今天」。
  - 左列支持拖动：拖标题、空白处或拖动点，换到别的分组或同组别的位置；拖进重点仍受每天 3 个上限限制。三个分组标题一直显示，空组是落点。
  - 右列：总清单里全部未完成项，按项目分组；每组默认收起；带搜索。点一条就在「排进今天 / 从今天拿掉」之间切换；排进今天的标「今天」。
  - 右列不单独做「昨天没做完」分组或置顶块：昨日未完成任务（`focusDate == 昨天 && status == open`）自然留在原项目组里。打开窗口时 `PlanBacklogColumn.expandGroupsWithYesterday()` 默认展开含昨日未完成项的组（只做一次，用户仍可收起；其他组仍默认收起；搜索按命中组展开）。
  - 右列所有昨日未完成任务标红：展开项目组/搜索结果里按 `task.focusDate == model.yesterday` 传给 `BacklogTaskRow(isFromYesterday:)`，整行 `accentTint` 底 + accent 描边 + 行尾「昨天」；排进今天后 `focusDate` 变今天，改显「今天」、不再标红。右列标题行在标题与 `N / 99` 之间放「全部加到今天」按钮（有昨日未完成时显示，搜索时也保留）；点击调 `AppModel.addYesterdayToToday()` → `TaskStore.continueYesterdayFocus()`（和「延续昨天」的移动逻辑同一个），只移动任务、留在安排窗口，不写 `lastPlanDay`；重点仍最多 3 个，带不下的留在昨天并轻提示；全部加入后按钮自动消失。
  - 输入框：`GroupToggle`（重点/正常/关注）、回车、⌘↵、`#` 选项目都和清单输入一致。输入时对全部未完成项做本地模糊匹配（完全相同 > 开头相同 > 包含 > 按顺序出现），点一条就排进今天；**去掉空格标点后完全同名**时不重复创建，直接把原来那条排进今天。
- 「进入今天」：`settings.lastPlanDay = today`，关安排窗口，跳到今天并打开清单窗口。
- 「延续昨天」：把 `focusDate == 昨天`、还没做完的任务的 `focusDate` 改成今天；昨天做完的不带；今天重点已经排满 3 个时一个也不带，没排满就带到 3 个为止，多出来的留在总清单并给一次轻提示。点完直接进入今天的清单。昨天没有未完成项也允许点，进去是空的。
- 安排到一半关窗不丢：所有改动即时写入 `focusDate`。没有点「进入今天」时 `lastPlanDay` 还是旧值，下次打开菜单栏仍从问候页开始。
- 已进入今天后，想再调整今天：设置 →「重新安排今天」打开同一个两列窗口（清单右上角只留项目 / 记录 / 设置三个图标）。
- **到点只换日，不弹窗**（2026-12-25 用户要求）：`RolloverTicker` 在设置的时间到点、App 启动、Mac 唤醒、每 5 分钟各检查一次，只做 `rolloverIfNeeded()` 和刷新视图；不再自动打开问候页/菜单栏。`settings.lastAutoPromptDay` 已移除，旧 settings.json 里残留这个键会被忽略。到点后用户第一次自己点菜单栏图标，仍按 R29 出问候页。
- **换版本强制安排**：`AppSettings.lastLaunchedVersion` 记上回启动的版本。App 启动时 `AppModel.prepareForLaunch(version:)` 发现版本变了，就把 `lastPlanDay` 清掉（`markLaunched(version:)`），今天重新安排一次；同版本重启不清。安装脚本只替换 App、不碰数据。注意：新版只是让下一次点菜单栏时出问候页，不会到点自动弹。
- **随手记与 @today 命令**：今天清单底部输入框回车调 `TaskStore.addTask`；没写 `@today` 时 `focusDate: nil`，提示「已记到总清单，安排今天时再排进来」。文字里带 `@today`（大小写不敏感、全角 ＠、可放在任意位置/紧跟中文、多个只去重成一个意图）时，解析器去掉命令并把 `ParsedTaskLine.focusToday` 设为 true，Store 把任务直接排进今天（`focusDate == today`、`date == today`），界面清空输入并提示「已加入今天」；只有命令没有标题时 parser 返回 nil 不建。项目详情添加框、安排窗口左列、agent inbox 文本都走同一解析与 Store 规则；MCP `add_task` 的结构化字段和 `#项目名` 协议不变。查看未来某天时底部输入框没命令就用 `addPlannedTask(on: 那天)` 提前排到那天；写了 `@today` 仍去今天。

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
- 多清单（R53）取代原来的单机覆盖策略。旧目录直接作为默认清单；命名清单用 `lists/<清单名>/`，各有完整的 state、导出和 inbox。PROPFIND lists 只列直接子目录。设置 webdav.listName 为空表示默认。
- 本机 settings.json 共享，默认数据位置不动。命名清单按服务器、账号、根目录、名称的指纹隔离到 lists/<指纹>/，包括快照、同步账本与备份。切换时先准备本地文件再提交设置。新清单默认空白，可选择复制当前任务和项目。日期边界、问候状态和历史快照仍在本机。
- 同步前 GET state.json，以 sync-state.json 的 base 为上次共同版本，按 ID 合并任务（含删除标记）和项目。双方改同一项时保存本地冲突备份，采用网盘版本并提示。用网盘返回的非弱 ETag 和 If-Match 更新。首次创建用 If-None-Match。坚果云会忽略该条件，改为上传随机临时文件后 MOVE（Overwrite: F）。缺少安全写入条件时停止覆盖。条件失败重新拉取。导出文件仍是派生镜像。旧版客户端不能同时写同一清单。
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

- `[重点]`（也认旧写法 `[重要]`）/ `[关注]` 可选，缺省归「正常」。
- `#项目名` 可选，项目不存在就自动建；项目的修改只在编辑弹窗里做（点任务上的项目标签或右键「编辑…」）；界面的文字输入不再解析 `#`。agent 投递的 inbox 文本仍认 `#项目名`。
- `@today` 可选（词边界、大小写不敏感、支持全角 ＠；不会误吃 `name@today.com` 这类邮箱）：从标题中移除并令 `ParsedTaskLine.focusToday = true`；`TaskStore` 的文本/已解析重载据此排进今天，`addPlannedTask(on: 未来)` 遇到 `@today` 也覆盖成今天。
- 其余是标题。任何非空行都会被当成标题；只有去掉 `[重要]`、列表符号和 `#项目名` 之后没内容，才算「没看懂」，整份文件挪进 `inbox/rejected/`。

App 侧处理：

1. 同步周期里读到 `inbox/*.txt`，逐行解析成任务（`source: "agent"`，`date` 取今天，`focusDate` 为 `null`：只进总清单，不自动进今天；要今天做由用户在安排窗口或右键「添加到今日」挑）。
2. 处理成功的文件移到 `inbox/done/`；解析失败的单行、以及因为总清单满了或当天重点满了没加进去的，整份留在 `inbox/rejected/`，界面轻提示说清几条没看懂/没加进去。
3. 界面上给一次轻提示：「agent 加了 2 条」。

幂等靠"处理后移走文件"，不靠内容比对；所以 agent 重复上传同一个文件会被处理两次，命名里带时间戳和随机串即可避免。

## 6. 提醒

- `UNUserNotificationCenter`，每天一次，默认 21:00，可改。
- 文案带当时的数量：「今天还有 3 件事没做完 · 要不要更新一下清单？」
- 当天还没进入今天、又没有已排的未完成项时，说「今天还没有安排」，不说「今天没有剩下的事」。
- 数量是排通知时算好的，不是发送时算的。所以每次数据变化和每次启动都要重排未来 7 天的通知；算不出就不带数字，只说「要不要更新一下今天的清单」。
- 点通知直接打开清单。系统不允许代码把 `MenuBarExtra` 弹开，所以点通知打开的是一个独立的「清单」窗口（内容和小窗一样，标题栏可关）。首次启动请求权限；被拒绝时在设置里给一个"去系统设置打开"的入口，不反复弹。

## 7. 桌面小组件（2026-12-25 实现）

- 代码在 `Sources/DailyTaskWidget/`，bundle id `com.jin.dailytask.widget`，嵌在 `ZenDay.app/Contents/PlugIns/ZenDayWidget.appex`；WidgetKit kind 是 `ZenDayWidget`。做 `.systemSmall`、`.systemMedium`、`.systemLarge`（macOS 上分别约 1:1、2:1、2:2；**Mac 系统小组件没有 1:2 竖版，WidgetKit 也不支持组件内滚动**，用户 2026-12-25 确认加 2:2 大号）。
- **数据位置**：仍读 App 的真实数据目录 `~/Library/Application Support/DailyTask/`，不迁 App Group。小组件在沙盒里，`applicationSupportDirectory` / `NSHomeDirectory()` 会指向自己的容器，所以用 `getpwuid` 拿真实用户目录拼路径（`DailyTaskCrossProcess.sharedStorePaths`）；沙盒权限用 `Support/Widget.entitlements` 里的 `com.apple.security.temporary-exception.files.home-relative-path.read-write` 放行 `/Library/Application Support/DailyTask/`。App 本身不沙盒。
- **显示**：只看今天（`focusDate == today` 且未删除；不显示默认收起的「关注」），按「没做完在前、重点 → 正常 → 关注、再按手工顺序」排；头部「今天」+ 红点 + `完成 N/M`；小号最多 3 条、中号最多 6 条、大号 2:2 最多 12 条（单列），溢出显示「还有 N 条」；今天没安排时显示「今天还没安排 / 在今日清单里挑几条」。永不显示别的日期。
- **刷新**：App 每次数据变化（`.dailyTaskStateDidChange`）由 `WidgetRefresh` 调 `WidgetCenter.shared.reloadTimelines(ofKind: "ZenDayWidget")`；时间线策略 `.after(下一个新的一天开始时间)`，到点自己重读换日；写入后也会触发刷新。chronod 按扩展的 `CFBundleVersion` 缓存快照，改界面必须加版本号（见 §1.1）。
- **点勾**：每行勾选圈是 `Button(intent: ToggleTaskIntent(taskID:))`；`AppIntent` 在小组件进程里直接用 `TaskStore.toggleDone` 改 `state.json`（同样走 `NSFileCoordinator` 写协调与原子替换），然后 `reloadTimelines` 并通知 App 重新读盘（`DistributedNotificationCenter` + 达尔文通知双发，App 两种都听）。App 没开时只写盘，下次启动照常读到。
- **打开完整清单**：头部左侧的「● 今天」（红点 + 今天）整体是一个 WidgetKit `Link`，目标 `zenday://today`（`DailyTaskCrossProcess.openTodayURL`；App 的 `Support/Info.plist` 注册 `CFBundleURLTypes` 的 `zenday`）；没有单独的「打开」按钮（用户 2026-12-25 要求点今天直接打开）。App 在 `AppDelegate.application(_:open:)` 收到后走 `WindowManager.shared.showList(day:)`，和点通知打开的是同一个独立「今日清单」窗口；App 没开时会冷启动（早到的 URL 先存 `pendingOpenURL`，等 `applicationDidFinishLaunching` 建好图标/同步后再打开）。点任务圈只走 AppIntent，不会触发这个 Link/打开 App。
- **更新后清旧小组件进程**：主 App 启动时 `prepareForLaunch(version:)` 若发现版本变了（`lastLaunchedVersion` 不同），先 `WidgetRefresh.clearStaleWidgetProcess()`：用 `/usr/bin/killall -9 ZenDayWidget` 杀掉当前用户的旧小组件扩展进程（无进程/失败忽略，不影响启动），再 `WidgetRefresh.start()` 调 `reloadTimelines`；chronod 只能按新包重新拉起扩展，新尺寸（大号 2:2）才会出现在组件库。不杀 `NotificationCenter`，不碰别的 App；同版本重启不会再杀。
- 勾选/取消跟 App 的规则一致：取消完成回到总清单要守 99 条上限、按 `status`/`doneAt` 写盘。系统会节流刷新，App 内可能比小组件晚一两拍，可接受。

## 8. 已知取舍与风险

| 点 | 处理 | 风险 |
|---|---|---|
| 签名 | 自签名，本机安装 | 免费账号签名约 7 天过期需要重签；长期用建议付费开发者账号 |
| 网盘限流 | 去抖 + 只传变化 | 短时间内大量改动可能被限速，出现"暂时没同步" |
| 小组件刷新 | 系统节流；App 改数据后 `reloadTimelines`；小组件点勾后发两种通知喊 App 重读 | 勾选后 App / 小组件可能延迟几秒到几分钟才变；App 没开时下次启动读到 |
| 小组件沙盒读数据 | home-relative 临时例外放行 `~/Library/Application Support/DailyTask/`；App 不沙盒 | 换数据目录要同步改 `Support/Widget.entitlements`；路径按真实用户目录拼，不走容器 |
| 并发写 | 文件锁 + 原子替换 | 锁拿不到时保留重试，仍失败要在界面说清，不静默丢 |
| 补历史快照 | 按 `focusDate == 那一天` 的任务反推 | 标 `estimated: true`，不当成事实 |
| 单写者假设 | Mac 是唯一正式写入方；同一份数据目录只允许开一个 App 实例（启动时在数据目录抢 `.instance.lock` 文件锁，第二份自行退出并唤醒已开那份） | 跨 Mac 见 §4，同机仍仅开一份 App |

## 9. 未定项

- 工程仍是 SwiftPM，没有 `.xcodeproj`；本机 Xcode 的许可协议尚未同意，脚本用 Command Line Tools 的 Swift 构建，小组件的 AppIntents 宏从 Xcode 的插件目录加载。以后同意许可后可迁到 Xcode 工程（可选）。
- 签名还是本机自签名「DailyTask Dev」，没有开发者团队；App Group ID 暂不使用。
- 产品名：中文「今日清单」，英文「ZenDay」；主 App bundle id `com.jin.dailytask`，小组件 `com.jin.dailytask.widget`。

## 8. MCP（AI 控制）

- 可执行文件 `DailyTaskMCP` 打包在 `ZenDay.app/Contents/MacOS/`，用 stdio + 行分隔 JSON-RPC 说话（MCP 2024-11-05）。
- 读写同一个数据目录（`~/Library/Application Support/DailyTask/`），不依赖 App 是否在跑。
- 工具：`today_summary`、`list_tasks`、`list_unfinished`、`add_task`、`complete_task`、`reopen_task`、`set_group`、`set_project`、`list_projects`、`create_project`、`get_task`。
- `today_summary` / `list_tasks` 看某一天排进来的（`focusDate`）；`list_unfinished` 看总清单里全部没做完的。任务 JSON 里带 `focusDate`。
- 写操作先抢 `.mcp.lock` 文件锁，再走 `TaskStore`，写盘后发 `com.jin.dailytask.reloadFromDisk` 分布式通知；App 收到后 `reloadFromDisk()`，界面刷新并触发一次同步。
- 并发边界：App 和 MCP 同时写仍可能后写覆盖，v1 接受；日常操作量很小。更稳的做法（App 内 socket）留到以后。
- 配置示例（AI 客户端里填 command）：

```json
{"mcpServers":{"daily-task":{"command":"/Users/你的用户名/Applications/ZenDay.app/Contents/MacOS/DailyTaskMCP"}}}
```

## 9. 条数与重要规则

- 每天的重点最多 `TaskStore.dailyImportantLimit = 3` 个；带焦点创建的 `addPlannedTask`、`setFocus`、`setGroup` 和拖动换组都按 `focusDate` 检查，超了拒绝并给一句「每天的重点最多 3 个」；只在总清单里（`focusDate == nil`）的重点不占每天名额。旧设置 `importantLimit` 不再使用。
- 总清单最多 `TaskStore.totalOpenLimit = 99` 条未完成；`addTask`、取消完成、撤销删除都检查，超了拒绝。分配/放回今天不增加条数。
- 「关注」不参与 0/N：`TaskStore.progress` 过滤 `.watching`；顶部条数也用同一口径。
- 菜单栏数字由 `settings.menuBarCountMode` 控制：`hidden` / `progress`（完成/总数）/ `remaining`（只显示未完成）；旧设置里的 `showMenuBarCount` 会自动迁移。
- 模糊匹配在 `TaskMatcher`，只找未完成的；安排窗口用它避免重复创建。
- 签名：`scripts/build-app.sh` 优先用本机自签名证书「DailyTask Dev」（导入一次，钥匙串授权才能跨版本记住），没有就退回 ad-hoc。

## 10. 快捷分组与开机自启

- 输入框（清单底部和安排窗口）打了 `#` 之后，`ProjectToken.trailing` 取末尾那段：列出匹配的项目，可选中；没有匹配时给「新建项目「x」」。
- 选中后草稿只留标题，项目作为待挂项目在下一次提交时一起写入（`addTask` 只进总清单；未来某天用 `addPlannedTask`）。
- 开机自启用 `SMAppService.mainApp` 注册登录项；设置里开关，状态为 `requiresApproval` 时提示去系统设置允许。

## 11. 菜单栏与更新

- 菜单栏图标由 `StatusItemController` 用 `NSStatusBar` 自己建：左键弹 `NSPopover`（里面是 `MenuBarPanel`），右键弹 `NSMenu`（打开清单 / 设置 / 重启 / 退出）。不再用 SwiftUI `MenuBarExtra`。
- 菜单栏图标自愈（2026-12-27 加，另一台 Mac 升 0.10.3 后 App 在跑但图标不见）：`installStatusItem` 创建后显式 `status.isVisible = true`；1.2 秒后检查 `button.window != nil && button.bounds.width > 1`，没挂上就 `rebuildStatusItem()`（移除旧项、重建、generation 递增防旧回调）再查，最多共两次重试；仍失败只 `NSLog` 不影响主进程。使用 FlowerMark 绘制 18pt 模板 NSImage，完成后花心带勾。`StatusItemController.reinstall()` 同时挂在设置 → 清单显示 →「重新显示菜单栏图标」按钮，可手动清旧项重建并强制显示。
- 清单右上角放项目、记录、设置三个图标。今日有任务时在图标前显示「安排今天」，空清单时入口放在空态里。
- 每天第一次（`lastPlanDay != today`）左键只出 `DayStartView`；`开始安排` 打开 `WindowManager.showPlanning()`，`延续昨天` 直接进今天。设置里也可以「重新安排今天」。
- 数字和图标在 `AppModel.objectWillChange` 时刷新。
- 重启：起一个 `/bin/sh` 等当前进程退出后 `open` 同一路径。
- 一键更新：`UpdateChecker` 从 release 资产里找 `.zip`，下载到临时目录，`ditto -x -k` 解压，起一个脚本等 App 退出后替换 bundle、去 quarantine、重开。

## 12. 版本检测

- 版本号在 `Support/Info.plist` 的 `CFBundleShortVersionString`。App 与小组件当前为 0.11.0（build 26），MCP 的 `serverInfo.version` 同步到 0.11.0。
- 启动 3 秒后请求 `https://api.github.com/repos/qijin-3/daily-task/releases/latest`；比当前版本新就在设置页底部显示「有新版本 x.y.z」，点开 release 页面。设置页底部另有「检查更新」按钮，可随时手动查（检查中 / 已是最新 / 检查失败）。
- 仓库必须公开，否则匿名 API 拿不到；断网、限流、没有 release 都静默跳过。
