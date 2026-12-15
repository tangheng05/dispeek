# dispeek

A small macOS menu bar app for your external monitor: resolution and refresh rate that stay put,
with its own HiDPI sizes, and brightness and contrast.

> Early, v0.3. Resolution, refresh rate, HiDPI sizes, brightness and contrast work today.

## What it does today

- The menu bar popover and tooltip show the current size and refresh rate.
- A slider over a short list of useful sizes, HiDPI-aware, plus a refresh rate menu. "Show all sizes" lists
  everything the monitor offers.
- Keeps your chosen mode after replugging and sleep ("Keep this mode after replug and sleep").
- Asks "Keep or revert" after a refresh-rate change, and reverts by itself after 15 seconds if you don't
  confirm (no stuck black screen).
- A `dispeek` command for scripts, built into the app binary.
- Its own HiDPI sizes, 62.5, 75, 80 and 90 % of native (1920×1080 HiDPI on a 1440p panel, for example),
  from "Add HiDPI sizes" in the popover or `dispeek hidpi`.
- One Brightness slider for the monitor. Above the small mark it sets the monitor's own backlight over DDC.
  Below it the backlight stays at its lowest and dispeek dims the picture further, never below a quarter.
  Quitting puts the picture back to normal.
- A Contrast slider. Both only work if the monitor answers DDC on that connection; otherwise the popover
  says so.
- A Brightness slider for the MacBook's built-in display, in its own section at the top.
- Launch at login, one switch above Quit.
- Reads brightness when a monitor connects, when you open the popover, after a `dispeek` command changes it,
  and once more when the screens wake if the monitor didn't answer. dispeek never changes the monitor's own
  brightness by itself. If you had dimmed below the mark, that dimming comes back after launch, replug and
  wake. Hold Shift while dispeek starts to turn brightness control off for that session.

Adding HiDPI sizes asks for your admin password, backs up another app's file to
`~/Library/Application Support/dispeek/backups` first (Remove puts it back), and takes effect after you
unplug and replug the monitor or restart.

## Planned

- Brightness keys for the external monitor.
- Presets like "Big text" and "More space".
- A Settings window.
- A release.

## Command line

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
```

`brightness` only changes the monitor's own backlight; it doesn't dim below it. The popover's percentages
cover both parts, so they differ from the command's, which is the monitor's own backlight (62 % in the
popover is about 49 % there).

`--display` is only needed with more than one external display. To get the command:
`ln -s /Applications/Dispeek.app/Contents/MacOS/DispeekApp /usr/local/bin/dispeek`.

## Switching from BetterDisplay

1. In dispeek, choose "Add HiDPI sizes". BetterDisplay's file is backed up first.
2. Quit BetterDisplay.
3. Run `brew uninstall --cask --zap betterdisplay` and check Login Items.
4. Unplug and replug the monitor.

## What it never does

- Change the built-in display, other than its brightness when you move its slider.
- Touch any file except the one HiDPI file and its vendor folder (with your password), backups in
  `~/Library/Application Support/dispeek`, a temp file, and its own preferences.
- Run anything as root in the background.
- Connect to the internet.
- Poll in the background.

## Requirements

macOS 26 or later on Apple Silicon.

## Build

```sh
swift build     # debug build
swift test      # run the tests
make app        # release build into build/Dispeek.app
make install    # make app, then copy to /Applications and open
```

## License

MIT
