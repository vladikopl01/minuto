#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

# Exercise the exact release path offline. Neither the test key nor its app leaves this directory.
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export RUNNER_TEMP="$temp" GITHUB_REF_TYPE=tag GITHUB_REF_NAME=v0.0.99 GITHUB_RUN_NUMBER=99
umask 077
swift - "$temp" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
let folder = URL(filePath: CommandLine.arguments[1])
try key.rawRepresentation.base64EncodedData().write(to: folder.appending(path: "private"))
try key.publicKey.rawRepresentation.base64EncodedData().write(to: folder.appending(path: "public"))
SWIFT
SPARKLE_PUBLIC_KEY=$(cat "$temp/public") sh scripts/package-app.sh
SPARKLE_PRIVATE_KEY=$(cat "$temp/private") sh scripts/sign-update.sh

feed="$temp/appcast.xml"
test "$(xmllint --nonet --xpath 'string(/rss/channel/*[local-name()="bundleIdentifier"])' "$feed")" = io.github.vladikopl01.minuto
test "$(xmllint --nonet --xpath 'string(/rss/channel/item/*[local-name()="version"])' "$feed")" = "$GITHUB_RUN_NUMBER"
test "$(xmllint --nonet --xpath 'string(/rss/channel/item/*[local-name()="shortVersionString"])' "$feed")" = "${GITHUB_REF_NAME#v}"
signature=$(xmllint --nonet --xpath "string(/rss/channel/item/enclosure/@*[local-name()='edSignature'])" "$feed")
zip="$temp/Minuto-macOS-arm64.zip"
printf 'changed' >> "$zip"
if .build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file "$temp/private" --verify "$zip" "$signature" >/dev/null 2>&1; then
    echo "Sparkle accepted a modified ZIP" >&2
    exit 1
fi
sed -i '' 's/0\.0\.99/0.0.98/g' "$feed"
if .build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file "$temp/private" --verify "$feed" >/dev/null 2>&1; then
    echo "Sparkle accepted a modified feed" >&2
    exit 1
fi
echo "Verified signed update, version metadata and rejection of a modified ZIP and feed."
