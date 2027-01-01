#!/bin/sh
# Builds bin/bloodleaf and wraps it as bin/Bloodleaf.app.
set -eu
cd "$(dirname "$0")"
app=bin/Bloodleaf.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp assets/Bloodleaf.icns "$app/Contents/Resources/Bloodleaf.icns"
blood build -o bin/bloodleaf
cp bin/bloodleaf "$app/Contents/MacOS/bloodleaf.new"
mv -f "$app/Contents/MacOS/bloodleaf.new" "$app/Contents/MacOS/bloodleaf"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.bloodleaf</string>
    <key>CFBundleName</key><string>Bloodleaf</string>
    <key>CFBundleIconFile</key><string>Bloodleaf</string>
    <key>CFBundleExecutable</key><string>bloodleaf</string>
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
