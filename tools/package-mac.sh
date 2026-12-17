#!/usr/bin/env bash
# 在 macOS 上打包 OpenCodePet.app。
# 依赖：已在本目录执行过 npm install（node_modules/electron/dist/Electron.app 存在），
#       assets/anims 与 assets/skins 已生成。
set -euo pipefail

APP_NAME="OpenCodePet"
DISPLAY_NAME="OpenCode 桌宠"
BUNDLE_ID="com.zlaong.opencodepet"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(/usr/local/bin/node -p "require('$ROOT/package.json').version" 2>/dev/null || node -p "require('$ROOT/package.json').version" 2>/dev/null || echo 0.2.0)"
ELECTRON_APP="${ELECTRON_APP:-$ROOT/node_modules/electron/dist/Electron.app}"
OUT="$ROOT/dist/$APP_NAME.app"

if [ ! -d "$ELECTRON_APP" ]; then
  echo "找不到 Electron.app：$ELECTRON_APP" >&2
  exit 1
fi
if [ ! -d "$ROOT/assets/anims" ] || [ ! -d "$ROOT/assets/skins" ]; then
  echo "缺少动画素材：请先生成 assets/anims 与 assets/skins" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$ROOT/dist"
cp -R "$ELECTRON_APP" "$OUT"
rm -f "$OUT/Contents/Resources/default_app.asar"

APPDIR="$OUT/Contents/Resources/app"
mkdir -p "$APPDIR"
cp "$ROOT/main.js" "$ROOT/preload.js" "$ROOT/package.json" "$ROOT/README.md" "$ROOT/THIRD_PARTY_NOTICES.md" "$APPDIR/"
cp -R "$ROOT/renderer" "$ROOT/assets" "$APPDIR/"

# 把可执行文件从 Electron 改名为 OpenCodePet，方便在活动监视器/进程列表里识别
mv "$OUT/Contents/MacOS/Electron" "$OUT/Contents/MacOS/$APP_NAME"

plist_set_in() {
  local plist="$1" key="$2" value="$3" type="$4"
  /usr/libexec/PlistBuddy -c "Set :$key $value" "$plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :$key $type $value" "$plist"
}

# 同步重命名 Helper 进程，避免活动监视器里还显示 Electron Helper
rename_helper() {
  local suffix="$1" id_suffix="$2"
  local old_app="$OUT/Contents/Frameworks/Electron${suffix}.app"
  local new_app="$OUT/Contents/Frameworks/${APP_NAME}${suffix}.app"
  [ -d "$old_app" ] || return 0
  mv "$old_app" "$new_app"
  local old_exe="$new_app/Contents/MacOS/Electron${suffix}"
  local new_exe="$new_app/Contents/MacOS/${APP_NAME}${suffix}"
  [ -f "$old_exe" ] && mv "$old_exe" "$new_exe"
  local hplist="$new_app/Contents/Info.plist"
  plist_set_in "$hplist" CFBundleName "${APP_NAME}${suffix}" string
  plist_set_in "$hplist" CFBundleDisplayName "${DISPLAY_NAME}${suffix}" string
  plist_set_in "$hplist" CFBundleExecutable "${APP_NAME}${suffix}" string
  plist_set_in "$hplist" CFBundleIdentifier "${BUNDLE_ID}.${id_suffix}" string
}
rename_helper " Helper" "helper"
rename_helper " Helper (GPU)" "helper.gpu"
rename_helper " Helper (Renderer)" "helper.renderer"
rename_helper " Helper (Plugin)" "helper.plugin"

PLIST="$OUT/Contents/Info.plist"
plist_set() {
  local key="$1" value="$2" type="$3"
  plist_set_in "$PLIST" "$key" "$value" "$type"
}
plist_set CFBundleName "$APP_NAME" string
plist_set CFBundleDisplayName "$DISPLAY_NAME" string
plist_set CFBundleIdentifier "$BUNDLE_ID" string
plist_set CFBundleExecutable "$APP_NAME" string
plist_set CFBundleShortVersionString "$VERSION" string
plist_set CFBundleVersion "$VERSION" string
plist_set LSUIElement true bool
plist_set LSApplicationCategoryType "public.app-category.utilities" string

codesign --force --deep --sign - "$OUT" >/dev/null 2>&1
xattr -dr com.apple.quarantine "$OUT" 2>/dev/null || true
echo "built $OUT"
