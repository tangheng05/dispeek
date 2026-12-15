# dispeek

A small macOS menu bar app for your external monitor: resolution and refresh rate that stay put,
with its own HiDPI sizes and hardware brightness planned.

> Early, v0.1. Resolution and refresh rate work today; brightness and HiDPI setup are still to come.

## What it does today

- The menu bar popover and tooltip show the current size and refresh rate.
- A slider over a short list of useful sizes, HiDPI-aware, plus a refresh rate menu. "Show all sizes" lists
  everything the monitor offers.
- Keeps your chosen mode after replugging and sleep ("Keep this mode after replug and sleep").
- Asks "Keep or revert" after a refresh-rate change, and reverts by itself after 15 seconds if you don't
  confirm (no stuck black screen).
- A `dispeek` command for scripts, built into the app binary.

## Planned

- Its own HiDPI sizes like "looks like 1920×1080" on a 1440p monitor (asks for your admin password once,
  through the standard macOS prompt).
- Hardware brightness and contrast over DDC, from the menu bar or the brightness keys.
- Presets like "Big text" and "More space".

## Command line

```
dispeek list [--json]                              List external displays
dispeek status [--json] [--display <name|id>]      Show the current and saved mode
dispeek modes [--all] [--display <name|id>]        List the modes you can pick
dispeek mode <size> [--hidpi|--lodpi] [--hz <rate>] [--display <name|id>]
                                                   Switch mode, e.g. mode 1920x1080 --hidpi --hz 144
```

`--display` is only needed with more than one external display. To get the command:
`ln -s /Applications/Dispeek.app/Contents/MacOS/DispeekApp /usr/local/bin/dispeek`.

## What it never does

- Change the built-in display.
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
