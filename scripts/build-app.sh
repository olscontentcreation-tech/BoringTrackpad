#!/bin/zsh
# Builds EdgeSlide.app (ad-hoc signed) into ./build.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/EdgeSlide.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

ARCH=$(uname -m)
swiftc -O -target "$ARCH-apple-macos13.0" -module-name EdgeSlide \
    -o "$APP/Contents/MacOS/EdgeSlide" Sources/EdgeSlide/*.swift

# Draw the icon once; delete Resources/AppIcon.icns to redraw it.
if [[ ! -f Resources/AppIcon.icns ]]; then
    TMP=$(mktemp -d)
    swiftc -O -target "$ARCH-apple-macos13.0" -o "$TMP/make-icon" scripts/make-icon.swift
    "$TMP/make-icon" "$TMP/AppIcon.iconset"
    mkdir -p Resources
    iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
    rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>EdgeSlide</string>
    <key>CFBundleDisplayName</key><string>EdgeSlide</string>
    <key>CFBundleIdentifier</key><string>local.edgeslide</string>
    <key>CFBundleExecutable</key><string>EdgeSlide</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHumanReadableCopyright</key><string>Trackpad edges as sliders.</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"
