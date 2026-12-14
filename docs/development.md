# Developing Minuto

[Build Minuto from source](../README.md#build-from-source) or open `Package.swift` in Xcode. Run the following commands from the repository root.

## Test and package

```sh
sh scripts/test.sh
sh scripts/build-app.sh
```

The build script creates `.build/Minuto.app` for Apple silicon, checks that both icon appearances are present, and verifies the ad hoc signature.

## Update the app icon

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

Each push to `main` runs the [Minuto workflow](../.github/workflows/minuto.yml) on macOS 26. It tests and packages the app, verifies the signature after extracting the ZIP, and keeps `Minuto-macOS-arm64.zip` as a workflow artifact for seven days.

Pushing a version tag such as `v0.0.1` on a commit from `main` sets the app version from the tag, repeats the checks, and attaches the tested ZIP to a draft GitHub Release. Review the draft and its download before publishing. The workflow currently uses ad hoc signing and skips Apple notarization.
