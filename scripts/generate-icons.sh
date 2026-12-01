#!/bin/bash
# Reproducible app/Finder/menu-bar artwork from approved app artwork and the CoreGraphics menu-bar template.
set -euo pipefail
cd "$(dirname "$0")/.."
ICON_OUTPUT="${1:-Resources/Icons}"
mkdir -p "$ICON_OUTPUT"
swift Packaging/Icons/GenerateIcons.swift "$ICON_OUTPUT"

# 图标是扁平插画，256 色量化后肉眼无差异（PSNR > 43 dB），
# 1024px 单张从约 800KB 降到约 95KB。仅在装有 ImageMagick 时启用。
MAGICK_BIN="$(command -v magick 2>/dev/null || true)"
# launchd 调起的构建进程 PATH 很精简，找不到时回退 Homebrew 常见位置。
if [[ -z "$MAGICK_BIN" && -x /opt/homebrew/bin/magick ]]; then MAGICK_BIN=/opt/homebrew/bin/magick; fi
if [[ -n "${MAGICK_BIN:-}" && -x "$MAGICK_BIN" ]]; then
  for PNG in "$ICON_OUTPUT"/AppIcon.iconset/*.png "$ICON_OUTPUT"/FinderIcon.iconset/*.png; do
    [[ -f "$PNG" ]] || continue
    "$MAGICK_BIN" "$PNG" -colors 256 -define png:compression-level=9 "$PNG.tmp.png" && mv "$PNG.tmp.png" "$PNG"
  done
fi

for ICON_NAME in AppIcon FinderIcon; do
  iconutil -c icns "$ICON_OUTPUT/$ICON_NAME.iconset" -o "$ICON_OUTPUT/$ICON_NAME.icns"
done
