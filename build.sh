#!/bin/sh
# Builds build/Touchbar Claude.app
set -e
cd "$(dirname "$0")"
APP="build/Touchbar Claude.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/TouchbarClaude" Sources/*.swift -framework Cocoa -framework Security -framework ApplicationServices -framework ServiceManagement
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Touchbar Claude</string>
  <key>CFBundleDisplayName</key><string>Touchbar Claude</string>
  <key>CFBundleIdentifier</key><string>com.touchbarclaude.app</string>
  <key>CFBundleExecutable</key><string>TouchbarClaude</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>10.15</string>
</dict></plist>
PLIST
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"     # Clawd, for Finder and System Settings
# Sign with your Apple Development identity if you have one: macOS then remembers Keychain and
# Accessibility permissions across rebuilds. Without one, fall back to ad-hoc signing (re-grant after each build).
ID=$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development/ {print $2; exit}')
if [ -n "$ID" ] && codesign --force --sign "$ID" "$APP" >/dev/null 2>&1; then
  echo "Signed with your Apple Development identity"
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
  echo "Signed ad-hoc (no Apple Development identity found)"
fi
echo "Built $APP"
