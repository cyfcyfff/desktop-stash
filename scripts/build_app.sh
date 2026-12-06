#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="桌面收纳"
BUNDLE_ID="com.zjj.desktopstash"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
ICON_WORK_DIR="$ROOT_DIR/temp/iconbuild"

cleanup() {
    rm -rf "$ICON_WORK_DIR"
    rmdir "$ROOT_DIR/temp" 2>/dev/null || true
}
trap cleanup EXIT

cd "$ROOT_DIR"

echo "1/4 编译 Release 二进制..."
swift build -c release --product DesktopStashApp
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/DesktopStashApp"

if [ ! -x "$BIN_PATH" ]; then
    echo "错误: 未找到可执行产物 $BIN_PATH" >&2
    exit 1
fi

echo "2/4 生成应用图标 AppIcon.icns..."
rm -rf "$ICON_WORK_DIR"
mkdir -p "$ICON_WORK_DIR/AppIcon.iconset"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICON_WORK_DIR/AppIcon.iconset"
iconutil -c icns "$ICON_WORK_DIR/AppIcon.iconset" -o "$ICON_WORK_DIR/AppIcon.icns"

echo "3/4 组装 $APP_NAME.app 目录结构..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/DesktopStashApp"
chmod +x "$APP_DIR/Contents/MacOS/DesktopStashApp"
cp "$ICON_WORK_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>DesktopStashApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "4/4 本地签名并校验应用包..."
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "✅ 打包完成: $APP_DIR"
