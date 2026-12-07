#!/bin/sh
# Builds "Keyboard Lock.app" into /Applications and starts it in the menu bar.
# Checks: compiles, then saves pictures of the window (normal + locked) into
# ./snapshots so the layout can be looked at without Screen Recording permission.
#
# Note: the app is signed ad hoc, so after a rebuild macOS may ask again for the
# Accessibility permission (System Settings > Privacy & Security > Accessibility).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="/Applications/Keyboard Lock.app"
BIN="$APP/Contents/MacOS/KeyboardLock"
TMP="$(mktemp -d)"

swiftc -O "$HERE/main.swift" -o "$TMP/KeyboardLock" -framework Cocoa -framework Carbon

pkill -x KeyboardLock 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "$TMP/KeyboardLock" "$BIN"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Keyboard Lock</string>
  <key>CFBundleDisplayName</key><string>Keyboard Lock</string>
  <key>CFBundleIdentifier</key><string>com.shubham.keyboardlock</string>
  <key>CFBundleExecutable</key><string>KeyboardLock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
codesign --force -s - "$APP" 2>/dev/null || true
rm -rf "$TMP"

# Window pictures for checking the layout.
mkdir -p "$HERE/snapshots"
KEYBOARD_LOCK_SNAPSHOT="$HERE/snapshots/idle.png" "$BIN"
KEYBOARD_LOCK_SNAPSHOT="$HERE/snapshots/locked.png" KEYBOARD_LOCK_DEMO=locked "$BIN"
KEYBOARD_LOCK_SNAPSHOT="$HERE/snapshots/locked-trackpad.png" KEYBOARD_LOCK_DEMO=locked KEYBOARD_LOCK_DEMO_TRACKPAD=1 "$BIN"
for f in idle locked locked-trackpad; do
  test -s "$HERE/snapshots/$f.png" || { echo "Snapshot $f.png missing"; exit 1; }
done

open -g "$APP" --args --background
echo "Installed and running: $APP"
