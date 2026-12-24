#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1
case "${1:-}" in
  "") output=build; identity=- ;;
  --local) output=Local/Signed; identity="${ITC_SIGN_IDENTITY:-Apple Development:}" ;;
  *) echo "Usage: sh Scripts/build.sh [--local]" >&2; exit 1 ;;
esac
mkdir -p "$output"
stage=$(mktemp -d "$PWD/$output/.make.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/iTouchCage.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources" "$stage/iTouchCage.iconset"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$resources/LICENSE"
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
xcrun clang -O2 -fobjc-arc -I Sources -framework Cocoa Scripts/MakeIcon.m -o "$stage/MakeIcon"
art="$PWD/Resources/AppIcon.png"
(cd "$stage" && ./MakeIcon "$art")
iconutil -c icns "$stage/iTouchCage.iconset" -o "$resources/iTouchCage.icns"
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min="$minimum" -O2 -Wall -fobjc-arc \
  -fdebug-prefix-map="$PWD"=. -fmacro-prefix-map="$PWD"=. \
  -framework Cocoa -framework IOKit -framework ApplicationServices -framework ServiceManagement -framework CoreAudio -framework AudioToolbox \
  Sources/Guard.m -o "$app/Contents/MacOS/iTouchCage"
strip -x "$app/Contents/MacOS/iTouchCage"
codesign --force --sign "$identity" --timestamp=none "$app"
if [ "$output" = Local/Signed ]; then
  codesign --verify -R '=identifier "org.itouchcage.app" and anchor apple generic' "$app"
  installed="$HOME/Applications/iTouchCage.app"
  if [ -d "$installed" ] && codesign --verify -R '=anchor apple generic' "$installed" 2>/dev/null; then
    requirement=$(codesign -dr- "$installed" 2>&1 | sed -n 's/^designated => //p')
    test -n "$requirement"
    codesign --verify -R "=$requirement" "$app"
  fi
fi
codesign --verify --strict --all-architectures "$app"
for arch in arm64 x86_64; do
  lipo -verify_arch "$arch" "$app/Contents/MacOS/iTouchCage"
done
if [ -e "$output/iTouchCage.app" ]; then
  mv "$output/iTouchCage.app" "$stage/previous.app"
fi
mv "$app" "$output/"
echo "Built $output/iTouchCage.app (arm64 + x86_64)"
