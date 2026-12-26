#!/bin/zsh
# Remakes the README pictures and demo. Needs ffmpeg (brew install ffmpeg) and a finished ./build.sh.
set -e
setopt pipefail
cd "${0:A:h}/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CAT=.build/release/DeskCat
$CAT --art docs
$CAT --demo | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s 1800x1120 -r 20 -i - \
  -c:v libx264 -crf 14 -pix_fmt yuv420p "$T/demo.mp4"
ffmpeg -loglevel error -y -i "$T/demo.mp4" -filter_complex \
  "fps=16,scale=760:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=200:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
  docs/demo.gif
[[ -n "$1" ]] && cp "$T/demo.mp4" "$1"
ls -lh docs
