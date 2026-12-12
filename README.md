# Minuto

Minuto is a lightweight menu bar timer for Apple silicon Macs running macOS 26 or later.

## Local development

Open `Package.swift` in Xcode or use Apple’s command-line tools. The build script creates an ad hoc-signed app in `.build`.

```sh
sh scripts/build-app.sh
open .build/Minuto.app
```

Run the timer tests with `sh scripts/test.sh`.

## Builds and releases

Each push to `main` runs the tests on macOS 26 and uploads `Minuto-macOS-arm64.zip` to GitHub Actions for seven days.

Pushing a version tag such as `v0.0.1` on a commit from `main` sets the app version from the tag, repeats those checks, and attaches the tested ZIP to a draft GitHub Release. The current build uses ad hoc signing for development. Public distribution requires the planned Developer ID signing and notarization step.
