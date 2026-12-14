#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
export PATH="$PWD/.build/lint-tools:$PATH"

for tool in swiftlint shellcheck actionlint zizmor git-cliff; do
    if ! command -v "$tool" >/dev/null; then
        echo "Missing $tool. Run sh scripts/install-lint-tools.sh first." >&2
        exit 1
    fi
done

swift format lint --strict --recursive Package.swift Sources Tests
# All selected rules use SwiftSyntax, so the Command Line Tools are sufficient.
swiftlint lint --strict --disable-sourcekit --no-cache --config .swiftlint.yml
shellcheck scripts/*.sh
actionlint .github/workflows/*.yml
zizmor --offline --pedantic --no-progress .github/workflows
sh scripts/test-release-notes.sh
