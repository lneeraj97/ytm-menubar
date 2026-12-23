#!/bin/zsh
# Builds build/YTM Menubar.app: a release binary, its icon, an Info.plist, an ad-hoc signature.
# Then installs it in /Applications and restarts it, so the login item runs the latest build.
set -euo pipefail
cd "${0:A:h}"
swift build -c release
app="build/YTM Menubar.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/YTMMenubar "$app/Contents/MacOS/YTMMenubar"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>YTM Menubar</string>
  <key>CFBundleIdentifier</key><string>io.github.lneeraj97.ytm-menubar</string>
  <key>CFBundleExecutable</key><string>YTMMenubar</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"

pkill -x YTMMenubar || true
rm -rf "/Applications/YTM Menubar.app"
cp -R "$app" /Applications/
open "/Applications/YTM Menubar.app"
echo "/Applications/YTM Menubar.app"
