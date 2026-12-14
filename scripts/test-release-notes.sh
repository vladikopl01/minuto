#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
config="$PWD/cliff.toml"
export PATH="$PWD/.build/lint-tools:$PATH"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

# Keep test tags, hooks and signing settings separate from the developer's repository.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
cd "$temp"
git init -q -b main
git config user.name "Minuto Test"
git config user.email "test@example.com"

render_notes() {
    git-cliff --config "$config" --offline --no-exec "$1" > notes.md
}

git commit -q --allow-empty -m "feat: add the timer"
git tag -a v0.0.1 -m "First release"
render_notes --current
test "$(grep '^### ' notes.md)" = '### New features'
grep -Fqx -- '- Add the timer.' notes.md
grep -Fq '/commits/v0.0.1)' notes.md

git commit -q --allow-empty -m "feat(timer): add break reminders (#12)" -m "Private body"
git switch -qc unlock
git commit -q --allow-empty -m "fix: resume after unlock."
git switch -q main
git merge -q --no-ff unlock -m "Merge pull request #13"
git tag v0.0.2-rc.1
git commit -q --allow-empty -m "perf(menu-bar): reduce refreshes"
git commit -q --allow-empty -m "ci: update checks"
git commit -q --allow-empty --author='Pat [Tools] <pat@example.com>' -m "test(timer): cover short sessions"
git commit -q --allow-empty -m 'Unexpected </details> ![image](url)'
render_notes --unreleased
grep -Fq '/compare/v0.0.1...HEAD)' notes.md

git tag v0.0.2
render_notes --current
sed '/^<details>/,$d' notes.md > summary.md
diff -u - summary.md <<'END'
### New features

- **Timer** · Add break reminders.

### Bug fixes

- Resume after unlock.

### Performance improvements

- **Menu bar** · Reduce refreshes.

### Other changes

- Update checks.
- **Timer** · Cover short sessions.
- Unexpected \</details\> !\[image\](url).

END
sed -n '/^<details>$/,/^<\/details>$/p' notes.md > full.md
grep -Fq 'feat(timer): add break reminders (#12) by Minuto Test' full.md
grep -Fq 'test(timer): cover short sessions by Pat \[Tools\]' full.md
grep -Fq '/compare/v0.0.1...v0.0.2)' full.md
grep -Fq 'Unexpected \</details\> !\[image\](url)' full.md
if grep -Fq 'Private body' notes.md; then exit 1; fi
git rev-list --no-merges v0.0.1..v0.0.2 | sort > expected
sed -n 's|.*/commit/\([0-9a-f]*\)).*|\1|p' full.md | sort > actual
diff -u expected actual
echo "Verified release notes"
