#!/bin/bash
# Build and ad-hoc sign the GM840 Pro Control app bundle.
#
# Requirements:
#   brew install libusb pkg-config
#
# Usage:
#   bash Scripts/build_app.sh
#
# Output:
#   dist/GM840 Pro 灯控.app
#
# This is an ad-hoc build for local/source distribution. It is not
# notarized; macOS Gatekeeper may reject binaries downloaded from the
# internet. Users who clone and build locally do not hit quarantine.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="${APP_NAME:-GM840 Pro 灯控}"
EXECUTABLE_NAME="GM840Control"
BUNDLE_ID="${BUNDLE_ID:-local.gm840.control}"
MARKETING_VERSION="${MARKETING_VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
STAGE="$(mktemp -d)"
TMPAPP="$STAGE/$APP_NAME.app"
trap 'rm -rf "$STAGE"' EXIT

if ! command -v pkg-config >/dev/null 2>&1; then
    echo "缺少 pkg-config，请先执行: brew install libusb pkg-config" >&2
    exit 1
fi
if ! pkg-config --exists libusb-1.0; then
    echo "找不到 libusb-1.0，请先执行: brew install libusb pkg-config" >&2
    exit 1
fi

echo "==> swift build -c release"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/$EXECUTABLE_NAME"
if [ ! -x "$BIN" ]; then
    echo "构建产物不存在: $BIN" >&2
    exit 1
fi

LIBUSB_DIR="$(pkg-config --variable=libdir libusb-1.0)"
LIBUSB_DYLIB="$(find "$LIBUSB_DIR" -maxdepth 1 -name 'libusb-1.0*.dylib' | head -n 1)"
if [ -z "$LIBUSB_DYLIB" ] || [ ! -f "$LIBUSB_DYLIB" ]; then
    echo "找不到 libusb 动态库，目录: $LIBUSB_DIR" >&2
    exit 1
fi

mkdir -p "$TMPAPP/Contents/MacOS" "$TMPAPP/Contents/Frameworks" \
         "$TMPAPP/Contents/Resources/zh-Hans.lproj"
cp "$BIN" "$TMPAPP/Contents/MacOS/$EXECUTABLE_NAME"
cp "$LIBUSB_DYLIB" "$TMPAPP/Contents/Frameworks/libusb-1.0.0.dylib"
cp "$ROOT/assets/AppIcon.icns" "$TMPAPP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/PrivacyInfo.xcprivacy" "$TMPAPP/Contents/Resources/PrivacyInfo.xcprivacy"

cat > "$TMPAPP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<EOF
"CFBundleName" = "$APP_NAME";
"CFBundleDisplayName" = "$APP_NAME";
EOF

cat > "$TMPAPP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>CFBundleShortVersionString</key><string>$MARKETING_VERSION</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleExecutable</key><string>$EXECUTABLE_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleAllowMixedLocalizations</key><true/>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSApplicationSupportsSecureRestorableState</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Xutao Zhang. Unofficial community tool; not affiliated with Newmen.</string>
    <key>CFBundleGetInfoString</key><string>$APP_NAME $MARKETING_VERSION, © 2026 Xutao Zhang. MIT License.</string>
</dict>
</plist>
EOF

plutil -lint "$TMPAPP/Contents/Info.plist" >/dev/null

OLD_LIBUSB="$(otool -L "$TMPAPP/Contents/MacOS/$EXECUTABLE_NAME" | awk '/libusb-1.0\.0\.dylib/ {print $1; exit}')"
if [ -n "$OLD_LIBUSB" ] && [ "$OLD_LIBUSB" != "@executable_path/../Frameworks/libusb-1.0.0.dylib" ]; then
    install_name_tool -change "$OLD_LIBUSB" \
        "@executable_path/../Frameworks/libusb-1.0.0.dylib" \
        "$TMPAPP/Contents/MacOS/$EXECUTABLE_NAME"
fi

# Sign nested code first, then the bundle. Do not rely on --deep.
chmod -R u+w "$TMPAPP"
xattr -cr "$TMPAPP" 2>/dev/null || true
xattr -d com.apple.FinderInfo "$TMPAPP" 2>/dev/null || true
codesign --force --sign - "$TMPAPP/Contents/Frameworks/libusb-1.0.0.dylib"
codesign --force --sign - "$TMPAPP"
codesign --verify --deep --strict "$TMPAPP"

rm -rf "$APP"
mkdir -p "$DIST"
ditto --norsrc --noextattr "$TMPAPP" "$APP"
chmod -R u+w "$APP"
xattr -cr "$APP" 2>/dev/null || true
xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
codesign --verify --deep --strict "$APP"

echo
echo "打包完成: $APP"
echo "版本: $MARKETING_VERSION ($BUILD_NUMBER), Bundle ID: $BUNDLE_ID"
echo "注意: 这是 ad-hoc 签名，未公证；从网络下载后 Gatekeeper 可能拦截。"
echo "本机源码构建不会带 quarantine，可直接运行。"
