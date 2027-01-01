#!/bin/sh
# Builds bin/hemotype and wraps it as bin/Hemotype.app.
set -eu
cd "$(dirname "$0")"
app=bin/Hemotype.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp assets/Hemotype.icns "$app/Contents/Resources/Hemotype.icns"
blood build -o bin/hemotype
cp bin/hemotype "$app/Contents/MacOS/hemotype.new"
mv -f "$app/Contents/MacOS/hemotype.new" "$app/Contents/MacOS/hemotype"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.hemotype</string>
    <key>CFBundleName</key><string>Hemotype</string>
    <key>CFBundleIconFile</key><string>Hemotype</string>
    <key>CFBundleExecutable</key><string>hemotype</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
