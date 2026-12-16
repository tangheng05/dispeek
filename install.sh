#!/bin/sh
# Downloads the latest dispeek release and installs it into Applications.
set -e

if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 26 ]; then
    echo "dispeek needs macOS 26 or later." >&2
    exit 1
fi
if [ "$(uname -m)" != arm64 ]; then
    echo "dispeek needs a Mac with Apple Silicon." >&2
    exit 1
fi

dest=/Applications
[ -w "$dest" ] || dest="$HOME/Applications"
mkdir -p "$dest"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "Downloading dispeek..."
curl -fsSL https://github.com/tangheng05/dispeek/releases/latest/download/Dispeek.zip -o "$tmp/Dispeek.zip"
ditto -x -k "$tmp/Dispeek.zip" "$tmp"

pkill -x DispeekApp 2>/dev/null || true
rm -rf "$dest/Dispeek.app"
mv "$tmp/Dispeek.app" "$dest/"
xattr -dr com.apple.quarantine "$dest/Dispeek.app" 2>/dev/null || true
open "$dest/Dispeek.app"

echo "Installed to $dest. Look for the monitor icon in your menu bar."
