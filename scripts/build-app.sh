#!/usr/bin/env bash
# 构建菜单栏 App，组装成 .app 包（本机自签名，不装到系统目录）。
# 用法：scripts/build-app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/env.sh

CONFIG="${1:-release}"
PRODUCT="DailyTask"
APP_NAME="ZenDay"
APP=".build/${APP_NAME}.app"
WIDGET_APPEX=".build/ZenDayWidget.appex"

echo "→ 编译（${CONFIG}）"
swift build -c "${CONFIG}" --product "${PRODUCT}"
swift build -c "${CONFIG}" --product DailyTaskMCP

WIDGET_PLUGIN="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libAppIntentsMacros.dylib"
if [ -f "${WIDGET_PLUGIN}" ]; then
  scripts/build-widget.sh "${CONFIG}"
else
  echo "没有 Xcode 的 AppIntents 宏插件，跳过桌面小组件。" >&2
fi

BIN=".build/${CONFIG}/${PRODUCT}"
if [ ! -x "${BIN}" ]; then
  echo "找不到可执行文件：${BIN}" >&2
  exit 1
fi

echo "→ 组装 ${APP}"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN}" "${APP}/Contents/MacOS/${APP_NAME}"
MCP_BIN=".build/${CONFIG}/DailyTaskMCP"
if [ -x "${MCP_BIN}" ]; then
  cp "${MCP_BIN}" "${APP}/Contents/MacOS/DailyTaskMCP"
else
  echo "找不到 MCP 可执行文件：${MCP_BIN}" >&2
fi
cp Support/Info.plist "${APP}/Contents/Info.plist"
if [ -d Support/Resources ]; then
  cp -R Support/Resources/. "${APP}/Contents/Resources/"
fi
if [ -d "${WIDGET_APPEX}" ]; then
  mkdir -p "${APP}/Contents/PlugIns"
  rm -rf "${APP}/Contents/PlugIns/ZenDayWidget.appex"
  cp -R "${WIDGET_APPEX}" "${APP}/Contents/PlugIns/ZenDayWidget.appex"
fi

echo "→ 签名"
# 用固定的自签名证书（DailyTask Dev）；每次重建身份不变，钥匙串授权才记得住。
# 没装这个证书时退回 ad-hoc。
IDENTITY="DailyTask Dev"
if security find-certificate -c "${IDENTITY}" >/dev/null 2>&1; then
  # 不用 --deep：小组件已经带着自己的沙盒权限签过，重签 App 外层时不要动它。
  codesign --force --sign "${IDENTITY}" --keychain "$HOME/Library/Keychains/login.keychain-db" "${APP}" >/dev/null 2>&1 || {
    echo "固定证书签名失败，退回 ad-hoc。" >&2
    codesign --force --sign - "${APP}" >/dev/null 2>&1 || true
  }
else
  codesign --force --sign - "${APP}" >/dev/null 2>&1 || {
    echo "签名失败；没有签名身份时 App 仍可在本机运行，但系统通知可能不弹。" >&2
  }
fi

echo "完成：${APP}"
echo "打开：open \"${APP}\""
