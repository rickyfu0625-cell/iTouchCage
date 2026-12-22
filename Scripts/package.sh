#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1
app=iTouchCage.app
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
archive="iTouchCage-$version-macOS-universal.zip"
test -x "build/$app/Contents/MacOS/iTouchCage"
cmp Resources/Info.plist "build/$app/Contents/Info.plist"
cmp LICENSE "build/$app/Contents/Resources/LICENSE"
codesign --verify --strict --all-architectures "build/$app"
stage=$(mktemp -d "$PWD/build/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
# Whitelist the contents. Never include Finder metadata, project paths or local diagnostics.
(
    cd build
    /usr/bin/zip -q -X "$stage/$archive" \
      "$app/Contents/Info.plist" "$app/Contents/MacOS/iTouchCage" \
      "$app/Contents/Resources/LICENSE" "$app/Contents/Resources/iTouchCage.icns" \
      "$app/Contents/_CodeSignature/CodeResources"
)
(
    cd "$stage"
    /usr/bin/unzip -q "$archive"
    test -x "$app/Contents/MacOS/iTouchCage"
    codesign --verify --strict --all-architectures "$app"
    shasum -a 256 "$archive" > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
)
mv "$stage/$archive" "$stage/SHA256SUMS.txt" build/
echo "Prepared build/$archive and build/SHA256SUMS.txt"
