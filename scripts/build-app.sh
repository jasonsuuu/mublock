#!/bin/bash
# 构建 mublock GUI 应用包：build/Mublock.app
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/Mublock.app"
EXTRA_FLAGS="${SWIFT_BUILD_FLAGS:-}"

echo "==> 编译 mublock (CLI) 与 MublockApp (GUI) [$CONFIG]"
swift build $EXTRA_FLAGS -c "$CONFIG" --product mublock
swift build $EXTRA_FLAGS -c "$CONFIG" --product MublockApp
BIN_DIR="$(swift build $EXTRA_FLAGS -c "$CONFIG" --show-bin-path)"

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN_DIR/MublockApp" "$APP/Contents/MacOS/Mublock"
cp "$BIN_DIR/mublock" "$APP/Contents/Helpers/mublock"

if [ ! -f "Resources/AppIcon.icns" ]; then
  echo "==> 缺少图标，先生成 Resources/AppIcon.icns"
  ./scripts/make-icon.sh
fi
cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>Mublock</string>
    <key>CFBundleIdentifier</key>
    <string>local.mublock.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>mublock</string>
    <key>CFBundleDisplayName</key>
    <string>mublock</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>3.0.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc 签名"
codesign --force --sign - "$APP/Contents/Helpers/mublock" >/dev/null 2>&1 || true
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "==> 完成：$APP"
du -sh "$APP"
