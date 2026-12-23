#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="工作区管理器 Pro"
BUNDLE_ID="com.yangfan.workspacemanager.pro"
VERSION="${1:-${APP_VERSION:-1.1.1}}"
VERSION="${VERSION#v}"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_PATH="$DIST_DIR/WorkspaceManagerPro-v${VERSION}-macOS-universal.dmg"

echo "==> Running automated test suites..."
swift run --build-system native WorkspaceManagerCoreTestRunner

echo "==> Building Release universal binary (arm64 + x86_64) for macOS 13.0+..."
swift build --build-system native -c release --product WorkspaceManagerPro --arch arm64
swift build --build-system native -c release --product WorkspaceManagerPro --arch x86_64

ARM_BIN="$ROOT_DIR/.build/arm64-apple-macosx/release/WorkspaceManagerPro"
X64_BIN="$ROOT_DIR/.build/x86_64-apple-macosx/release/WorkspaceManagerPro"

if [ ! -f "$ARM_BIN" ] || [ ! -f "$X64_BIN" ]; then
  echo "Error: Missing architecture binary ($ARM_BIN or $X64_BIN)"
  exit 1
fi

rm -rf "$APP_BUNDLE" "$DIST_DIR"/WorkspaceManagerPro*-macOS-universal.dmg
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

lipo -create "$ARM_BIN" "$X64_BIN" -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

if [ -f "$ROOT_DIR/Resources/app_icon.icns" ]; then
  cp "$ROOT_DIR/Resources/app_icon.icns" "$APP_BUNDLE/Contents/Resources/app_icon.icns"
fi
if [ -f "$ROOT_DIR/Resources/mermaid.min.js" ]; then
  cp "$ROOT_DIR/Resources/mermaid.min.js" "$APP_BUNDLE/Contents/Resources/mermaid.min.js"
fi
if [ -d "$ROOT_DIR/Resources/katex" ]; then
  cp -R "$ROOT_DIR/Resources/katex" "$APP_BUNDLE/Contents/Resources/katex"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>app_icon.icns</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Verifying universal architectures..."
file "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

echo "==> Creating DMG..."
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
cp -R "$APP_BUNDLE" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"

echo "==> Done!"
ls -lh "$APP_BUNDLE/Contents/MacOS/$APP_NAME" "$DMG_PATH"
