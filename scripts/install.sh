#!/usr/bin/env bash
# 装到本机 ~/Applications（不装到 /Applications，不需要管理员密码）。
# 需要用户明确说要装的时候才跑。
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh release

TARGET="$HOME/Applications"
mkdir -p "${TARGET}"
rm -rf "${TARGET}/DailyTask.app"
cp -R ".build/DailyTask.app" "${TARGET}/DailyTask.app"

echo "已安装：${TARGET}/DailyTask.app"
open "${TARGET}/DailyTask.app"
