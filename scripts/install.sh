#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/SessionShelf.app"
dest="$HOME/Applications/SessionShelf.app"
if [ ! -x "$app/Contents/MacOS/SessionShelf" ]; then
    echo 'Execute scripts/build.sh primeiro.' >&2
    exit 1
fi
if [ -e "$dest" ]; then
    id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$dest/Contents/Info.plist")
    if [ "$id" != "com.josefelipetto.SessionShelf" ]; then
        echo 'Já existe outro aplicativo com esse nome.' >&2
        exit 1
    fi
    if /usr/bin/pgrep -x SessionShelf >/dev/null; then
        echo 'Saia do SessionShelf pelo menu antes de atualizar.' >&2
        exit 1
    fi
fi
mkdir -p "$HOME/Applications"
ditto "$app" "$dest"
codesign --verify --strict "$dest"
open -g "$dest"
