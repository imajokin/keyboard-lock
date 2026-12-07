#!/bin/sh
# Builds a download-ready copy for other people: dist/Keyboard-Lock.zip
# (one app that runs on both Apple-silicon and Intel Macs, macOS 13 or later).
# Does not install anything or touch the copy in /Applications.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
VERSION="${1:-1.0}"
DIST="$HERE/dist"
APP="$DIST/Keyboard Lock.app"
TMP="$(mktemp -d)"

for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13" "$HERE/main.swift" -o "$TMP/KeyboardLock-$arch" \
    -framework Cocoa -framework Carbon
done

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$TMP/KeyboardLock-arm64" "$TMP/KeyboardLock-x86_64" -output "$APP/Contents/MacOS/KeyboardLock"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Keyboard Lock</string>
  <key>CFBundleDisplayName</key><string>Keyboard Lock</string>
  <key>CFBundleIdentifier</key><string>com.shubham.keyboardlock</string>
  <key>CFBundleExecutable</key><string>KeyboardLock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
codesign --force -s - "$APP"
codesign --verify "$APP"
rm -rf "$TMP"

(cd "$DIST" && ditto -c -k --keepParent "Keyboard Lock.app" "Keyboard-Lock.zip")
lipo -info "$APP/Contents/MacOS/KeyboardLock"
echo "Ready: $DIST/Keyboard-Lock.zip"
