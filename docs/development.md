# Developing Minuto

[Build Minuto from source](../README.md#build-from-source) or open `Package.swift` in Xcode. Run the following commands from the repository root.

## Run the checks

```sh
sh scripts/install-lint-tools.sh
sh scripts/check.sh
```

Run the installer once per checkout and again when tool versions change. It verifies the linters and git-cliff against pinned SHA-256 checksums and installs them in `.build/lint-tools`. Swift formatting uses the active Swift toolchain.

Run `sh scripts/check.sh` before pushing. It runs the same lint, test, and packaging scripts as CI. It leaves your local `.build/Minuto.app` alone.

| Command | Purpose |
| --- | --- |
| `sh scripts/format.sh` | Format the Swift manifest, sources, and tests in place. |
| `sh scripts/lint.sh` | Check Swift formatting, SwiftLint rules, shell scripts with ShellCheck, and workflows with actionlint and zizmor. Test the changelog against a temporary Git history. |
| `sh scripts/test.sh` | Run the Swift tests. |
| `sh scripts/build-app.sh` | Rebuild and verify `.build/Minuto.app` in place, incrementing its local build number. |
| `sh scripts/package-app.sh` | Build a clean app in a temporary directory, then create and verify `.build/Minuto-macOS-arm64.zip`. |
| `sh scripts/test-updates.sh` | Build a temporary release with a disposable signing key. Verify its version and signatures, then check that changing either the ZIP or the feed invalidates the signature. |

For local testing, open `.build/Minuto.app` directly. If Minuto is running, quit it before reopening the same path to use the new build. Quitting ends any active session.

Tests and release builds treat Swift warnings as errors. The [bundle checks](../scripts/verify-app.sh) run after signing and again after extracting the ZIP. They verify the Apple silicon executable, macOS 26 deployment target, menu bar mode, both icon appearances, the 32-point fallback icon at 1× and 2×, license, and code signature. Tagged builds also check the version against the tag and the build number against the workflow run number.

## Update the app icon

The build script verifies a fresh bundle before replacing the previous one. Local and released copies share an app ID. When testing notification icons, quit the installed copy and keep a single copy of Minuto on the Mac. Check a new timer alert separately from the permission prompt.

Local builds use the precompiled Relay icon, so the Command Line Tools are enough. macOS chooses the icon appearance independently of Minuto’s window theme. To follow the system appearance, choose **System Settings → Appearance → Icon & widget style → Dark → Auto**.

After editing `Resources/AppIcon.icon`, regenerate both resources with Xcode 26.6.

```sh
mkdir -p .build/icon
xcrun actool "$PWD/Resources/AppIcon.icon" \
    --compile "$PWD/.build/icon" --platform macosx --target-device mac \
    --minimum-deployment-target 26.0 --app-icon AppIcon --standalone-icon-behavior all \
    --output-partial-info-plist "$PWD/.build/icon/AppIcon.plist"
cp .build/icon/Assets.car .build/icon/AppIcon.icns Resources/
```

Commit the edited source, `Assets.car`, and `AppIcon.icns` together.

## Prepare a release

Each push to `main` runs [CI](../.github/workflows/ci.yml) on the last commit in the push. [Release](../.github/workflows/release.yml) runs when you push a new version tag such as `v0.0.1` on a commit from `main`. Both workflows skip jobs outside `vladikopl01/minuto`.

Both workflows run **Quality** on Ubuntu and **Test & Build** on macOS 26 in parallel. On `main`, **Check** passes only when both jobs succeed. GitHub keeps the verified ZIP as a workflow artifact for seven days.

For a release, **Quality** generates `release-notes.md` from Git history. **Test & Build** verifies that the commit is on `main` and writes the tag version and public update key into the bundled `Info.plist` before signing. It packages the app, then uses Sparkle to sign the ZIP and generate a signed `appcast.xml` update feed. Once both jobs pass, **Draft release** verifies the artifact digests and checks that the tag still points to the tested commit. It uses the Markdown as the draft body and attaches the ZIP and the feed. Only that job can write to the repository. Review the draft and downloads before publishing.

### Configure automatic updates

The local build never starts an updater. Tagged builds use [Sparkle](https://sparkle-project.org/documentation/) with automatic checks and installation off by default. Before the first release with Sparkle, configure the signing key once.

1. Run `sh scripts/build-app.sh` to fetch the pinned tools. Run `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account Minuto` to create the Ed25519 key in Keychain.
2. Set the GitHub Actions repository variable `SPARKLE_PUBLIC_KEY` to the public key. Store the corresponding private key as the Actions secret `SPARKLE_PRIVATE_KEY`. Use the same tool with `--account Minuto -x` and a private file outside the repository to export it. Keep a secure backup and remove the temporary export.
3. Keep the same key pair for later releases. The workflow fails if it cannot sign an update for the bundled key. Only the signing step on the release tag receives the secret.

The first version with Sparkle requires a manual installation for people running v0.0.1 or v0.0.2. Published releases serve the feed at `https://github.com/vladikopl01/minuto/releases/latest/download/appcast.xml`. Each feed points to the ZIP for its exact tag. Minuto verifies the feed, app identifier and archive signature before extraction. Sparkle signing is independent of the app’s ad hoc macOS signature. The app still skips Apple notarization.

### Release notes

Use a one-line Conventional Commit subject for direct pushes and for the final commit when squashing a pull request. The scope is optional. For example, `fix(timer): resume after unlock` becomes **Timer** · Resume after unlock. Commit bodies, PR labels and separate release notes files are unnecessary.

[git-cliff](../cliff.toml) groups `feat`, `fix` and `perf` under **New features**, **Bug fixes** and **Performance improvements**. **Other changes** includes every remaining type, such as `docs`, `build`, `ci`, `test` and `chore`, plus subjects without a type. Empty sections are omitted.

The expandable **Full changelog** lists each non-merge commit with its original subject, Git author name and a link to the diff. It also links to a comparison with the previous reachable `vX.Y.Z` release. The first release links to the history at its tag.

Preview the next release locally from a full checkout with tags. To reproduce an existing release, check out its tag and replace `--unreleased` with `--current`.

```sh
.build/lint-tools/git-cliff --offline --no-exec --unreleased
```
