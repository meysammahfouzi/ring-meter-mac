#!/bin/bash
# Builds RingMeter.app, installs it into Applications and launches it.
# Needs Xcode or the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="RingMeter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/RingMeter "$APP/Contents/MacOS/RingMeter"

# App icon: build AppIcon.icns from Resources/icon_1024.png.
mkdir -p "$APP/Contents/Resources"
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z "$s" "$s" Resources/icon_1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z "$((s * 2))" "$((s * 2))" Resources/icon_1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>RingMeter</string>
    <key>CFBundleDisplayName</key><string>Ring Meter</string>
    <key>CFBundleIdentifier</key><string>local.ringmeter</string>
    <key>CFBundleExecutable</key><string>RingMeter</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.2.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so Gatekeeper lets a locally built app run.
codesign --force --sign - "$APP"

# Stop a running copy, then install into /Applications (falls back to ~/Applications).
pkill -x RingMeter 2>/dev/null || true
sleep 0.5

DEST="/Applications"
if ! { rm -rf "$DEST/$APP" && cp -R "$APP" "$DEST/"; } 2>/dev/null; then
    DEST="$HOME/Applications"
    mkdir -p "$DEST"
    rm -rf "$DEST/$APP"
    cp -R "$APP" "$DEST/"
fi

touch "$DEST/$APP"   # nudges Finder and Spotlight to pick up the new icon
echo "Installed to $DEST/$APP"
open "$DEST/$APP"
