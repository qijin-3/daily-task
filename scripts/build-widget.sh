#!/usr/bin/env bash
# 构建桌面小组件扩展，组装并签名成 ZenDayWidget.appex（由 build-app.sh 嵌进 App）。
# 用法：scripts/build-widget.sh [debug|release]
#
# 小组件的交互按钮（AppIntent）需要两样 SwiftPM 不会自动做的事：
# 1. 用带 -emit-const-values 的 Swift 6.4 工具链构建，产出 .swiftconstvalues；
# 2. 跑 appintentsmetadataprocessor，生成 Metadata.appintents 放进 .appex/Contents/Resources。
# 所以这里直接用 Xcode 自带的工具链（不走会检查许可的 /usr/bin 包装脚本）。
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/env.sh

CONFIG="${1:-release}"
XDEV="/Applications/Xcode.app/Contents/Developer"
XSWIFT="${XDEV}/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
XTOOLCHAIN="${XDEV}/Toolchains/XcodeDefault.xctoolchain"
XSDK="${XDEV}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
XPROCESSOR="${XDEV}/Toolchains/XcodeDefault.xctoolchain/usr/bin/appintentsmetadataprocessor"
PLUGIN="${XDEV}/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libAppIntentsMacros.dylib"
if [ ! -f "${PLUGIN}" ] || [ ! -x "${XSWIFT}" ] || [ ! -x "${XPROCESSOR}" ] || [ ! -d "${XSDK}" ]; then
  echo "找不到 Xcode 的 Swift 工具链 / AppIntents 元数据工具（需要装 Xcode）：${XDEV}" >&2
  exit 1
fi

SCRATCH=".build-widget-xcode"
echo "→ 编译小组件（${CONFIG}，Xcode Swift）"
DEVELOPER_DIR="${XDEV}" SDKROOT="${XSDK}" "${XSWIFT}" build -c "${CONFIG}" --product DailyTaskWidget --scratch-path "${SCRATCH}"

BIN=$(find "${SCRATCH}/out/Products" -maxdepth 2 -type f -name "DailyTaskWidget" ! -path "*.dSYM/*" | head -1)
if [ -z "${BIN}" ] || [ ! -x "${BIN}" ]; then
  echo "找不到小组件可执行文件（${SCRATCH}/out/Products）" >&2
  exit 1
fi
CONST_VALUES=$(find "${SCRATCH}/out/Intermediates.noindex" -name "DailyTaskWidget-primary.swiftconstvalues" | head -1)
if [ -z "${CONST_VALUES}" ] || [ ! -f "${CONST_VALUES}" ]; then
  echo "没有产出 AppIntents 常量值（.swiftconstvalues），小组件按钮会点不动。" >&2
  exit 1
fi

APPEX=".build/ZenDayWidget.appex"
echo "→ 组装 ${APPEX}"
rm -rf "${APPEX}"
mkdir -p "${APPEX}/Contents/MacOS" "${APPEX}/Contents/Resources"
cp "${BIN}" "${APPEX}/Contents/MacOS/ZenDayWidget"
cp Support/WidgetInfo.plist "${APPEX}/Contents/Info.plist"

echo "→ 生成交互按钮的元数据（AppIntents）"
META_DIR="${SCRATCH}/metadata"
rm -rf "${META_DIR}"
mkdir -p "${META_DIR}"
SOURCE_LIST="${SCRATCH}/sources.txt"
printf '%s\n' \
  "$PWD/Sources/DailyTaskWidget/ZenDayWidgetBundle.swift" \
  "$PWD/Sources/DailyTaskWidget/ZenDayWidgetData.swift" \
  "$PWD/Sources/DailyTaskWidget/ZenDayWidgetViews.swift" > "${SOURCE_LIST}"
CV_LIST="${SCRATCH}/const-values.txt"
printf '%s\n' "${CONST_VALUES}" > "${CV_LIST}"
ARCH=$(uname -m)
XCODE_VERSION=$(/usr/libexec/PlistBuddy -c "Print :ProductBuildVersion" "/Applications/Xcode.app/Contents/Version.plist")
"${XPROCESSOR}" \
  --toolchain-dir "${XTOOLCHAIN}" \
  --module-name DailyTaskWidget \
  --sdk-root "${XSDK}" \
  --xcode-version "${XCODE_VERSION}" \
  --platform-family macOS \
  --deployment-target 14.0 \
  --target-triple "${ARCH}-apple-macos14.0" \
  --bundle-identifier com.jin.dailytask.widget \
  --binary-file "${BIN}" \
  --output "${META_DIR}" \
  --source-file-list "${SOURCE_LIST}" \
  --swift-const-vals-list "${CV_LIST}" \
  --force 2>&1 | grep -v "^$" || true
if [ ! -d "${META_DIR}/Metadata.appintents" ]; then
  echo "AppIntents 元数据没生成出来，交互按钮不会生效。" >&2
  exit 1
fi
cp -R "${META_DIR}/Metadata.appintents" "${APPEX}/Contents/Resources/Metadata.appintents"

echo "→ 签名小组件"
IDENTITY="DailyTask Dev"
if security find-certificate -c "${IDENTITY}" >/dev/null 2>&1; then
  if ! codesign --force --sign "${IDENTITY}" --keychain "$HOME/Library/Keychains/login.keychain-db" \
      --entitlements Support/Widget.entitlements "${APPEX}"; then
    echo "固定证书签名失败，退回 ad-hoc。" >&2
    codesign --force --sign - --entitlements Support/Widget.entitlements "${APPEX}"
  fi
else
  codesign --force --sign - --entitlements Support/Widget.entitlements "${APPEX}"
fi

echo "完成：${APPEX}"
