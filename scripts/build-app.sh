#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

swift build --configuration release --arch arm64 -Xswiftc -warnings-as-errors
bin_dir=$(swift build --configuration release --arch arm64 --show-bin-path)
app="${1:-$PWD/.build}/Minuto.app"
plist="$app/Contents/Info.plist"
resources="$app/Contents/Resources"

mkdir -p "$app/Contents/MacOS" "$resources"
install -m 755 "$bin_dir/Minuto" "$app/Contents/MacOS/Minuto"
cp Resources/Info.plist "$plist"
cp Resources/Assets.car Resources/AppIcon.icns LICENSE "$resources/"

if [ "${GITHUB_REF_TYPE:-}" = tag ]; then
    plutil -replace CFBundleShortVersionString -string "${GITHUB_REF_NAME#v}" "$plist"
    plutil -replace CFBundleVersion -string "$GITHUB_RUN_NUMBER" "$plist"
fi

codesign --force --sign - "$app"
sh scripts/verify-app.sh "$app"

printf '%s\n' "$app"
