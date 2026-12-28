#!/bin/bash
# Regenerate the README previews and the silent videos for Slack.
# Requires a macOS graphical session, the Swift toolchain and FFmpeg with libx264.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v ffmpeg >/dev/null || { echo 'FFmpeg is required.' >&2; exit 1; }
work="$PWD/.build/movie"
out="${1:-$PWD/docs}"
mkdir -p "$work/assets" "$out"
swift build -c debug --product SessionShelf
bin="$(swift build -c debug --show-bin-path)"
swiftc -parse-as-library -package-name sessionshelf -I "$bin/Modules" scripts/demo-scenes.swift \
    Sources/SessionShelf/{Store,DesktopFocus,ShelfView,ShelfPanel,SessionLabels,MenuSessionsView}.swift \
    "$bin"/ShelfCore.build/*.swift.o -lsqlite3 -o "$bin/demo-scenes"
"$bin/demo-scenes" "$work/assets"
swift scripts/icon.swift "$work/SessionShelf.iconset"
cp "$work/SessionShelf.iconset/icon_128x128.png" "$work/assets/icon.png"
cp docs/menu-counters-light.png "$work/assets/menu-counters.png"
swiftc -O scripts/demo-film.swift -o "$work/demo-film"
for lang in en pt; do
    name="session-shelf"
    if [[ "$lang" == pt ]]; then name="session-shelf-pt"; fi
    "$work/demo-film" "$work/assets" "$lang" frames | \
        ffmpeg -v error -y -f rawvideo -pixel_format bgr0 -video_size 1664x936 -framerate 30 -i pipe:0 \
        -vf 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p' -c:v libx264 -preset medium -crf 16 \
        -colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart -an "$work/$name.mp4"
    ffmpeg -v error -y -i "$work/$name.mp4" -filter_complex \
        "[0:v]fps=12,scale=960:540:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
        -loop 0 "$work/$name.gif"
    cp "$work/$name.mp4" "$work/$name.gif" "$out/"
done
