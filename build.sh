#!/bin/bash
set -e

# ============================================================
#  Fan Control — Rust (egui) 构建脚本
#  构建双二进制并打包 FanControl.app + 安装包
#
#  用法:
#    ./build.sh            # release 构建 + .app + pkg
#    ./build.sh simulate   # debug 构建, 以 --simulate 运行
# ============================================================

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$PROJECT_DIR/rust-app"
RESOURCES_DIR="$PROJECT_DIR/Resources"

# cargo 通常不在默认 PATH 中
if ! command -v cargo >/dev/null 2>&1; then
  export PATH="$HOME/.cargo/bin:$PATH"
fi
command -v cargo >/dev/null 2>&1 || { echo "error: cargo not found (install rustup first)"; exit 1; }

MODE="${1:-release}"
VERSION="3.0.0"
APP_NAME="FanControl"
APP_DISPLAY_NAME="Fan Control"
BUNDLE_ID="com.fancontrol.fanControl"
DEPLOYMENT_TARGET="12.0"

BUILD_DIR="$PROJECT_DIR/build/release"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
PKG_DIR="$PROJECT_DIR/build/pkg"
PKG_OUTPUT="$PKG_DIR/$APP_NAME-$VERSION.pkg"

echo "=== Building $APP_DISPLAY_NAME v$VERSION (Rust + egui) ==="

# 模拟模式: debug 构建后直接运行
if [ "$MODE" == "simulate" ]; then
  echo ">> Debug build (simulate mode)"
  (cd "$APP_DIR" && cargo build)
  exec "$APP_DIR/target/debug/$APP_NAME" --simulate
fi

echo ">> cargo build --release ..."
(cd "$APP_DIR" && cargo build --release)

BIN_APP="$APP_DIR/target/release/$APP_NAME"
BIN_HELPER="$APP_DIR/target/release/fan-control-helper"
[ -x "$BIN_APP" ]    || { echo "error: $BIN_APP not found"; exit 1; }
[ -x "$BIN_HELPER" ] || { echo "error: $BIN_HELPER not found"; exit 1; }

# ------------------------------------------------------------
# App bundle
# ------------------------------------------------------------
echo ">> Creating app bundle ..."
rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Helpers" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_APP" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$BIN_HELPER" "$APP_BUNDLE/Contents/Helpers/fan-control-helper"
chmod +x "$APP_BUNDLE/Contents/Helpers/fan-control-helper"

# 图标: PNG -> icns
echo ">> Generating app icon ..."
ICONSET_DIR="$RESOURCES_DIR/Assets.xcassets/AppIcon.appiconset"
ICONTMP="$BUILD_DIR/icon.iconset"
mkdir -p "$ICONTMP"
cp "$ICONSET_DIR/icon_16x16.png"     "$ICONTMP/icon_16x16.png"
cp "$ICONSET_DIR/icon_32x32.png"     "$ICONTMP/icon_16x16@2x.png"
cp "$ICONSET_DIR/icon_32x32.png"     "$ICONTMP/icon_32x32.png"
cp "$ICONSET_DIR/icon_64x64.png"     "$ICONTMP/icon_32x32@2x.png"
cp "$ICONSET_DIR/icon_128x128.png"   "$ICONTMP/icon_128x128.png"
cp "$ICONSET_DIR/icon_256x256.png"   "$ICONTMP/icon_128x128@2x.png"
cp "$ICONSET_DIR/icon_256x256.png"   "$ICONTMP/icon_256x256.png"
cp "$ICONSET_DIR/icon_512x512.png"   "$ICONTMP/icon_256x256@2x.png"
cp "$ICONSET_DIR/icon_512x512.png"   "$ICONTMP/icon_512x512.png"
cp "$ICONSET_DIR/icon_1024x1024.png" "$ICONTMP/icon_512x512@2x.png"

iconutil -c icns "$ICONTMP" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" 2>&1 \
  || echo "Warning: iconutil failed, continuing without icon"

# Info.plist
cat > "$APP_BUNDLE/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleExecutable</key>
	<string>${APP_NAME}</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>${APP_DISPLAY_NAME}</string>
	<key>CFBundleDisplayName</key>
	<string>${APP_DISPLAY_NAME}</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>${DEPLOYMENT_TARGET}</string>
	<key>NSHumanReadableCopyright</key>
	<string>Copyright (c) 2026 com.fancontrol. All rights reserved.</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>LSUIElement</key>
	<false/>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
</dict>
</plist>
PLIST

echo "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

# ------------------------------------------------------------
# 签名 (ad-hoc; GUI 与 helper 均无需沙盒/USB 权限)
# ------------------------------------------------------------
echo ">> Code-signing (ad-hoc) ..."
codesign --sign - --force "$APP_BUNDLE/Contents/Helpers/fan-control-helper"
codesign --sign - --force "$APP_BUNDLE"
codesign --verify "$APP_BUNDLE"

echo ""
echo "=== App bundle built successfully! ==="
echo "Location: $APP_BUNDLE"

# ------------------------------------------------------------
# 安装包
# ------------------------------------------------------------
echo ""
echo ">> Creating installer package ..."
rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"
pkgbuild --component "$APP_BUNDLE" --install-location /Applications "$PKG_OUTPUT"
xattr -cr "$PKG_OUTPUT" 2>/dev/null || true

echo ""
echo "============================================"
echo "  Build Complete! (Rust + egui)"
echo "============================================"
echo ""
echo "  App:   $APP_BUNDLE"
echo "  Pkg:   $PKG_OUTPUT"
echo ""
