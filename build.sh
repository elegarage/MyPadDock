#!/bin/zsh
# Compile PadDock.app dans build/ : ./build.sh
# Compile, puis installe dans /Applications et ouvre l'app : ./build.sh install
set -e
cd "${0:A:h}"
app=build/PadDock.app
version=1.2.2

swift build -c release
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/PadDock" "$app/Contents/MacOS/"
swift scripts/icon.swift build/PadDock.iconset
iconutil -c icns build/PadDock.iconset -o "$app/Contents/Resources/PadDock.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>PadDock</string>
  <key>CFBundleIdentifier</key><string>local.paddock</string>
  <key>CFBundleExecutable</key><string>PadDock</string>
  <key>CFBundleIconFile</key><string>PadDock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSLocalNetworkUsageDescription</key>
  <string>PadDock contacte ton iPad pour l'endormir et le réveiller.</string>
</dict></plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "Créée : $app"

if [[ "$1" == install ]]; then
  pkill -x PadDock && sleep 1 || true
  rm -rf /Applications/PadDock.app
  cp -R "$app" /Applications/
  open /Applications/PadDock.app
  echo "Installée dans /Applications."
fi
