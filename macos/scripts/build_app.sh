#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
swift build -c release

APP_DIR="dist/gCosmos.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp .build/release/gCosmos "$APP_DIR/Contents/MacOS/gCosmos"

swift ./scripts/generate_icon.swift
if command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns Assets/AppIcon.iconset -o "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>gCosmos</string>
  <key>CFBundleDisplayName</key>
  <string>gCosmos</string>
  <key>CFBundleIdentifier</key>
  <string>dev.gcosmos.macos</string>
  <key>CFBundleVersion</key>
  <string>0.4.3</string>
  <key>CFBundleShortVersionString</key>
  <string>0.4.3</string>
  <key>CFBundleExecutable</key>
  <string>gCosmos</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

echo "Built $APP_DIR"
