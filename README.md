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
  <img src="docs/images/duration.png" width="352" alt="A 30-minute Focus timer in light mode with a finish-time preview and the Focus until option">
  <img src="docs/images/countdown.png" width="352" alt="A Break timer in dark mode with 12:12 remaining and live totals for today and all time">
</p>

## Resource usage

Minuto refreshes the popover’s countdown and live totals only while it’s open. In the menu bar, **Default** shows seconds only in the final minute. **Clock** shows them throughout.

| Timer state | Average CPU (one core) | Average memory |
| --- | ---: | ---: |
| Idle after use | 0.03% | 27.0 MiB |
| Running · Default format | 0.02% | 26.4 MiB |
| Running · Clock format | 0.52% | 26.5 MiB |

Each row shows one two-minute measurement of the v0.0.5 test build on an M2 MacBook Air with the popover closed.

<details>
<summary>How we measured Minuto</summary>

We built [8257583](https://github.com/vladikopl01/minuto/commit/82575834448fe09f1be50eec45f74c29938b5a89) in release mode and ran it on an 8 GB MacBook Air with macOS 26.7.3. Sparkle was loaded with automatic checks and downloads off.

With the Mac awake and unlocked, a test driver using separate history started a 30-minute Focus timer and closed the popover. It sampled Default and Clock before the final minute. After stopping the timer, the driver waited 5.5 seconds before sampling idle usage, which can include the end of the eight-second Undo window.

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

These features and screenshots reflect the `main` branch. See [the latest release](https://github.com/vladikopl01/minuto/releases/latest) for what’s in the download.

- **Focus and Break** — Save up to three timers per mode. Preview the finish time or choose **Focus until…** to stop at a specific time.
- **Timer controls** — Pause, resume, add 5, 10, or 30 minutes, or repeat a completed timer. If you stop by mistake, you have eight seconds to undo.
- **Automatic pausing** — By default, the timer pauses when your Mac sleeps or locks and resumes when it’s awake and unlocked.
- **Extra time** — Add time from a completion notification. The extra minutes start when you click and count toward the same session. Set the amount or turn it off in **Settings → Timer**.
- **Completion sounds** — Use one sound or pick separate sounds for Focus and Break. Preview built-in tones or import your own. Banners and sounds work independently.
- **Live totals** — Track today’s and all-time totals for each mode as the timer runs. Only Focus time counts toward the optional daily goal.
- **Local history** — Jump to a date, change a session’s mode, or delete it. Press ⌘Z to undo an edit. Use **Share** to send or save all sessions as a CSV.
- **Quick access** — Launch at login, set a global start/pause shortcut, or use ⌘F and ⌘B to switch modes in the popover. See **Settings → Shortcuts** for the full list.
- **Optional updates** — Enable automatic updates in **Settings → Updates**. Minuto waits for running or paused sessions to end before restarting.

## Build from source

Use Apple’s Command Line Tools or Xcode with Swift 6.2 or later.

```sh
git clone https://github.com/vladikopl01/minuto.git
cd minuto
sh scripts/build-app.sh
open .build/Minuto.app
```

See the [development guide](docs/development.md) to run tests, update the app icon, or prepare a release.
