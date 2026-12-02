# 每日清单

macOS 菜单栏里的每日任务工具。数据存纯文本，同步到任意 WebDAV 网盘（默认坚果云）。

![菜单栏清单](docs/screens/rendered/01-today-with-tasks.png)

## 现在能做什么

- 菜单栏小窗记任务、勾选、翻日期
- 未完成的自动顺延到第二天
- 按天生成记录快照
- 项目视图与进度
- WebDAV 同步：自动 / 手动 / 定时三种方式（坚果云、Nextcloud、群晖都行）
- agent 通过 inbox 文件加任务

## 还没有

- 桌面小组件（等装 Xcode）

- 界面关键路径的人工点测（见 docs/TESTING.md）

## 跑起来

需要 macOS 14+ 和 Swift 5.9+。只装 Command Line Tools 也能构建菜单栏版。

```bash
swift build          # 编译
scripts/test.sh      # 单元校验
scripts/build-app.sh # 打包成 .build/DailyTask.app
open .build/DailyTask.app

# 同步自检（不进界面）
./.build/debug/DailyTask --sync-check
```

## 文档

- 需求与验收：[PRD.html](PRD.html)
- 架构与数据格式：[ARCHITECTURE.md](ARCHITECTURE.md)
- 测试门槛与覆盖表：[docs/TESTING.md](docs/TESTING.md)
- 视觉规范：[design.md](design.md)
- 前端与交互规则：[docs/FRONTEND.md](docs/FRONTEND.md)
