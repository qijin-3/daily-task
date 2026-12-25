#!/usr/bin/env bash
# 跑单元校验（顺延、快照、存储、解析）。
#
# 本机只有 Command Line Tools，没有 XCTest，所以用包内自带的校验程序：
# 全部通过退出码 0，有失败退出码 1 并打印位置。
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/env.sh
exec swift run DailyTaskChecks "$@"
