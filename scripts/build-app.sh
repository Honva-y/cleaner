#!/bin/bash
# 构建余格.app（不需要 Xcode，只需 Command Line Tools）
#   scripts/build-app.sh            # release 构建，输出 build/余格.app
#   scripts/build-app.sh --open     # 构建后直接打开
#   scripts/build-app.sh --install  # 构建后复制到 /Applications（启动台里才能看到）
#   两个参数可以一起用，此时打开的是 /Applications 里的副本
#   CODESIGN_IDENTITY="证书名" scripts/build-app.sh   # 指定签名证书，设为 - 强制 ad-hoc
#   ARCHS="arm64 x86_64" scripts/build-app.sh          # 通用版本，同时支持 Apple 芯片和 Intel（默认只编本机架构）
set -euo pipefail
cd "$(dirname "$0")/.."
bash Updates/prepare.sh
# macOS 27 独立命令行工具缺少 SwiftUI 的 State 宏，优先使用本机已有的 26 SDK。
sdk26=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
sparkle=(-Xswiftc -DUSE_SPARKLE -Xswiftc "-F$PWD/.build/sparkle" -Xlinker "-F$PWD/.build/sparkle" -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools && "$(xcrun --show-sdk-version)" == 27.* && -d "$sdk26" ]]; then
    sparkle+=(--sdk "$sdk26")
fi

CONFIG=release
APP_NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" Resources/Info.plist)
APP="build/$APP_NAME.app"
INSTALL_DIR=/Applications
# 默认用本机已有的自签名证书
SIGN_IDENTITY="${CODESIGN_IDENTITY:-SnapLite Dev}"
ARCHS="${ARCHS:-$(uname -m)}"

OPEN=0
INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --open) OPEN=1 ;;
    --install) INSTALL=1 ;;
    *) echo "未知参数：$arg" >&2; exit 1 ;;
  esac
done

# 每个架构单独编译，再用 lipo 合并（只装 Command Line Tools 也能交叉编译）
BINS=()
for arch in $ARCHS; do
  swift build --build-system native "${sparkle[@]}" -c "$CONFIG" --product Cleaner --arch "$arch"
  BINS+=("$(swift build --build-system native "${sparkle[@]}" -c "$CONFIG" --arch "$arch" --show-bin-path)/Cleaner")
done

# logo 源图或生成脚本有更新时重新生成图标
if [ ! -f Resources/AppIcon.icns ] || [ Resources/AppIcon-source.svg -nt Resources/AppIcon.icns ] \
   || [ scripts/make-icon.swift -nt Resources/AppIcon.icns ]; then
  swift scripts/make-icon.swift Resources/AppIcon-source.svg Resources/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ "${#BINS[@]}" = 1 ]; then
  cp "${BINS[0]}" "$APP/Contents/MacOS/Cleaner"
else
  lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/Cleaner"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Storage.svg "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# 用固定证书签名，系统按“Bundle ID + 证书”识别 App，重新构建后“完全磁盘访问”授权仍然有效。
# 找不到证书时退回 ad-hoc：系统只能按代码哈希识别，每次重新构建都要重新授权。
if [ "$SIGN_IDENTITY" != "-" ] && ! security find-identity -v -p codesigning | grep -qF "\"$SIGN_IDENTITY\""; then
  echo "找不到签名证书“${SIGN_IDENTITY}”，改用 ad-hoc 签名，重新构建后需要重新授予完全磁盘访问权限" >&2
  SIGN_IDENTITY=-
fi
bash Updates/embed.sh "$APP"
codesign --force --sign "$SIGN_IDENTITY" "$APP"

echo "已生成 ${APP}（签名：$([ "$SIGN_IDENTITY" = "-" ] && echo ad-hoc || echo "$SIGN_IDENTITY")，架构：${ARCHS}）"

if [ "$INSTALL" = 1 ]; then
  TARGET="$INSTALL_DIR/$APP_NAME.app"
  PREVIOUS="$INSTALL_DIR/Cleaner.app"
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  if [ -e "$TARGET" ]; then
    if [ -e "$PREVIOUS" ]; then
      echo "同时存在 $TARGET 和 $PREVIOUS，请先确认要替换的应用" >&2
      exit 1
    fi
    PREVIOUS="$TARGET"
  fi
  if [ -e "$PREVIOUS" ] &&
     [ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$PREVIOUS/Contents/Info.plist")" != "com.cleaner.app" ]; then
    echo "应用标识不匹配，跳过替换：$PREVIOUS" >&2
    exit 1
  fi

  STAGING=$(mktemp -d "$INSTALL_DIR/.cleaner-install.XXXXXXXX")
  trap 'rm -rf "$STAGING"' EXIT
  ditto "$APP" "$STAGING/$APP_NAME.app"
  codesign --verify --deep --strict "$STAGING/$APP_NAME.app"

  if pgrep -xq Cleaner; then
    osascript -e 'quit app id "com.cleaner.app"'
    for attempt in {1..20}; do
      pgrep -xq Cleaner || break
      sleep 0.5
    done
    if pgrep -xq Cleaner; then
      echo "余格仍在运行，已中止替换" >&2
      exit 1
    fi
  fi

  BACKUP=""
  if [ -e "$PREVIOUS" ]; then
    BACKUP_ROOT="$HOME/Library/Application Support/Cleaner-reinstall-backups"
    mkdir -p "$BACKUP_ROOT"
    BACKUP_DIR=$(mktemp -d "$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S).XXXXXXXX")
    BACKUP="$BACKUP_DIR/${PREVIOUS##*/}.backup"
    # 保留原 Bundle ID 下的设置，以及原目录里的历史、自定义规则和操作日志。
    for path in "Application Support/Cleaner" "Logs/Cleaner" "Preferences/com.cleaner.app.plist" \
      "Saved Application State/com.cleaner.app.savedState"; do
      if [ -e "$HOME/Library/$path" ]; then
        ditto "$HOME/Library/$path" "$BACKUP_DIR/Data/Library/$path"
      fi
    done
    "$LSREGISTER" -u "$PREVIOUS"
    if ! mv "$PREVIOUS" "$BACKUP"; then
      "$LSREGISTER" -f "$PREVIOUS"
      exit 1
    fi
  fi
  if ! mv "$STAGING/$APP_NAME.app" "$TARGET"; then
    if [ -n "$BACKUP" ]; then
      mv "$BACKUP" "$PREVIOUS"
      "$LSREGISTER" -f "$PREVIOUS"
    fi
    exit 1
  fi
  if [ -n "$BACKUP" ]; then
    echo "旧应用已备份到 $BACKUP"
  fi
  "$LSREGISTER" -f "$TARGET"
  APP="$TARGET"
  echo "已安装到 $APP"
fi

if [ "$OPEN" = 1 ]; then
  open "$APP"
fi
