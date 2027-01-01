#!/bin/zsh
# Compile MyPadDock.app dans build/ : ./build.sh
# Compile, puis installe dans /Applications et ouvre l'app : ./build.sh install
set -e
cd "${0:A:h}"
app=build/MyPadDock.app
version=1.21.0

swift build -c release
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/MyPadDock" "$app/Contents/MacOS/"
swift scripts/icon.swift build/MyPadDock.iconset
iconutil -c icns build/MyPadDock.iconset -o "$app/Contents/Resources/MyPadDock.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MyPadDock</string>
  <key>CFBundleIdentifier</key><string>local.paddock</string>
  <key>CFBundleExecutable</key><string>MyPadDock</string>
  <key>CFBundleIconFile</key><string>MyPadDock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>local.paddock</string>
    <key>CFBundleURLSchemes</key><array><string>mypaddock</string></array>
  </dict></array>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSAppleEventsUsageDescription</key>
  <string>MyPadDock vérifie si le morceau en cours a une pochette, et met Music en pause en mode Vinyle.</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>MyPadDock contacte ton iPad pour l'endormir et le réveiller.</string>
</dict></plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"
strip -S -x "$app/Contents/MacOS/MyPadDock" # retire les chemins locaux du binaire
codesign --force --sign - "$app"
echo "Créée : $app"

if [[ "$1" == install ]]; then
  pkill -x MyPadDock && sleep 1 || true
  rm -rf /Applications/MyPadDock.app
  cp -R "$app" /Applications/
  open /Applications/MyPadDock.app
  echo "Installée dans /Applications."
fi
