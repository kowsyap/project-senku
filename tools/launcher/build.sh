#!/bin/sh
# Builds Senku Launcher.app into ~/Applications.
#
#     sh tools/launcher/build.sh       # from the repository root
set -eu

REPO=$(cd "$(dirname "$0")/../.." && pwd)
APP="$HOME/Applications/Senku Launcher.app"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# The phone app's icon, shaped for the Mac.
swiftc "$REPO/tools/launcher/make_icon.swift" -o "$WORK/make_icon"
"$WORK/make_icon" "$REPO/Senku/Senku/Assets.xcassets/AppIcon.appiconset/SenkuIcon.png" "$WORK/icon.png"
mkdir "$WORK/AppIcon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/icon.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$WORK/icon.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
swiftc -O -parse-as-library -swift-version 5 \
  "$REPO/tools/launcher/Launcher.swift" -o "$APP/Contents/MacOS/Launcher"

cat >"$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Senku Launcher</string>
  <key>CFBundleIdentifier</key><string>pk.Senku.launcher</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>Launcher</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>SenkuRepo</key><string>$REPO</string>
</dict></plist>
EOF

codesign --force --sign - "$APP"
echo "Built $APP"
