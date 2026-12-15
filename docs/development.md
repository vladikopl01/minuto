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

For a release, **Quality** generates `release-notes.md` from Git history. **Test & Build** verifies that the commit is on `main` and writes the tag version into the bundled `Info.plist` before signing. Once both jobs pass, **Draft release** verifies both artifact digests and checks that the tag still points to the tested commit. It uses the Markdown as the draft body and attaches only the ZIP. Only that job can write to the repository. Review the draft and its download before publishing. The app currently uses ad hoc signing and skips Apple notarization.

### Release notes

Use a one-line Conventional Commit subject for direct pushes and for the final commit when squashing a pull request. The scope is optional. For example, `fix(timer): resume after unlock` becomes **Timer** · Resume after unlock. Commit bodies, PR labels and separate release notes files are unnecessary.

[git-cliff](../cliff.toml) groups `feat`, `fix` and `perf` under **New features**, **Bug fixes** and **Performance improvements**. **Other changes** includes every remaining type, such as `docs`, `build`, `ci`, `test` and `chore`, plus subjects without a type. Empty sections are omitted.

The expandable **Full changelog** lists each non-merge commit with its original subject, Git author name and a link to the diff. It also links to a comparison with the previous reachable `vX.Y.Z` release. The first release links to the history at its tag.

Preview the next release locally from a full checkout with tags. To reproduce an existing release, check out its tag and replace `--unreleased` with `--current`.

```sh
.build/lint-tools/git-cliff --offline --no-exec --unreleased
```
