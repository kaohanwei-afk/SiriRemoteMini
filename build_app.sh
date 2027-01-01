#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SiriRemoteMini"
DIST_DIR="${DIST_DIR:-$PROJECT_DIR/dist}"
BUILD_DIR="${BUILD_DIR:-$PROJECT_DIR/.build}"
APP_DIR="$DIST_DIR/$APP_NAME.app"

# Replace this placeholder with your own reverse-DNS identifier, or set BUNDLE_ID.
BUNDLE_ID="${BUNDLE_ID:-com.example.SiriRemoteMini}"
if [[ ! "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then
    echo "ERROR: Invalid BUNDLE_ID. Use a reverse-DNS identifier such as com.example.SiriRemoteMini." >&2
    exit 1
fi

# Defaults to ad-hoc signing. Set SIGN_IDENTITY to a certificate name to use it instead.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

# Prefer active swift if Xcode license is accepted; otherwise use Command Line Tools toolchain
if swift --version >/dev/null 2>&1; then
    SWIFT_BIN="$(command -v swift)"
elif [ -x "/Library/Developer/CommandLineTools/usr/bin/swift" ]; then
    export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
    SWIFT_BIN="/Library/Developer/CommandLineTools/usr/bin/swift"
else
    echo "ERROR: No working swift compiler found. Run 'sudo xcodebuild -license accept' or install Command Line Tools." >&2
    exit 1
fi

echo "Using Swift: $SWIFT_BIN (DEVELOPER_DIR=${DEVELOPER_DIR:-default})"
"$SWIFT_BIN" --version

cd "$PROJECT_DIR"
"$SWIFT_BIN" build --scratch-path "$BUILD_DIR" -c release

BIN_PATH="$("$SWIFT_BIN" build --scratch-path "$BUILD_DIR" -c release --show-bin-path)/$APP_NAME"
if [ ! -f "$BIN_PATH" ]; then
    echo "ERROR: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$APP_NAME"

cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_TW</string>
    <key>CFBundleExecutable</key>
    <string>SiriRemoteMini</string>
    <key>CFBundleIdentifier</key>
    <string>__BUNDLE_ID__</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SiriRemoteMini</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP_DIR/Contents/Info.plist"

if [ "$SIGN_IDENTITY" = "-" ]; then
    echo "Using ad-hoc signing (-)"
else
    echo "Using the signing identity from SIGN_IDENTITY"
fi
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR"

codesign --verify --deep --strict --verbose=2 "$APP_DIR"
echo "SUCCESS: Built $APP_DIR"
