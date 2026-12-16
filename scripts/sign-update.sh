#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

key=${SPARKLE_PRIVATE_KEY:?A release requires the Sparkle private key}
unset SPARKLE_PRIVATE_KEY
bin="$PWD/.build/artifacts/sparkle/Sparkle/bin"
archive=Minuto-macOS-arm64.zip
releases=https://github.com/vladikopl01/minuto/releases
prefix="$releases/download/$GITHUB_REF_NAME/"

# Keep both Sparkle's extraction cache and the feed inputs isolated to this one ZIP.
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/archives" "$temp/Library/Caches"
cp "$RUNNER_TEMP/$archive" "$temp/archives/"
printf '%s\n' "$key" | CFFIXED_USER_HOME="$temp" HOME="$temp" "$bin/generate_appcast" \
    --ed-key-file - --maximum-deltas 0 --download-url-prefix "$prefix" \
    --full-release-notes-url "$releases/tag/$GITHUB_REF_NAME" "$temp/archives"

feed="$temp/archives/appcast.xml"
enclosure=/rss/channel/item/enclosure
url=$(xmllint --nonet --xpath "string($enclosure/@url)" "$feed")
signature=$(xmllint --nonet --xpath "string($enclosure/@*[local-name()='edSignature'])" "$feed")
if [ "$url" != "$prefix$archive" ] || [ -z "$signature" ]; then
    echo "Missing or unsigned Minuto update. Check that the Sparkle keys match." >&2
    exit 1
fi

printf '%s\n' "$key" | "$bin/sign_update" --ed-key-file - --verify "$RUNNER_TEMP/$archive" "$signature"
printf '%s\n' "$key" | "$bin/sign_update" --ed-key-file - --verify "$feed"
mv "$feed" "$RUNNER_TEMP/appcast.xml"
