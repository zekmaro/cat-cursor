#!/bin/zsh
# Makes the shareable videos in build/videos. Needs ffmpeg, Blender (for its numpy) and a finished ./build.sh.
#   docs/video.sh [wide|tall ...]
set -e
setopt pipefail null_glob
cd "${0:A:h}/.."
PY=(/Applications/Blender.app/Contents/Resources/*/python/bin/python3.*(N[1]))
mkdir -p build/videos
make() {
  local T=$(mktemp -d) S=1920x1080
  [[ $1 == tall ]] && S=1080x1920
  .build/release/DeskCat --demo $1 2>$T/events.txt | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s $S -r 60 -i - \
    -c:v h264_videotoolbox -b:v 9M -pix_fmt yuv420p $T/silent.mp4
  $PY docs/soundtrack.py $T/events.txt $T/sound.wav
  ffmpeg -loglevel error -y -i $T/silent.mp4 -i $T/sound.wav -c:v copy -af loudnorm=I=-15:TP=-1.5 -ar 48000 -c:a aac -b:a 192k \
    -shortest -movflags +faststart build/videos/desk-cat-$1.mp4
  cp $T/events.txt build/videos/$1-events.txt
  rm -rf $T
}
(( $# )) || set -- wide tall
for v in "$@"; do make $v & done
wait
ls -lh build/videos
