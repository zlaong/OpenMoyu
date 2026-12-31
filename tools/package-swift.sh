#!/usr/bin/env bash
# 编译 Swift 原生版 OpenMoyu.app（默认 universal：同时包含 Apple Silicon arm64 与 Intel x86_64）。
set -euo pipefail

APP_NAME="OpenMoyu"
DISPLAY_NAME="OpenMoyu"
BUNDLE_ID="com.zlaong.openmoyu.swift"
VERSION="0.2.0"
TARGET_ARCH="${TARGET_ARCH:-universal}"
MIN_MACOS="14.0"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist/$APP_NAME.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

if [ ! -d "$ROOT/assets/swift/media" ] || [ ! -f "$ROOT/assets/swift/skins.json" ]; then
  echo "缺少 assets/swift：先执行 python3 tools/build-swift-assets.py" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources/assets/swift"

SOURCES=()
for f in "$ROOT"/swift/Sources/*.swift; do SOURCES+=("$f"); done

compile_arch() {
  local arch="$1" out="$2"
  xcrun swiftc \
    -swift-version 5 -O \
    -target "${arch}-apple-macos${MIN_MACOS}" \
    -sdk "$SDK" \
    -framework AppKit -framework SwiftUI -framework AVFoundation -framework QuartzCore -framework CoreMedia -framework Metal -framework CoreVideo -framework WebKit \
    "${SOURCES[@]}" \
    -o "$out"
}

BIN="$OUT/Contents/MacOS/$APP_NAME"
if [ "$TARGET_ARCH" = "universal" ] || [ "$TARGET_ARCH" = "universal2" ]; then
  TMP_BIN="$(mktemp -d)"
  compile_arch arm64 "$TMP_BIN/OpenMoyu-arm64"
  compile_arch x86_64 "$TMP_BIN/OpenMoyu-x86_64"
  lipo -create "$TMP_BIN/OpenMoyu-arm64" "$TMP_BIN/OpenMoyu-x86_64" -output "$BIN"
  rm -rf "$TMP_BIN"
else
  compile_arch "$TARGET_ARCH" "$BIN"
fi

cp "$ROOT/assets/icon/AppIcon.icns" "$OUT/Contents/Resources/AppIcon.icns"
cp "$ROOT/assets/swift/skins.json" "$OUT/Contents/Resources/assets/swift/skins.json"
cp -R "$ROOT/assets/swift/media" "$OUT/Contents/Resources/assets/swift/media"
if [ -d "$ROOT/assets/avatars" ]; then
  mkdir -p "$OUT/Contents/Resources/assets/avatars"
  cp "$ROOT/assets/avatars/"*.png "$OUT/Contents/Resources/assets/avatars/"
  cp "$ROOT/assets/avatars/"*.webp "$OUT/Contents/Resources/assets/avatars/" 2>/dev/null || true
fi
if [ -d "$ROOT/swift/Web" ]; then
  mkdir -p "$OUT/Contents/Resources/web"
  cp -R "$ROOT/swift/Web/"* "$OUT/Contents/Resources/web/"
fi
if [ -f "$ROOT/assets/design/pet.png" ]; then
  mkdir -p "$OUT/Contents/Resources/assets/design"
  cp "$ROOT/assets/design/pet.png" "$OUT/Contents/Resources/assets/design/pet.png"
  cp "$ROOT/assets/design/pet-full.png" "$OUT/Contents/Resources/assets/design/pet-full.png"
fi

cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${DISPLAY_NAME}</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleExecutable</key><string>${APP_NAME}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key><true/>
  </dict>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$OUT" >/dev/null 2>&1
xattr -dr com.apple.quarantine "$OUT" 2>/dev/null || true
echo "built $OUT"
