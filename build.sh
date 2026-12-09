#!/bin/zsh
# Builds build/YTM Menubar.app: a release binary, an Info.plist, an ad-hoc signature.
set -euo pipefail
cd "${0:A:h}"
swift build -c release
app="build/YTM Menubar.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/YTMMenubar "$app/Contents/MacOS/YTMMenubar"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>YTM Menubar</string>
  <key>CFBundleIdentifier</key><string>io.github.lneeraj97.ytm-menubar</string>
  <key>CFBundleExecutable</key><string>YTMMenubar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "$app"
