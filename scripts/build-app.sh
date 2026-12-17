#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

swift build --disable-keychain --force-resolved-versions --configuration release --arch arm64 -Xswiftc -warnings-as-errors
bin_dir=$(swift build --disable-keychain --force-resolved-versions --configuration release --arch arm64 --show-bin-path)
output=${1:-$PWD/.build}
destination="$output/Minuto.app"

# Only expose a complete, signed bundle at the path macOS remembers.
mkdir -p "$output"
stage=$(mktemp -d "$output/.minuto.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Minuto.app"
plist="$app/Contents/Info.plist"
resources="$app/Contents/Resources"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$resources"
install -m 755 "$bin_dir/Minuto" "$app/Contents/MacOS/Minuto"
ditto "$bin_dir/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$resources/Sparkle-LICENSE"
cp Resources/Assets.car Resources/AppIcon.icns LICENSE "$resources/"
cp -R Resources/Sounds "$resources/"
cp Resources/Info.plist "$plist"

if [ "${GITHUB_REF_TYPE:-}" = tag ]; then
    : "${SPARKLE_PUBLIC_KEY:?A release requires the Sparkle public key}"
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$plist"
    plutil -replace CFBundleShortVersionString -string "${GITHUB_REF_NAME#v}" "$plist"
    plutil -replace CFBundleVersion -string "$GITHUB_RUN_NUMBER" "$plist"
elif [ "$output" = "$PWD/.build" ]; then
    # Only the reusable development app advances its own build number.
    build=$(plutil -extract CFBundleVersion raw -expect string "$plist")
    previous_plist="$destination/Contents/Info.plist"
    if [ ! -L "$destination" ] && [ -f "$previous_plist" ]; then
        previous=$(plutil -extract CFBundleVersion raw -expect string "$previous_plist")
        if [ "$previous" -gt "$build" ]; then build=$previous; fi
    fi
    plutil -replace CFBundleVersion -string "$((build + 1))" "$plist"
fi

codesign --force --sign - "$app"
sh scripts/verify-app.sh "$app"

if [ -e "$destination" ] || [ -L "$destination" ]; then
    identifier=$(plutil -extract CFBundleIdentifier raw -expect string "$plist")
    if [ -L "$destination" ] || [ "$(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist")" != "$identifier" ]; then
        echo "Refusing to replace an unrelated app at $destination" >&2
        exit 1
    fi
    swift - "$destination" "$app" <<'SWIFT'
import Foundation
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
let app = URL(fileURLWithPath: CommandLine.arguments[2])
_ = try FileManager.default.replaceItemAt(destination, withItemAt: app, options: .usingNewMetadataOnly)
SWIFT
else
    mv "$app" "$destination"
fi

printf '%s\n' "$destination"
