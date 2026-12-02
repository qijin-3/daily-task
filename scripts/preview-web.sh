#!/usr/bin/env bash
# 起一个本地网页预览（设计稿），用浏览器看和改。
# 用法：scripts/preview-web.sh [端口]   默认 8788
set -euo pipefail
cd "$(dirname "$0")/.."
PORT="${1:-8788}"
echo "预览地址：http://127.0.0.1:${PORT}/panel-preview.html"
echo "带状态：?state=today|hidden|alldone|yesterday|norecord|empty|calendar"
echo "深色：&theme=dark        主窗口：&tab=projects|records|settings"
echo "按 Ctrl+C 结束。"
exec python3 -m http.server "${PORT}" --bind 127.0.0.1 --directory preview
