#!/usr/bin/env bash
# 重置本地数据：把现在的数据整体移到旁边，留一份可回退的备份。
# 不动坚果云上的文件。
set -euo pipefail

# 数据优先在 App Group 容器里（App 与小组件共用）；拿不到时退到 Application Support。
GROUP_DIR="$HOME/Library/Group Containers/group.local.dailytask"
SUPPORT_DIR="$HOME/Library/Application Support/DailyTask"

DATA_DIR="${DAILYTASK_DATA_DIR:-}"
if [ -z "${DATA_DIR}" ]; then
  if [ -d "${GROUP_DIR}" ]; then
    DATA_DIR="${GROUP_DIR}"
  else
    DATA_DIR="${SUPPORT_DIR}"
  fi
fi

if [ ! -d "${DATA_DIR}" ]; then
  echo "没有数据目录：${DATA_DIR}（可能还没跑过 App）"
  exit 0
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="${DATA_DIR}.backup-${STAMP}"

if pgrep -x DailyTask >/dev/null 2>&1; then
  echo "每日清单 正在运行，先退出再重置。" >&2
  exit 1
fi

mv "${DATA_DIR}" "${BACKUP}"
echo "已把数据移到：${BACKUP}"
echo "下次打开 App 会从空白开始。"
