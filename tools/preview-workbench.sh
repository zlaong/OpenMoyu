#!/usr/bin/env bash
# 工作台所见即所得快速预览：
#   tools/preview-workbench.sh today          # 渲染今日页到 dist/preview/today.png
#   tools/preview-workbench.sh sessions       # 会话复盘页
#   tools/preview-workbench.sh style          # 角色与播报页
#   tools/preview-workbench.sh menubar        # 菜单栏下拉面板
#   tools/preview-workbench.sh petmenu        # 桌宠右键菜单
#   tools/preview-workbench.sh roles          # 桌宠切换角色子菜单
#   tools/preview-workbench.sh today --empty  # 空数据场景
#   tools/preview-workbench.sh today --watch  # 监听源码保存自动重渲染
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-today}"
shift || true
DEMO="active"
OUT=""
WATCH=0
NOBUILD=0
for arg in "$@"; do
  case "$arg" in
    --empty) DEMO="empty" ;;
    --watch) WATCH=1 ;;
    --no-build) NOBUILD=1 ;;
    --out) shift; OUT="${1:-}" ;;
    *) ;;
  esac
done

PREVIEW_APP="$ROOT/dist/OpenMoyuPreview.app"
mkdir -p "$PREVIEW_APP/Contents/MacOS" "$PREVIEW_APP/Contents/Resources" "$ROOT/dist/preview"
# WKWebView 只允许读取 App 内部资源，预览包需要真实文件而不是指向仓库的符号链接
rm -rf "$PREVIEW_APP/Contents/Resources/assets"
mkdir -p "$PREVIEW_APP/Contents/Resources/assets/avatars" "$PREVIEW_APP/Contents/Resources/assets/design"
cp "$ROOT/assets/avatars/"*.webp "$PREVIEW_APP/Contents/Resources/assets/avatars/" 2>/dev/null || true
cp "$ROOT/assets/avatars/"*.png "$PREVIEW_APP/Contents/Resources/assets/avatars/" 2>/dev/null || true
cp "$ROOT/assets/design/pet.png" "$PREVIEW_APP/Contents/Resources/assets/design/pet.png" 2>/dev/null || true
cp "$ROOT/assets/design/pet-full.png" "$PREVIEW_APP/Contents/Resources/assets/design/pet-full.png" 2>/dev/null || true
rm -rf "$PREVIEW_APP/Contents/Resources/web"
mkdir -p "$PREVIEW_APP/Contents/Resources/web"
cp -R "$ROOT/swift/Web/"* "$PREVIEW_APP/Contents/Resources/web/"
cat > "$PREVIEW_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>OpenMoyuPreview</string>
  <key>CFBundleIdentifier</key><string>com.zlaong.openmoyu.preview</string>
  <key>CFBundleExecutable</key><string>OpenMoyu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict>
</plist>
PLIST

build_preview() {
  local start=$(date +%s)
  local sdk=$(xcrun --sdk macosx --show-sdk-path)
  local sources=()
  for f in "$ROOT"/swift/Sources/*.swift; do sources+=("$f"); done
  xcrun swiftc -swift-version 5 -Onone -D PREVIEW \
    -target "arm64-apple-macos14.0" -sdk "$sdk" \
    -framework AppKit -framework SwiftUI -framework AVFoundation -framework QuartzCore -framework CoreMedia -framework Metal -framework CoreVideo -framework WebKit \
    "${sources[@]}" -o "$PREVIEW_APP/Contents/MacOS/OpenMoyu"
  echo "compiled in $(( $(date +%s) - start ))s"
}

render_once() {
  local panel=""
  local page="$TARGET"
  case "$TARGET" in
    menubar|petmenu|roles) panel="$TARGET"; page="today" ;;
  esac
  if [ -z "$OUT" ]; then
    if [ -n "$panel" ]; then OUT="$ROOT/dist/preview/$panel.png"; else OUT="$ROOT/dist/preview/$page.png"; fi
  fi
  rm -f "$OUT"
  pkill -f "OpenMoyuPreview.app/Contents/MacOS/OpenMoyu" 2>/dev/null || true
  local envargs=(
    --env "OPENMOYU_PREVIEW_PAGE=$page"
    --env "OPENMOYU_PREVIEW_DEMO=$DEMO"
    --env "OPENMOYU_PREVIEW_SHOT=$OUT"
  )
  if [ -n "$panel" ]; then
    envargs+=(--env "OPENMOYU_PREVIEW_PANEL=$panel")
  fi
  open -n "${envargs[@]}" "$PREVIEW_APP"
  local i=0
  while [ ! -f "$OUT" ] && [ $i -lt 80 ]; do sleep 0.1; i=$((i + 1)); done
  pkill -f "OpenMoyuPreview.app/Contents/MacOS/OpenMoyu" 2>/dev/null || true
  if [ -f "$OUT" ]; then
    echo "$OUT"
  else
    echo "preview failed: no screenshot produced" >&2
    exit 1
  fi
}

if [ "$NOBUILD" = "0" ]; then build_preview; fi
render_once
if [ "$WATCH" = "1" ]; then
  echo "watching swift/Sources, Ctrl+C to stop…"
  stamp=$(mktemp)
  find "$ROOT/swift/Sources" -name '*.swift' -exec stat -f '%m %N' {} \; > "$stamp"
  while true; do
    sleep 0.7
    cur=$(mktemp)
    find "$ROOT/swift/Sources" -name '*.swift' -exec stat -f '%m %N' {} \; > "$cur"
    if ! cmp -s "$stamp" "$cur"; then
      mv "$cur" "$stamp"
      if build_preview; then render_once || true; fi
    else
      rm -f "$cur"
    fi
  done
fi
