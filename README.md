<p align="center">
  <img src="docs/images/minuto.png" alt="" width="104" height="104">
</p>

<h1 align="center">Minuto</h1>

<p align="center">
  A lightweight timer for your Mac’s menu bar. See how much time is left without switching apps.
</p>

<p align="center">
  <a href="https://github.com/vladikopl01/minuto/releases">GitHub Releases</a> ·
  <a href="#install">Install</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img src="docs/images/duration.png" width="352" alt="Minuto in light mode, ready to start a 30-minute timer with quick adjustments of 5, 10, or 30 minutes">
  <img src="docs/images/countdown.png" width="352" alt="Minuto in dark mode with 22:12 remaining in the menu bar, Pause and Stop controls, and session totals">
</p>

## Install

Minuto requires **macOS 26 or later** on a Mac with **Apple silicon**.

1. Go to [GitHub Releases](https://github.com/vladikopl01/minuto/releases) and download `Minuto-macOS-arm64.zip` under **Assets**. If no release is listed yet, you can [build from source](#build-from-source).
2. Open the ZIP, drag **Minuto.app** into **Applications**, then open Minuto.
3. Look for the clock with a dot on the right side of the menu bar. Minuto runs without a Dock icon.

### If macOS can’t verify Minuto

Minuto currently uses an ad hoc signature and hasn’t been notarized by Apple. macOS may block the first launch. If macOS says the app is damaged or will harm your Mac, stop. [Apple explains what each warning means](https://support.apple.com/en-us/102445).

Only continue if you trust the source and are sure the download hasn’t been altered. After trying to open Minuto, go to **System Settings → Privacy & Security**. Find Minuto under **Security**, choose **Open Anyway** if available, and confirm.

## Start a timer

Click Minuto in the menu bar. Start with 30 minutes, type a new duration in whole minutes, or use the buttons to add or subtract 1, 5, 10, or 30 minutes. Click **Start Timer** or press **Return**. Minuto remembers the last duration you used.

Close the popover and the countdown stays in the menu bar. Click it again to **Pause**, **Resume**, or **Stop**. When time runs out, the clock turns into a bell.

**Previous** shows your last session. **Today** and **All time** add up the time your timer ran, excluding pauses. If you click **Stop** or **Quit** 18 minutes into a 30-minute timer, Minuto saves 18 minutes.

Session history stays on this Mac in `~/Library/Application Support/Minuto/Sessions.json`. Minuto works offline and doesn’t sync sessions between devices.

## Settings

With the popover open, click **Settings** or press **⌘,**.

- **Timer** — **Pause on sleep or lock** is on by default. Minuto resumes once your Mac is awake and unlocked. A timer you paused yourself stays paused. Turn on **Timer notifications** for a macOS alert and sound when time runs out.
- **Appearance** — Choose **System**, **Light**, or **Dark**. Set **Menu bar time format** to **Default** (`2h 20m`), **Compact** (`140m`), or **Clock** (`2:20:00`). Default and Compact show seconds in the final minute.

## Build from source

Use Apple’s Command Line Tools or Xcode with Swift 6.2 or later.

```sh
git clone https://github.com/vladikopl01/minuto.git
cd minuto
sh scripts/build-app.sh
open .build/Minuto.app
```

See the [development guide](docs/development.md) to run tests, update the app icon, or prepare a release.
