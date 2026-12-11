#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || (${1:-} != "" && ${1:-} != --smoke-test) ]]; then
    printf 'Usage: %s [--smoke-test]\n' "$0" >&2
    exit 64
fi
smoke="${1:-}"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { printf 'Invalid bundle version.\n' >&2; exit 1; }
name="SessionShelf-$version.dmg"

./scripts/build.sh --universal
work="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
mount="$work/mount"
mounted=false
cleanup() {
    if $mounted; then
        hdiutil detach "$mount" -quiet || { printf 'Could not detach %s; retained staging files.\n' "$mount" >&2; return 1; }
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$work/stage" "$mount"
ditto build/universal/SessionShelf.app "$work/stage/SessionShelf.app"
ln -s /Applications "$work/stage/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname SessionShelf -srcfolder "$work/stage" "$work/$name"
hdiutil verify -quiet "$work/$name"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$work/$name"
mounted=true
app="$mount/SessionShelf.app"
[[ "$(readlink "$mount/Applications")" == /Applications ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")" == "$version" ]]
codesign --verify --strict --all-architectures "$app"
lipo "$app/Contents/MacOS/SessionShelf" -verify_arch arm64 x86_64
if [[ "$smoke" == --smoke-test ]]; then
    "$app/Contents/MacOS/SessionShelf" --render-demo "$work/demo"
    [[ -s "$work/demo/folders-en.png" ]]
fi
hdiutil detach -quiet "$mount"
mounted=false
mv -f "$work/$name" "build/$name"
shasum -a 256 "build/$name"
