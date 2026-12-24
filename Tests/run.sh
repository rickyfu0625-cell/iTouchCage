#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/itouchcage.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
for source in Tests/*Cases.m; do
  suite=$(basename "$source" .m)
  xcrun clang -O2 -Wall -fobjc-arc -I Sources -framework Cocoa -framework IOKit \
    -framework ApplicationServices -framework ServiceManagement -framework CoreAudio -framework AudioToolbox "$source" -o "$tmp/$suite"
  "$tmp/$suite"
done
