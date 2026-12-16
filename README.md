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
  <a href="#resource-usage">Resource usage</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img src="docs/images/duration.png" width="352" alt="Minuto in light mode, ready to start a 30-minute timer with quick adjustments of 5, 10, or 30 minutes">
  <img src="docs/images/countdown.png" width="352" alt="Minuto in dark mode with 22:12 remaining in the menu bar, Pause and Stop controls, and session totals">
</p>

## Resource usage

Closing the popover stops its once-a-second refresh. In the menu bar, **Default** shows seconds only in the final minute. **Clock** shows them throughout.

| Timer state | Average CPU (one core) | Average memory |
| --- | ---: | ---: |
| Idle after use | 0.01% | 23.8 MiB |
| Running · Default format | 0.04% | 23.6 MiB |
| Running · Clock format | 0.81% | 27.0 MiB |

We measured each state for two minutes on an M2 MacBook Air with the popover closed.

<details>
<summary>How we measured Minuto v0.0.1</summary>

We used a release build from [v0.0.1](https://github.com/vladikopl01/minuto/tree/v0.0.1) on an 8 GB MacBook Air running macOS 26.7.3. With the Mac awake and unlocked, a test driver using separate session history started a 30-minute timer, closed the popover, switched from Default to Clock, then stopped the timer.

A separate process sampled Minuto’s physical memory footprint once a second. CPU usage is the app’s user and system CPU time divided by elapsed time.

</details>

## Install

Minuto requires **macOS 26 or later** on a Mac with **Apple silicon**.

1. Go to [GitHub Releases](https://github.com/vladikopl01/minuto/releases) and download `Minuto-macOS-arm64.zip` under **Assets**. If no release is listed yet, you can [build from source](#build-from-source).
2. Open the ZIP, drag **Minuto.app** into **Applications**, then open Minuto.
3. Look for the clock with a dot on the right side of the menu bar. Minuto runs without a Dock icon.

### If macOS can’t verify Minuto

Minuto currently uses an ad hoc signature and hasn’t been notarized by Apple. macOS may block the first launch. If macOS says the app is damaged or will harm your Mac, stop. [Apple explains what each warning means](https://support.apple.com/en-us/102445).

Only continue if you trust the source and are sure the download hasn’t been altered. After trying to open Minuto, go to **System Settings → Privacy & Security**. Find Minuto under **Security**, choose **Open Anyway** if available, and confirm.

## Features

- **Menu bar timer** — Choose a preset or enter minutes. Start, pause, or stop the countdown and add 5, 10, or 30 minutes while it runs.
- **Focus and breaks** — Switch between **Focus** and **Break**. Each mode remembers its last duration and waits for you to start it.
- **Saved timers** — Save up to three durations per mode in **Settings → Sessions**. Break starts at 15 minutes, with 5m, 15m, and 30m presets.
- **Quick access** — Launch Minuto at login and set a global shortcut to start, pause, or resume from any app. Both are optional.
- **Timer notifications** — Choose **Repeat** in the alert to start a timer of the same length, including any extra minutes.
- **Automatic pausing** — By default, the timer pauses when your Mac sleeps or locks and resumes once it’s awake and unlocked.
- **Local history** — See the type, status, and duration of each session. Even partial focus sessions count toward your daily goal. Breaks appear separately.
- **Optional updates** — Release builds with a signed update feed can check for updates and install them after your timer ends. Manage this in **Settings → Updates**.

## Build from source

Use Apple’s Command Line Tools or Xcode with Swift 6.2 or later.

```sh
git clone https://github.com/vladikopl01/minuto.git
cd minuto
sh scripts/build-app.sh
open .build/Minuto.app
```

See the [development guide](docs/development.md) to run tests, update the app icon, or prepare a release.
