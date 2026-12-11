#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-native}"
case "$mode" in
    native) destination="$PWD/build" ;;
    --universal) destination="$PWD/build/universal" ;;
    *) printf 'Usage: %s [--universal]\n' "$0" >&2; exit 64 ;;
esac
[[ $# -le 1 ]] || { printf 'Too many arguments.\n' >&2; exit 64; }

mkdir -p "$destination" .build
work="$(mktemp -d "$PWD/.build/assemble.XXXXXX")"
scratch=""
cleanup() {
    rm -rf "$work"
    if [[ -n "$scratch" ]]; then rm -rf "$scratch"; fi
}
trap cleanup EXIT
app="$work/SessionShelf.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

if [[ "$mode" == --universal ]]; then
    binaries=()
    target="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
    # SwiftPM embeds its scratch path as a development resource lookup fallback.
    # Keep the packager's home directory and checkout path out of distributed binaries.
    scratch="$(mktemp -d /private/tmp/SessionShelf-build.XXXXXX)"
    for architecture in arm64 x86_64; do
        args=(-c release --triple "$architecture-apple-macosx$target" --scratch-path "$scratch/$architecture"
              -Xswiftc -file-prefix-map -Xswiftc "$PWD=.")
        swift build "${args[@]}" --product SessionShelf
        binaries+=("$(swift build "${args[@]}" --show-bin-path)/SessionShelf")
    done
    lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/SessionShelf"
    lipo "$app/Contents/MacOS/SessionShelf" -verify_arch arm64 x86_64
else
    swift build -c release --product SessionShelf
    bin="$(swift build -c release --show-bin-path)"
    install -m 755 "$bin/SessionShelf" "$app/Contents/MacOS/SessionShelf"
fi

install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
for language in Sources/ShelfCore/Resources/*.lproj; do
    plutil -lint "$language/Localizable.strings" "$language/InfoPlist.strings"
    ditto "$language" "$app/Contents/Resources/$(basename "$language")"
done
swift scripts/icon.swift "$work/SessionShelf.iconset"
iconutil -c icns "$work/SessionShelf.iconset" -o "$app/Contents/Resources/SessionShelf.icns"
codesign --force --sign - --identifier com.josefelipetto.SessionShelf "$app"
codesign --verify --strict --all-architectures "$app"
if [[ -e "$destination/SessionShelf.app" ]]; then
    mv "$destination/SessionShelf.app" "$work/previous.app"
fi
if ! mv "$app" "$destination/SessionShelf.app"; then
    if [[ -e "$work/previous.app" ]]; then mv "$work/previous.app" "$destination/SessionShelf.app"; fi
    exit 1
fi
printf '%s\n' "$destination/SessionShelf.app"
