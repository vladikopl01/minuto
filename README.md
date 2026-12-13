# Minuto

Minuto is a lightweight menu bar timer for Apple silicon Macs running macOS 26 or later.

## Local development

Open `Package.swift` in Xcode or use Apple’s command-line tools. The build script creates an ad hoc-signed app in `.build`.

```sh
sh scripts/build-app.sh
open .build/Minuto.app
```

Run the timer tests with `sh scripts/test.sh`.

## App icon

Local builds use the precompiled Relay icon, so the Command Line Tools are enough. macOS chooses the icon appearance independently of Minuto’s window theme. To follow the system appearance, choose **System Settings → Appearance → Icon & widget style → Dark → Auto**.

Only changes to the artwork in `Resources/AppIcon.icon` require Xcode. To regenerate both resources with Xcode 26.6, run the following from the project root.

```sh
mkdir -p .build/icon
xcrun actool "$PWD/Resources/AppIcon.icon" \
    --compile "$PWD/.build/icon" --platform macosx --target-device mac \
    --minimum-deployment-target 26.0 --app-icon AppIcon --standalone-icon-behavior all \
    --output-partial-info-plist "$PWD/.build/icon/AppIcon.plist"
cp .build/icon/Assets.car .build/icon/AppIcon.icns Resources/
```

## Builds and releases

Each push to `main` runs the tests on macOS 26 and uploads `Minuto-macOS-arm64.zip` to GitHub Actions for seven days.

Pushing a version tag such as `v0.0.1` on a commit from `main` sets the app version from the tag, repeats those checks, and attaches the tested ZIP to a draft GitHub Release. The current build uses ad hoc signing for development. Public distribution requires the planned Developer ID signing and notarization step.
