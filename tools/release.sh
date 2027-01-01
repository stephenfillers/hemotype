#!/bin/sh
# Makes dist/Hemotype-VERSION.zip and dist/hemotype.rb, the recipe for the Homebrew tap. Publishes nothing.
# The version comes from package.blood.
set -eu
cd "$(dirname "$0")/.."
blood check
blood test
./build.sh
app=bin/Hemotype.app
version=$(sed -n 's/^ *version: "\(.*\)"/\1/p' package.blood)
mkdir -p dist
zip=dist/Hemotype-$version.zip
rm -f "$zip"
ditto -c -k --norsrc --keepParent "$app" "$zip"
sum=$(shasum -a 256 "$zip" | cut -d ' ' -f 1)
sed -e "s/@VERSION@/$version/" -e "s/@SHA256@/$sum/" tools/hemotype.rb.in > dist/hemotype.rb
echo "Made $zip and dist/hemotype.rb"
