#!/bin/sh
# Redraws assets/Hemotype.icns from native/scene.m. Run it after changing the vials.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Hemotype.iconset"
clang -fobjc-arc -Inative -framework AppKit -framework Metal -framework QuartzCore tools/icon.m native/scene.m -o "$work/icon"
"$work/icon" "$work/Hemotype.iconset"
iconutil -c icns "$work/Hemotype.iconset" -o assets/Hemotype.icns
