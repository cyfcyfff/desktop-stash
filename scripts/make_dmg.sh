#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="桌面收纳"
VERSION="1.1.0"
APP_DIR="$ROOT_DIR/dist/$APP_NAME.app"
OUT="$ROOT_DIR/dist/DesktopStash-${VERSION}-arm64.dmg"
STAGING="$(mktemp -d)"

cleanup() {
    rm -rf "$STAGING"
}
trap cleanup EXIT

if [ ! -d "$APP_DIR" ]; then
    echo "错误: 未找到 $APP_DIR，请先运行 scripts/build_app.sh" >&2
    exit 1
fi

rm -f "$OUT"
mkdir -p "$ROOT_DIR/dist"
cp -R "$APP_DIR" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING" \
    -ov \
    -format UDZO \
    "$OUT"

echo "✅ DMG 已生成: $OUT"
