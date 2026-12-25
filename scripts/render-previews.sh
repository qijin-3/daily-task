#!/usr/bin/env bash
# 把界面渲成图片，用来在没有截图权限的环境里检查排版。
# 输出到 docs/screens/rendered/（不是产品功能）。
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/env.sh
OUT="docs/screens/rendered"
mkdir -p "${OUT}"
swift build --product DailyTask >/dev/null
# 渲染自检不碰真实数据，也不该被正在跑的 App 拦下来。
DAILYTASK_ALLOW_MULTIPLE=1 ./.build/debug/DailyTask --render-previews "${OUT}"
