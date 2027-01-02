# 今日清单 ZenDay

macOS 菜单栏里的每日任务工具。数据存纯文本，同步到任意 WebDAV 网盘（默认坚果云）。

![菜单栏清单](docs/screens/rendered/01-today-with-tasks.png)

## 下载安装

去 [Releases](https://github.com/qijin-3/daily-task/releases/latest) 下载最新的 `ZenDay-x.y.z.dmg`，双击打开，把「今日清单」拖进「应用程序」。

自签名 App，首次打开如果被系统拦住，去「系统设置 → 隐私与安全」点「仍要打开」。

## 现在能做什么

- 菜单栏小窗记任务、勾选、翻日期
- 每天先安排：问候页 → 两列窗口挑今天要做的 → 进入今天
- 到「新的一天开始时间」只算新的一天，不会自己弹窗；时间可设到分钟
- 点「＋今天」或按 `⌥↵` 直接排进今天。普通回车记到总清单
- 桌面小组件：小号 / 中号 / 大号（2:2）看今天的清单，点勾选圈直接完成或取消；点「今天」进完整的今日清单窗口（当天还没安排时先到问候页）；新版第一次启动会自动清掉旧版小组件进程，更新后不用手动重启
- 装上新版本后，第一次点菜单栏图标会重新走一次安排
- 没做完的留在总清单（最多 99 条），不自动堆到第二天；每天最多 3 个重点
- 安排窗口输入时找相似的旧任务，避免重复建
- 安排窗口左边能拖动调整分组和顺序；右边任务列表里昨天没做完的留在原项目组、整行标红，顶部「全部加到今天」可一键排进今天（不单独做昨日分组）
- 今日清单底部输入框写 `@today`（如 `@today 交水费` 或 `交水费 @today`），任务直接进今天，标题里不会留下命令
- 菜单栏图标被系统藏起来或更新后不见了，设置 → 清单显示里有「重新显示菜单栏图标」；新版启动时也会自动重挂一次
- 记录页看最近 30 天，带每天完成数的折线图
- 按天生成记录快照
- 项目视图与进度
- WebDAV 同步：自动 / 手动 / 定时三种方式（坚果云、Nextcloud、群晖都行）
- agent 通过 inbox 文件加任务

## 多台 Mac 共用清单

先把所有设备更新到 0.11.0 或更高版本，避免旧版覆盖网盘数据。

1. 打开设置里的「网盘同步」，填入同一网盘的地址、账号、目录和授权密码。
2. 原来的目录对应「默认清单」。也可以新建清单，按需勾选复制当前任务和项目。
3. 另一台 Mac 点「读取网盘」，选中同一份清单，点「保存并同步」。

任务和项目双向同步，历史快照留在各自的 Mac。两台设备同时修改同一项时，保留网盘版本，本机冲突副本放在当前清单数据目录的 `backup/` 下。

## 还没有

- 重启 Mac 后的小组件状态、浅色桌面、小组件多任务并发还没人工验证（见 docs/TESTING.md）

## 跑起来

需要 macOS 14+ 和 Swift 5.9+。构建桌面小组件需要装 Xcode；只装 Command Line Tools 也能构建菜单栏版。

```bash
swift build          # 编译
scripts/test.sh      # 单元校验
scripts/build-app.sh # 打包成 .build/ZenDay.app
open .build/ZenDay.app

# 同步自检（不进界面）
./.build/debug/DailyTask --sync-check
```

## 让 AI 来控制（MCP）

App 里自带一个 MCP 服务，AI 可以读今天的清单和总清单、加任务、勾完成、改分组/项目。

在 AI 客户端的 MCP 配置里加：

```json
{
  "mcpServers": {
    "daily-task": {
      "command": "/Users/你的用户名/Applications/ZenDay.app/Contents/MacOS/DailyTaskMCP"
    }
  }
}
```

可用工具：`today_summary`、`list_tasks`、`list_unfinished`、`add_task`、`complete_task`、`reopen_task`、`set_group`、`set_project`、`list_projects`、`create_project`、`get_task`。

## 版本

设置页底部显示当前版本；GitHub 有新 release 时会提示「有新版本」。

## 文档

- 需求与验收：[PRD.html](PRD.html)
- 架构与数据格式：[ARCHITECTURE.md](ARCHITECTURE.md)
- 测试门槛与覆盖表：[docs/TESTING.md](docs/TESTING.md)
- 视觉规范：[design.md](design.md)
- 前端与交互规则：[docs/FRONTEND.md](docs/FRONTEND.md)
