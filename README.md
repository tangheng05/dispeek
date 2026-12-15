# dispeek

A small macOS menu bar app for your external monitor: resolution and refresh rate that stay put,
with its own HiDPI sizes. Hardware brightness is planned.

> Early, v0.2. Resolution, refresh rate and HiDPI sizes work today; brightness is still to come.

## What it does today

- The menu bar popover and tooltip show the current size and refresh rate.
- A slider over a short list of useful sizes, HiDPI-aware, plus a refresh rate menu. "Show all sizes" lists
  everything the monitor offers.
- Keeps your chosen mode after replugging and sleep ("Keep this mode after replug and sleep").
- Asks "Keep or revert" after a refresh-rate change, and reverts by itself after 15 seconds if you don't
  confirm (no stuck black screen).
- Adds its own HiDPI sizes for the monitor, such as "looks like 1920×1080" on a 1440p panel. The default
  sizes are 62.5, 75, 80 and 90 % of native (1600×900, 1920×1080, 2048×1152 and 2304×1296 on 2560×1440).
  It asks for your admin password once, through the standard macOS prompt. If another app's file is there,
  it is backed up first to `~/Library/Application Support/dispeek/backups`, and Remove puts it back.
  Unplug and replug the monitor, or restart, to apply the change. Use "Add HiDPI sizes" / "Remove HiDPI
  sizes" in the popover's expanded section, or `dispeek hidpi`.
- A `dispeek` command for scripts, built into the app binary.

## Planned

- Hardware brightness and contrast over DDC, from the menu bar or the brightness keys.
- A brightness slider for the built-in display.
- Presets like "Big text" and "More space".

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
```

`--display` is only needed with more than one external display. To get the command:
`ln -s /Applications/Dispeek.app/Contents/MacOS/DispeekApp /usr/local/bin/dispeek`.

## Switching from BetterDisplay

1. In dispeek, choose "Add HiDPI sizes". BetterDisplay's file is backed up first.
2. Quit BetterDisplay.
3. Run `brew uninstall --cask --zap betterdisplay` and check Login Items.
4. Unplug and replug the monitor.

## What it never does

- Change the built-in display.
- Touch any file except the one HiDPI file for your monitor (with your password) and its backup.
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
