#!/bin/bash
# 生成 Mublock 应用图标：Resources/AppIcon-1024.png 与 Resources/AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."

OUT_DIR="build/icon"
mkdir -p "$OUT_DIR" Resources

echo "==> 编译图标渲染器"
swiftc -O -o "$OUT_DIR/icon-renderer" scripts/icon/main.swift

echo "==> 渲染 1024px 主图"
"$OUT_DIR/icon-renderer" "Resources/AppIcon-1024.png"

echo "==> 生成 iconset"
ICONSET="$OUT_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
SRC="Resources/AppIcon-1024.png"
for spec in "16 icon_16x16" "32 icon_16x16@2x" "32 icon_32x32" "64 icon_32x32@2x" \
            "128 icon_128x128" "256 icon_128x128@2x" "256 icon_256x256" \
            "512 icon_256x256@2x" "512 icon_512x512" "1024 icon_512x512@2x"; do
  set -- $spec
  sips -z "$1" "$1" "$SRC" --out "$ICONSET/$2.png" >/dev/null
done

# 小尺寸版本单独用 1024 等比缩放会糊，这里直接缩放得到，符合常规做法
echo "==> 打包 icns"
iconutil -c icns "$ICONSET" -o "Resources/AppIcon.icns"
ls -lh "Resources/AppIcon-1024.png" "Resources/AppIcon.icns"
