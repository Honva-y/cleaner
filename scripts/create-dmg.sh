#!/bin/bash
set -euo pipefail
APP="${1:?缺少应用路径}"
DMG="${2:?缺少镜像路径}"
APP_NAME=$(plutil -extract CFBundleName raw "$APP/Contents/Info.plist")
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
# DMG：打开后把余格拖到“应用程序”文件夹
STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT
ditto "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG"
# GitHub 的 macOS 机器上 hdiutil 偶尔报 “资源忙”，失败时重试几次
for attempt in 1 2 3; do
  if hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null; then
    break
  fi
  [ "$attempt" = 3 ] && exit 1
  sleep 5
done
hdiutil verify "$DMG" >/dev/null
