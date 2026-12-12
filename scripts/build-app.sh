#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

swift build --configuration release --arch arm64
bin_dir=$(swift build --configuration release --arch arm64 --show-bin-path)
app="$PWD/.build/Minuto.app"

mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin_dir/Minuto" "$app/Contents/MacOS/Minuto"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

printf '%s\n' "$app"
