<p align="center">
  <img src="assets/icon.png" width="128" alt="dispeek app icon">
</p>

<h1 align="center">dispeek</h1>

<p align="center">
  A small menu bar app for your external monitor: sharp HiDPI sizes, refresh rate,<br>
  real hardware brightness and contrast, and presets. A lighter stand-in for BetterDisplay.
</p>

<p align="center">
  <a href="https://github.com/tangheng05/dispeek/actions/workflows/ci.yml"><img src="https://github.com/tangheng05/dispeek/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-555" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Apple%20Silicon-only-555" alt="Apple Silicon only">
  <img src="https://img.shields.io/badge/license-MIT-555" alt="MIT license">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/popover-dark.png">
    <img src="assets/popover-light.png" width="300" alt="dispeek popover with brightness, contrast, resolution, refresh rate and presets">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/settings-dark.png">
    <img src="assets/settings-light.png" width="440" alt="dispeek settings with HiDPI sizes and presets">
  </picture>
</p>

<sub>Screenshots are rendered with sample data.</sub>

## Install

```sh
brew install --cask tangheng05/tap/dispeek
```

Or without Homebrew:

```sh
curl -fsSL https://raw.githubusercontent.com/tangheng05/dispeek/main/install.sh | sh
```

dispeek needs macOS 26 or later on Apple Silicon. It isn't notarized; both methods clear the quarantine
flag so it opens without the "Open Anyway" step.

## Why

A 1440p monitor at its native size has small text, and the bigger sizes macOS offers for it look blurry.
dispeek adds HiDPI sizes, so you can have text the size of 1080p drawn sharply on all 2560 × 1440 pixels. It also keeps that mode after replugging and sleep, and sets the monitor's own
backlight instead of just darkening the picture.

## What it does

- **Resolution.** A slider over a short list of useful sizes, HiDPI-aware, plus a refresh rate menu.
  "Show all sizes" lists everything the monitor offers.
- **HiDPI sizes.** Its own sizes at 62.5, 75, 80 and 90 % of native (1920 × 1080 HiDPI on a 1440p panel, for
  example), or any you tick in Settings.
- **Keeps your mode** after replugging and sleep, and your brightness and contrast after replugging (some
  monitors forget values set over DDC).
- **Safe refresh changes.** After a refresh rate change it asks "Keep or revert", and reverts by itself after
  15 seconds if you don't answer, so a black screen never gets stuck.
- **Brightness.** One slider for the monitor. Above the small mark it sets the monitor's own backlight over
  DDC; below it the backlight stays at its lowest and dispeek dims the picture further, never below a quarter.
  Quitting puts the picture back to normal.
- **Contrast**, over DDC too, in Settings → Displays. Brightness and contrast only work if the monitor answers DDC on that connection; otherwise the
  popover says so.
- **The MacBook's own screen** gets a brightness slider at the top. dispeek never changes anything else
  about it.
- **Brightness keys.** Off until you turn it on in Settings, and it needs Accessibility. The keys then change
  the brightness of the screen under the pointer, with dispeek's own on-screen indicator. Hold Option and
  Shift for fine steps.
- **Launch at login**, from the popover or Settings.

## Presets

A preset saves a size (with HiDPI and refresh rate), a brightness and a contrast, each optional, for one
monitor. Pick one from the popover, give it a shortcut such as ⌃⌥1 that works in every app (use ⌃ or ⌥ with another modifier, or a function key), or run
`dispeek preset <name>`. "Add preset from current settings" in Settings saves what you have now.

## Command line

Homebrew puts a `dispeek` command on your PATH. Otherwise:
`ln -s /Applications/Dispeek.app/Contents/MacOS/DispeekApp /usr/local/bin/dispeek`.

```
dispeek list [--json]                              List external displays
dispeek status [--json] [--display <name|id>]      Show the current and saved mode
dispeek modes [--all] [--display <name|id>]        List the modes you can pick
dispeek mode <size> [--hidpi|--lodpi] [--hz <rate>] [--display <name|id>]
                                                   Switch mode, e.g. mode 1920x1080 --hidpi --hz 144
dispeek hidpi status|remove [--display <name|id>]  Show or remove dispeek's HiDPI sizes
dispeek hidpi install [--sizes <list>] [--display <name|id>]
                                                   Add HiDPI sizes, e.g. --sizes 1920x1080,2048x1152
dispeek brightness [<0-100>|+<n>|-<n>] [--display <name|id>]
                                                   Show or set the monitor's brightness
dispeek contrast [<0-100>|+<n>|-<n>] [--display <name|id>]
                                                   Show or set the monitor's contrast
dispeek preset [<name>] [--display <name|id>]      List presets, or apply one
```

`--display` is only needed with more than one external display. `brightness` sets the monitor's own
backlight only, so its numbers differ from the popover's, which also cover the dimming below it (62 % in the
popover is about 49 % there).

## Good to know

- Adding HiDPI sizes asks for your admin password and takes effect after you unplug and replug the monitor
  or restart. If another app's file is there, it's backed up to `~/Library/Application Support/dispeek/backups`
  first, and Remove puts it back.
- If a monitor misbehaves, hold Shift while dispeek starts. Brightness and contrast commands stay off until
  the next start.

## Moving from BetterDisplay

1. Install dispeek and check it lists your monitor and switches modes. It works with BetterDisplay's HiDPI file
   still in place.
2. In Settings → Displays, choose "Add HiDPI sizes". dispeek backs up BetterDisplay's file and writes its own.
3. Quit BetterDisplay, run `brew uninstall --cask --zap betterdisplay`, and check Login Items for leftovers.
4. Unplug and replug the monitor. dispeek restores the mode you picked.

## What dispeek touches

- **Display modes**, through the public macOS API. Never the built-in display, except its brightness.
- **One HiDPI file** and its vendor folder under `/Library/Displays`, only when you add or remove sizes, and only
  after the admin password prompt. If another app's file is there, it's copied to
  `~/Library/Application Support/dispeek/backups/` first, and Remove puts it back.
- **The monitor's brightness and contrast**, over DDC.
- **Its own preferences**, and nothing else. No network, no telemetry, no background root helper.

## Troubleshooting

- **No HiDPI sizes.** Add them in Settings → Displays, then unplug and replug the monitor.
- **HiDPI sizes vanish on another cable.** The monitor can report different IDs over DisplayPort and HDMI. Add the
  sizes again while connected that way.
- **No brightness slider.** The monitor doesn't answer DDC on this connection. Try another port or cable.
- **Brightness keys do nothing.** Turn them on in Settings → General and allow dispeek in Accessibility. macOS drops
  that permission when the signature changes, which is why releases are signed with a stable certificate.
- **Two apps fighting over the mode.** Quit BetterDisplay.

## What it never does

- Change the built-in display, other than its brightness when you move its slider.
- Touch any file except the one HiDPI file and its vendor folder (with your password), backups in
  `~/Library/Application Support/dispeek`, a temp file, and its own preferences.
- Run anything as root in the background.
- Connect to the internet.
- Poll in the background. It works when a display changes, the Mac wakes, or you use it.

## Build from source

You need macOS 26 and Xcode 26.

```sh
make install     # builds, copies to /Applications and opens it
make test
make app SIGN_IDENTITY=dispeek   # sign with a stable identity, see below
make snapshots   # renders the UI to build/snapshots
make energy      # runs the app for a minute and checks CPU and memory
```

Brightness keys need the Accessibility permission, and macOS drops it when the app's signature changes. The
default ad hoc signature changes on every build, so run `scripts/make-signing-cert.sh` once to make a local
`dispeek` certificate, then build with `SIGN_IDENTITY=dispeek` and the permission stays across rebuilds.

## Releasing

Bump `CFBundleShortVersionString` in `Resources/Info.plist`, commit, then run `scripts/publish.sh`. It pushes
a `v<version>` tag, and the Release workflow tests, builds and publishes the GitHub release and updates the
cask in [homebrew-tap](https://github.com/tangheng05/homebrew-tap). A tag with a suffix like `v0.5.0-rc1`
makes a prerelease and leaves the cask alone. The cask update needs a `TAP_TOKEN` repository secret.

## Roadmap

- [x] Resolution and refresh rate, kept after replug and sleep
- [x] Its own HiDPI sizes, replacing BetterDisplay's
- [x] Hardware brightness and contrast over DDC
- [x] Presets, shortcuts and a Settings window
- [x] First release on Homebrew
- [x] Brightness keys for the external monitor, with an on-screen indicator
- [ ] Notarized releases

## License

MIT
