#!/bin/sh
# Builds bin/pulp and wraps it as bin/Pulp.app.
set -eu
cd "$(dirname "$0")"
app=bin/Pulp.app
mkdir -p "$app/Contents/MacOS"
blood build -o bin/pulp
cp bin/pulp "$app/Contents/MacOS/pulp.new"
mv -f "$app/Contents/MacOS/pulp.new" "$app/Contents/MacOS/pulp"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.pulp</string>
    <key>CFBundleName</key><string>Pulp</string>
    <key>CFBundleExecutable</key><string>pulp</string>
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
