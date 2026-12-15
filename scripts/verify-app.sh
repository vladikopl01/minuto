#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
app=$1
plist="$app/Contents/Info.plist"
resources="$app/Contents/Resources"
executable="$app/Contents/MacOS/Minuto"

expect() {
    if [ "$2" != "$3" ]; then
        echo "$1: expected '$2', found '$3'" >&2
        exit 1
    fi
}

expect CFBundleExecutable Minuto "$(plutil -extract CFBundleExecutable raw -expect string "$plist")"
expect LSUIElement true "$(plutil -extract LSUIElement raw -expect bool "$plist")"
expect LSMinimumSystemVersion 26.0 "$(plutil -extract LSMinimumSystemVersion raw -expect string "$plist")"
if [ "${GITHUB_REF_TYPE:-}" = tag ]; then
    expect "Release tag" "$GITHUB_REF_NAME" "v$(plutil -extract CFBundleShortVersionString raw -expect string "$plist")"
    expect CFBundleVersion "$GITHUB_RUN_NUMBER" "$(plutil -extract CFBundleVersion raw -expect string "$plist")"
fi

# The deployment target in the executable is independent of Info.plist.
if [ ! -x "$executable" ]; then
    echo "Missing or non-executable Minuto binary" >&2
    exit 1
fi
expect Architecture arm64 "$(lipo -archs "$executable")"
target=$(xcrun vtool -show-build "$executable" | awk '
    $1 == "platform" { platform = $2 }
    $1 == "minos" { print platform, $2 }
')
expect "Deployment target" "MACOS 26.0" "$target"

icon=$(plutil -extract CFBundleIconName raw -expect string "$plist")
icon_file=$(plutil -extract CFBundleIconFile raw -expect string "$plist")
expect CFBundleIconFile "$icon.icns" "$icon_file"
if ! assetutil -I "$resources/Assets.car" | jq -e --arg icon "$icon" '
    [.[] | select(.AssetType == "IconImageStack" and .Name == $icon) | .Appearance]
    | contains(["NSAppearanceNameAqua", "NSAppearanceNameDarkAqua"])
' >/dev/null; then
    echo "Missing $icon light/dark appearance" >&2
    exit 1
fi

# Check the small fallback artwork independently of the adaptive icon catalog.
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
iconutil -c iconset "$resources/$icon_file" -o "$temp/AppIcon.iconset"
for size in 32x32 32x32@2x; do
    if [ ! -s "$temp/AppIcon.iconset/icon_$size.png" ]; then
        echo "Missing $size artwork in $icon_file" >&2
        exit 1
    fi
done

cmp LICENSE "$resources/LICENSE"
codesign --verify --strict "$app"
