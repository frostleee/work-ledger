#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh "$@"
app="$PWD/dist/WorkLedger.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
output="$PWD/dist/WorkLedger-${version}.dmg"
stage="$(mktemp -d "$PWD/dist/.workledger-dmg.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

mkdir "$stage/payload"
ditto "$app" "$stage/payload/WorkLedger.app"
ln -s /Applications "$stage/payload/Applications"
hdiutil create -quiet -fs HFS+ -volname WorkLedger -format UDZO \
    -srcfolder "$stage/payload" "$stage/WorkLedger.dmg"
hdiutil verify -quiet "$stage/WorkLedger.dmg"

mv -f "$stage/WorkLedger.dmg" "$output"
printf 'Installer: %s\n' "$output"
