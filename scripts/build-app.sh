#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release "$@"
bin="$(swift build -c release "$@" --show-bin-path)"
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/.workledger.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/WorkLedger.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/WorkLedger.icns "$app/Contents/Resources/WorkLedger.icns"
cp "$bin/WorkLedger" "$app/Contents/MacOS/WorkLedger"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>WorkLedger</string>
  <key>CFBundleIdentifier</key><string>com.frostleee.workledger</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleIconFile</key><string>WorkLedger.icns</string>
  <key>CFBundleName</key><string>WorkLedger</string>
  <key>CFBundleDisplayName</key><string>WorkLedger</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -e dist/WorkLedger.app ]]; then rm -rf dist/WorkLedger.app; fi
mv "$app" dist/WorkLedger.app
printf 'Built: %s/dist/WorkLedger.app\n' "$PWD"
