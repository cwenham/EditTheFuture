#!/bin/zsh
# Makes the README's pictures in docs/images from the real panel, drawn off the screen with made-up
# scenarios (Sources/etf-tour). Run it again when the panel's look changes. Needs ffmpeg.
#
#   scripts/make-tour.sh                  every picture
#   scripts/make-tour.sh pandemic panel   just those

set -euo pipefail
cd "$(dirname "$0")/.."
command -v ffmpeg >/dev/null || { echo "ffmpeg is needed: brew install ffmpeg"; exit 1; }

frames=$(mktemp -d)
trap 'rm -rf "$frames"' EXIT
swift run -c release etf-tour "$frames" "$@"

mkdir -p docs/images
for scene in "$frames"/*(/); do
    name=${scene:t}
    if [[ -e "$scene/0001.png" ]]; then
        # One palette for the whole GIF and no dithering keep the flat colours clean. Without alpha,
        # each frame holds only what changed, which makes the file a tenth of the size.
        ffmpeg -v error -y -framerate 20 -i "$scene/%04d.png" -filter_complex \
            "format=rgb24,scale=1000:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160:stats_mode=full[p];[b][p]paletteuse=dither=none" \
            "docs/images/$name.gif"
        echo "docs/images/$name.gif: $(du -h "docs/images/$name.gif" | cut -f1 | tr -d ' ')"
    else
        ffmpeg -v error -y -i "$scene/0000.png" -vf "format=rgb24,scale=2000:-1:flags=lanczos" -compression_level 9 "docs/images/$name.png"
        echo "docs/images/$name.png: $(du -h "docs/images/$name.png" | cut -f1 | tr -d ' ')"
    fi
done
