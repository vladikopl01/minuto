#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
archive=Minuto-macOS-arm64.zip

# Package a clean bundle without replacing the local development app.
sh scripts/build-app.sh "$temp"
ditto -c -k --keepParent "$temp/Minuto.app" "$temp/$archive"

ditto -x -k "$temp/$archive" "$temp/unpacked"
sh scripts/verify-app.sh "$temp/unpacked/Minuto.app"
mv "$temp/$archive" "${RUNNER_TEMP:-.build}/$archive"
echo "Verified ${RUNNER_TEMP:-.build}/$archive"
