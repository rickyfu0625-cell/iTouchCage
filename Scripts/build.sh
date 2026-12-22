#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1
mkdir -p build
stage=$(mktemp -d "$PWD/build/.make.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/iTouchCage.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources" "$stage/iTouchCage.iconset"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$resources/LICENSE"
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
xcrun clang -O2 -fobjc-arc -I Sources -framework Cocoa Scripts/MakeIcon.m -o "$stage/MakeIcon"
(cd "$stage" && ./MakeIcon)
iconutil -c icns "$stage/iTouchCage.iconset" -o "$resources/iTouchCage.icns"
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min="$minimum" -O2 -Wall -fobjc-arc \
  -fdebug-prefix-map="$PWD"=. -fmacro-prefix-map="$PWD"=. \
  -framework Cocoa -framework IOKit -framework ApplicationServices -framework ServiceManagement \
  Sources/Guard.m -o "$app/Contents/MacOS/iTouchCage"
strip -x "$app/Contents/MacOS/iTouchCage"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
for arch in arm64 x86_64; do
  lipo -verify_arch "$arch" "$app/Contents/MacOS/iTouchCage"
done
if [ -e build/iTouchCage.app ]; then
  mv build/iTouchCage.app "$stage/previous.app"
fi
mv "$app" build/
echo "Built build/iTouchCage.app (arm64 + x86_64)"
