#!/bin/zsh
# Builds BoringTrackpad.app (ad-hoc signed) into ./build.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/BoringTrackpad.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Builds for this Mac by default; UNIVERSAL=1 builds for Apple silicon and Intel.
ARCH=$(uname -m)
ARCHS=($ARCH)
[[ "${UNIVERSAL:-0}" == 1 ]] && ARCHS=(arm64 x86_64)

OBJ=$(mktemp -d)
PIDS=()
for A in $ARCHS; do
    swiftc -O -target "$A-apple-macos13.0" -module-name BoringTrackpad \
        -o "$OBJ/$A" Sources/BoringTrackpad/*.swift &
    PIDS+=($!)
done
for P in $PIDS; do wait $P; done
lipo -create $OBJ/* -output "$APP/Contents/MacOS/BoringTrackpad"
rm -rf "$OBJ"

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
    <key>CFBundleName</key><string>BoringTrackpad</string>
    <key>CFBundleDisplayName</key><string>BoringTrackpad</string>
    <key>CFBundleIdentifier</key><string>local.boringtrackpad</string>
    <key>CFBundleExecutable</key><string>BoringTrackpad</string>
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
