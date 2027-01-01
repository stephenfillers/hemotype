#!/bin/sh
# Redraws assets/Bloodleaf.icns from native/logo.m. Run it after changing the logo.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Bloodleaf.iconset"
clang -fobjc-arc -Inative -framework AppKit tools/icon.m native/logo.m -o "$work/icon"
"$work/icon" "$work/Bloodleaf.iconset"
iconutil -c icns "$work/Bloodleaf.iconset" -o assets/Bloodleaf.icns
