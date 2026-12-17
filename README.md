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
  <img src="docs/images/duration.png" width="352" alt="Minuto in light mode with a 30-minute Focus timer selected, saved timers, and a switch to Break">
  <img src="docs/images/countdown.png" width="352" alt="A running break with 12:12 left, its estimated finish time, and separate break totals">
</p>

## Resource usage

Closing the popover stops its once-a-second refresh. In the menu bar, **Default** shows seconds only in the final minute. **Clock** shows them throughout.

| Timer state | Average CPU (one core) | Average memory |
| --- | ---: | ---: |
| Idle after use | <0.01% | 27.0 MiB |
| Running · Default format | 0.03% | 26.5 MiB |
| Running · Clock format | 0.48% | 26.6 MiB |

Each row shows one two-minute measurement of the v0.0.4 test build on an M2 MacBook Air with the popover closed.

<details>
<summary>How we measured Minuto</summary>

We built [c7ac209](https://github.com/vladikopl01/minuto/commit/c7ac2092df8fbd1e4ce7a9c2f2d810605e194a51) in release mode and ran it on an 8 GB MacBook Air with macOS 26.7.3. Sparkle was loaded with automatic checks and downloads off.

With the Mac awake and unlocked, a test driver using separate history started a 30-minute Focus timer and closed the popover. It sampled Default and Clock before the final minute, then stopped the timer to measure idle usage.

A separate process sampled Minuto’s physical memory footprint once a second. CPU usage is the app’s user and system CPU time divided by elapsed time. The figures include the test driver and exclude other processes such as WindowServer.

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

- **Menu bar timer** — See when the timer will end. Pause, resume, stop, or add 5, 10, or 30 minutes.
- **Focus and breaks** — Each mode remembers its last duration and shows its own totals. When a session ends, start the next one or repeat the full duration, including extra minutes.
- **Saved timers** — Save up to three durations per mode in **Settings → Sessions**. Break starts at 15 minutes, with 5m, 15m, and 30m presets.
- **Quick access** — Launch Minuto at login and set a global shortcut to start, pause, or resume from any app. Both are optional.
- **Notifications and sounds** — In **Settings → Timer**, preview a Minuto tone, pick a Mac alert or the default notification sound, or choose your own audio file. Banners and sounds can be turned off separately.
- **Automatic pausing** — By default, the timer pauses when your Mac sleeps or locks and resumes once it’s awake and unlocked.
- **Local history** — Click **•••** beside a session or right-click it to change its mode or delete it. Press ⌘Z to undo while History is open. Only Focus time counts toward the daily goal, including partial sessions.
- **Optional updates** — Turn on automatic updates in **Settings → Updates**. They install when you quit. If you request an update while a timer is running or paused, Minuto waits until the session ends before restarting.

## Build from source

Use Apple’s Command Line Tools or Xcode with Swift 6.2 or later.

```sh
git clone https://github.com/vladikopl01/minuto.git
cd minuto
sh scripts/build-app.sh
open .build/Minuto.app
```

See the [development guide](docs/development.md) to run tests, update the app icon, or prepare a release.
