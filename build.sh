#!/bin/bash
set -e

# ============================================================
#  Fan Control — 纯原生 macOS 构建脚本（无 Flutter 依赖）
# ============================================================

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="$PROJECT_DIR/Source"
RESOURCES_DIR="$PROJECT_DIR/Resources"

if [ "$1" == "simulate" ]; then
  BUILD_DIR="$PROJECT_DIR/build/sim"
else
  BUILD_DIR="$PROJECT_DIR/build/release"
fi

APP_BUNDLE="$BUILD_DIR/FanControl.app"
SDK_PATH=$(xcrun --show-sdk-path)

APP_NAME="FanControl"
APP_DISPLAY_NAME="Fan Control"
BUNDLE_ID="com.fancontrol.fanControl"
DEPLOYMENT_TARGET="12.0"
VERSION="2.0.2"

# DMG/PKG output
PKG_DIR="$PROJECT_DIR/build/pkg"
PKG_OUTPUT="$PKG_DIR/FanControl-${VERSION}.pkg"

echo "=== Building $APP_DISPLAY_NAME v$VERSION (Native, no Flutter) ==="

SIMULATE_FLAG=""
if [ "$1" == "simulate" ]; then
  SIMULATE_FLAG="-DSIMULATE"
  echo ">> 模拟模式已启用 (SIMULATE)"
fi

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/bin"

# Step 1: Compile main app Swift files
echo ">> Compiling Swift sources..."
SWIFT_FILES=(
  "$SOURCE_DIR/main.swift"
  "$SOURCE_DIR/AppDelegate.swift"
  "$SOURCE_DIR/SMCBridge.swift"
  "$SOURCE_DIR/AppTheme.swift"
  "$SOURCE_DIR/SteplessSlider.swift"
  "$SOURCE_DIR/DialView.swift"
  "$SOURCE_DIR/FanCardView.swift"
  "$SOURCE_DIR/MainViewController.swift"
  "$SOURCE_DIR/L10n.swift"
)

swiftc \
  -target arm64-apple-macosx$DEPLOYMENT_TARGET \
  -sdk "$SDK_PATH" \
  $SIMULATE_FLAG \
  ${SWIFT_FILES[@]} \
  -framework Cocoa \
  -framework IOKit \
  -framework Foundation \
  -framework CoreGraphics \
  -framework QuartzCore \
  -o "$BUILD_DIR/bin/$APP_NAME" \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  2>&1

echo ">> Main app compiled!"

# Step 2: Compile SMC helper tool (runs as root via osascript)
echo ">> Compiling SMC helper tool..."
swiftc \
  -target arm64-apple-macosx$DEPLOYMENT_TARGET \
  -sdk "$SDK_PATH" \
  "$SOURCE_DIR/smc_helper.swift" \
  -framework IOKit \
  -framework Foundation \
  -o "$BUILD_DIR/bin/smc_helper" \
  2>&1

echo ">> SMC helper compiled!"

# Step 3: Create app bundle
echo ">> Creating app bundle..."
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Helpers"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/bin/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$BUILD_DIR/bin/smc_helper" "$APP_BUNDLE/Contents/Helpers/smc_helper"
chmod +x "$APP_BUNDLE/Contents/Helpers/smc_helper"

# Step 4: Generate app icon from PNG assets
echo ">> Generating app icon..."
ICONSET_DIR="$RESOURCES_DIR/Assets.xcassets/AppIcon.appiconset"
ICONTMP="$BUILD_DIR/icon.iconset"
mkdir -p "$ICONTMP"
cp "$ICONSET_DIR/icon_16x16.png" "$ICONTMP/icon_16x16.png"
cp "$ICONSET_DIR/icon_32x32.png" "$ICONTMP/icon_16x16@2x.png"
cp "$ICONSET_DIR/icon_32x32.png" "$ICONTMP/icon_32x32.png"
cp "$ICONSET_DIR/icon_64x64.png" "$ICONTMP/icon_32x32@2x.png"
cp "$ICONSET_DIR/icon_128x128.png" "$ICONTMP/icon_128x128.png"
cp "$ICONSET_DIR/icon_256x256.png" "$ICONTMP/icon_128x128@2x.png"
cp "$ICONSET_DIR/icon_256x256.png" "$ICONTMP/icon_256x256.png"
cp "$ICONSET_DIR/icon_512x512.png" "$ICONTMP/icon_256x256@2x.png"
cp "$ICONSET_DIR/icon_512x512.png" "$ICONTMP/icon_512x512.png"
cp "$ICONSET_DIR/icon_1024x1024.png" "$ICONTMP/icon_512x512@2x.png"

ICONUTIL_OUTPUT="$APP_BUNDLE/Contents/Resources/AppIcon.icns"
iconutil -c icns "$ICONTMP" -o "$ICONUTIL_OUTPUT" 2>&1 || echo "Warning: iconutil failed, continuing without icon"

# Step 5: Create Info.plist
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

# Step 5.5: Copy localization resources
echo ">> Copying localization resources..."
mkdir -p "$APP_BUNDLE/Contents/Resources/zh-Hans.lproj"
mkdir -p "$APP_BUNDLE/Contents/Resources/en.lproj"
cp "$RESOURCES_DIR/zh-Hans.lproj/Localizable.strings" "$APP_BUNDLE/Contents/Resources/zh-Hans.lproj/Localizable.strings"
cp "$RESOURCES_DIR/en.lproj/Localizable.strings" "$APP_BUNDLE/Contents/Resources/en.lproj/Localizable.strings"

# Step 6: Code-sign with entitlements
echo ">> Code-signing..."
ENTITLEMENTS="$SOURCE_DIR/Release.entitlements"

codesign --sign - --force \
  "$APP_BUNDLE/Contents/Helpers/smc_helper" 2>&1

codesign --sign - --force --entitlements "$ENTITLEMENTS" \
  "$APP_BUNDLE" 2>&1

echo ">> Verifying code signature..."
codesign --verify --verbose=2 "$APP_BUNDLE" 2>&1

echo ""
echo "=== App bundle built and signed successfully! ==="
echo "Location: $APP_BUNDLE"

# Step 7: Create installer package
echo ""
echo ">> Creating installer package..."
rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"
pkgbuild --component "$APP_BUNDLE" --install-location /Applications "$PKG_OUTPUT" 2>&1
xattr -cr "$PKG_OUTPUT" 2>/dev/null || true

echo ""
echo "============================================"
echo "  Build Complete! (Native, no Flutter)"
echo "============================================"
echo ""
echo "  App:   $APP_BUNDLE"
echo "  Pkg:   $PKG_OUTPUT"
echo ""
