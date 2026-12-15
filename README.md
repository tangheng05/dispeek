# dispeek

A small macOS menu bar app for your external monitor: sharp HiDPI scaling, resolution and refresh rate,
hardware brightness, and nothing else.

> Early development. Nothing to install yet.

## What it will do

- Show the monitor's mode at a glance (for example "1920×1080 HiDPI · 144 Hz") and switch sizes and
  refresh rates in one click.
- Set up HiDPI sizes like "looks like 1920×1080" on a 1440p monitor, so text stays sharp at a bigger size.
- Keep your chosen mode after sleep and replugging.
- Revert a refresh-rate change by itself if you don't confirm it (no stuck black screen).
- Hardware brightness and contrast over DDC, from the menu bar or the brightness keys.
- Presets like "Big text" and "More space", and a `dispeek` command for scripts.

## What it never does

- Change the built-in display.
- Run anything as root in the background. Setting up HiDPI asks for your password once, through the
  standard macOS prompt, to write one display override file.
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
