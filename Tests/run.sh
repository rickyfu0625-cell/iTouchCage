#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
usage() {
  echo "Usage: sh Tests/run.sh [--sanitize|--thread]" >&2
  exit 2
}
[ "$#" -le 1 ] || usage
# AddressSanitizer and ThreadSanitizer require separate builds.
case "${1:-}" in
  "") set -- -O2 ;;
  --sanitize) set -- -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all ;;
  --thread) set -- -O1 -g -fno-omit-frame-pointer -fsanitize=thread ;;
  *) usage ;;
esac
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/itouchcage.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
count=0
for source in Tests/*Cases.m; do
  suite=$(basename "$source" .m)
  echo "Running $suite"
  xcrun clang "$@" -mmacosx-version-min="$minimum" -Wall -fobjc-arc -I Sources -framework Cocoa -framework IOKit \
    -framework ApplicationServices -framework ServiceManagement -framework CoreAudio -framework AudioToolbox "$source" -o "$tmp/$suite"
  "$tmp/$suite"
  count=$((count + 1))
done
echo "Passed $count suites"
