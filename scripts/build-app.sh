#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

swift build --configuration release --arch arm64
bin_dir=$(swift build --configuration release --arch arm64 --show-bin-path)
app="$PWD/.build/Minuto.app"
resources="$app/Contents/Resources"

mkdir -p "$app/Contents/MacOS" "$resources"
install -m 755 "$bin_dir/Minuto" "$app/Contents/MacOS/Minuto"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Assets.car Resources/AppIcon.icns "$resources/"

# A valid signature alone doesn't guarantee that macOS can find both icon appearances.
icon=$(plutil -extract CFBundleIconName raw "$app/Contents/Info.plist")
if ! assetutil -I "$resources/Assets.car" | jq -e --arg icon "$icon" '
    [.[] | select(.AssetType == "IconImageStack" and .Name == $icon) | .Appearance]
    | contains(["NSAppearanceNameAqua", "NSAppearanceNameDarkAqua"])
' >/dev/null; then
    echo "Missing light or dark appearance for $icon in Assets.car" >&2
    exit 1
fi

codesign --force --sign - "$app"
codesign --verify --strict "$app"

printf '%s\n' "$app"
