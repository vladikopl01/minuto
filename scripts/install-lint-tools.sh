#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
mkdir -p .build/lint-tools
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

# Use the same releases on Apple silicon and the x86-64 Ubuntu quality runner.
install_tool() {
    name=$1
    asset=$2
    checksum=$3
    member=${4:-$name}
    echo "Installing $name"
    curl --fail --silent --show-error --location --retry 3 "https://github.com/$asset" -o "$temp/archive"
    printf '%s  %s\n' "$checksum" "$temp/archive" | shasum -a 256 --check
    case "$asset" in
        *.zip) unzip -p "$temp/archive" "$member" > "$temp/$name" ;;
        *.tar.gz) tar -xzOf "$temp/archive" "$member" > "$temp/$name" ;;
    esac
    install -m 755 "$temp/$name" ".build/lint-tools/$name"
}

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        install_tool swiftlint realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip \
            c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
        install_tool shellcheck koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.darwin.aarch64.tar.gz \
            c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307 shellcheck-v0.12.0/shellcheck
        install_tool actionlint rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_darwin_arm64.tar.gz \
            aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f
        install_tool zizmor zizmorcore/zizmor/releases/download/v1.33.1/zizmor-aarch64-apple-darwin.tar.gz \
            68516d45723aac36e9c87c47d56e8418009fcb919c6ceb44514d85b9d0c1c011
        install_tool git-cliff orhun/git-cliff/releases/download/v2.14.2/git-cliff-2.14.2-aarch64-apple-darwin.tar.gz \
            a0be97e237d440d34c5e508ec21d070b2c85cbb8be48a46a56f9a4e8bd247f05 git-cliff-2.14.2/git-cliff
        ;;
    Linux-x86_64)
        install_tool swiftlint realm/SwiftLint/releases/download/0.65.1/swiftlint_linux_amd64.zip \
            caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d swiftlint-static
        install_tool shellcheck koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.linux.x86_64.tar.gz \
            11b3672390576d2dc9d7172d52d51a90f917100b07e0f840a1a96bcc6bc9294e shellcheck-v0.12.0/shellcheck
        install_tool actionlint rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz \
            8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
        install_tool zizmor zizmorcore/zizmor/releases/download/v1.33.1/zizmor-x86_64-unknown-linux-gnu.tar.gz \
            3e6a301c7a820a2501915f5a9de8c0486da82bdec7965f068477538a98743d43
        install_tool git-cliff orhun/git-cliff/releases/download/v2.14.2/git-cliff-2.14.2-x86_64-unknown-linux-gnu.tar.gz \
            24f397c733add5390fdceee3a2088588ab0d5f944ce00d34cb7029b888cf2db4 git-cliff-2.14.2/git-cliff
        ;;
    *)
        echo "Unsupported lint tool platform: $(uname -sm)" >&2
        exit 1
        ;;
esac
