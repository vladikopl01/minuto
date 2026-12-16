#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
sh scripts/lint.sh
sh scripts/test.sh
sh scripts/package-app.sh
sh scripts/test-updates.sh
