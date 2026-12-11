#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product SessionShelf
bin="$(swift build -c release --show-bin-path)"
app="build/SessionShelf.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/SessionShelf" "$app/Contents/MacOS/SessionShelf"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
for language in Sources/ShelfCore/Resources/*.lproj; do
    plutil -lint "$language/Localizable.strings" "$language/InfoPlist.strings"
    ditto "$language" "$app/Contents/Resources/$(basename "$language")"
done
swift scripts/icon.swift build/SessionShelf.iconset
iconutil -c icns build/SessionShelf.iconset -o "$app/Contents/Resources/SessionShelf.icns"
codesign --force --sign - --identifier com.josefelipetto.SessionShelf "$app"
codesign --verify --strict "$app"
printf '%s\n' "$PWD/$app"
