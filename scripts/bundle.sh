#!/bin/sh
# Builds PinTodo for arm64 and packs it as PinTodo.app and PinTodo-arm64.zip.
# Usage: scripts/bundle.sh [version]
set -eu
cd "$(dirname "$0")/.."

version=${1:-0.0.0}
version=${version#v}
app=PinTodo.app

swift build -c release --arch arm64
bin=$(swift build -c release --arch arm64 --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/PinTodo" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
codesign --force --sign - "$app"

archs=$(lipo -archs "$app/Contents/MacOS/PinTodo")
[ "$archs" = arm64 ] || { echo "expected arm64, got: $archs" >&2; exit 1; }

ditto -c -k --keepParent "$app" PinTodo-arm64.zip
