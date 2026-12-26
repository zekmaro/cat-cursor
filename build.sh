#!/bin/zsh
# Builds build/Desk Cat.app.  --model also rebuilds the models from blender/make_*.py
set -e
cd "${0:A:h}"
if [[ "$1" == "--model" ]]; then
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/make_cat.py | grep EXPORTED &
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/make_bed.py | grep EXPORTED &
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/make_bird.py | grep EXPORTED &
  wait
fi
swift build -c release
# Assemble and sign outside the project: folders synced by Finder/iCloud pick up metadata codesign rejects.
OUT="build/Desk Cat.app"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/Desk Cat.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -X .build/release/DeskCat "$APP/Contents/MacOS/DeskCat"
cp -X Resources/*.usdc "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Desk Cat</string>
<key>CFBundleIdentifier</key><string>local.deskcat</string>
<key>CFBundleExecutable</key><string>DeskCat</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
xattr -cr "$APP"
codesign --force --sign - "$APP"
mkdir -p build
rm -rf "$OUT"
ditto "$APP" "$OUT"
echo "Built $OUT"
