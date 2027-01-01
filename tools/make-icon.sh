#!/bin/sh
# Redraws assets/Hemotype.icns from two renders of a vial.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Hemotype.iconset"
clang -O2 -Wno-implicit-enum-enum-cast -fobjc-arc -framework AppKit tools/icon.m -o "$work/icon"
"$work/icon" tools/icon-dark.png tools/icon-page.png "$work/Hemotype.iconset" 0.96 0.505
iconutil -c icns "$work/Hemotype.iconset" -o assets/Hemotype.icns
