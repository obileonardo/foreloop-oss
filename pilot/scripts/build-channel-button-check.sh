#!/bin/sh
# Build a disposable native target for the explicitly requested live Channel check.
set -eu
trial=$(mktemp -d /private/tmp/foreloop-button-check.XXXXXXXX)
app="$trial/Foreloop Button Check.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>com.elvisobi.foreloop.button-check</string>
    <key>CFBundleName</key><string>Foreloop Button Check</string>
    <key>CFBundleExecutable</key><string>ButtonCheck</string>
    <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
fixture=$(dirname "$0")/channel-button-check.swift
/usr/bin/swiftc -parse-as-library "$fixture" -o "$app/Contents/MacOS/ButtonCheck"
/usr/bin/codesign --force --sign - "$app"
printf 'Disposable app: %s\nReceipt argument: %s\n' "$app" "$trial/click.receipt"
