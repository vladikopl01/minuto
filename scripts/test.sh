#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

set -- --disable-keychain --force-resolved-versions -Xswiftc -warnings-as-errors "$@"
developer_dir=$(xcode-select -p)
frameworks="$developer_dir/Library/Developer/Frameworks"

if [ -d "$frameworks/Testing.framework" ]; then
    # SwiftPM needs the framework and its runtime paths when using Command Line Tools.
    exec swift test --disable-xctest \
        -Xswiftc "-F$frameworks" \
        -Xlinker "-F$frameworks" \
        -Xlinker -rpath -Xlinker "$frameworks" \
        -Xlinker -rpath -Xlinker "$developer_dir/Library/Developer/usr/lib" \
        "$@"
fi

exec swift test --disable-xctest "$@"
