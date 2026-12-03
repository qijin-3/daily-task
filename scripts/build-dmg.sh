#!/usr/bin/env bash
# 打成可下载的 dmg：里面是 DailyTask.app 和一个「应用程序」快捷方式。
# 用法：scripts/build-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)
STAGE=".build/dmg-stage"
DMG=".build/DailyTask-${VERSION}.dmg"

scripts/build-app.sh release

rm -rf "${STAGE}" "${DMG}"
mkdir -p "${STAGE}"
cp -R ".build/DailyTask.app" "${STAGE}/"
ln -s /Applications "${STAGE}/Applications"

hdiutil create -volname "DailyTask ${VERSION}" -srcfolder "${STAGE}" -ov -format UDZO "${DMG}" >/dev/null
rm -rf "${STAGE}"

echo "完成：${DMG}"
