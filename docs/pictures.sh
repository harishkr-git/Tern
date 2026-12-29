#!/bin/bash
# Takes the pictures for the README: docs/pictures.sh [shot,shot...]   Needs ffmpeg. Leave the Mac alone while it runs.
# Tern gets an invented home folder and settings of its own, so nothing personal can end up in a picture.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=".build/showcase"; mkdir -p "$tmp"; tmp="$(cd "$tmp" && pwd)"
home="/Users/Shared/Mira" # the details pane shows this path
trip="$home/Documents/Tern expedition"
swift build -c release
if [ -e "$home" ] && [ ! -e "$home/.tern-demo" ]; then echo "$home is already there and isn't ours."; exit 1; fi
if [ ! -d "$home" ]; then
  mkdir -p "$home"; touch "$home/.tern-demo"
  swift docs/make-demo.swift "$home"
  ffmpeg -v error -y -f lavfi -i "aevalsrc='0.25*sin(2*PI*(2200+500*sin(2*PI*5*t))*t)*lt(mod(t,0.8),0.3)':d=42" -metadata title="Dawn chorus" -metadata artist="Mira" -metadata album="Tern expedition" "$trip/Dawn chorus.mp3"
  ffmpeg -v error -y -loop 1 -i "$home/Pictures/Iceland/Midnight sun.jpg" -vf "scale=2400:-2,crop=1920:1080:x='t*40':y=60,fps=24" -t 6 -pix_fmt yuv420p "$trip/Sunrise.mp4"
  (cd "$trip" && zip -qr Permits.zip Permits Interviews Drafts)
fi
rm -rf "$tmp/data" "$tmp/out"; mkdir -p "$tmp/data"
env CFFIXED_USER_HOME="$home" TERN_DATA="$tmp/data" ${1:+TERN_SHOTS="$1"} "$(swift build -c release --show-bin-path)/Tern" --showcase "$tmp/out" -AppleShowScrollBars WhenScrolling
rm -rf "$home"

# For the README: smaller files, and moving pictures of Quick Look and the color themes.
mkdir -p docs/images
cd "$tmp/out"
for f in *.png; do case "$f" in color-*) w=1100;; styles*) w=-1;; *) w=1800;; esac; ffmpeg -v error -y -i "$f" -vf "scale=$w:$([ $w = -1 ] && echo -1 || echo -2):flags=lanczos" -q:v 3 "$OLDPWD/docs/images/${f%.png}.jpg" </dev/null & done; wait
if ls look-*.png >/dev/null 2>&1; then
  ffmpeg -v error -y -framerate 1/1.6 -start_number 1 -i look-%d.png -vf "scale=1000:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=200[p];[b][p]paletteuse=dither=sierra2_4a" "$OLDPWD/docs/images/quick-look.gif"
  rm -f "$OLDPWD"/docs/images/look-*.jpg
fi
if [ -e color-glacier.png ]; then
  n=0; mkdir -p themes; for t in glacier night-market dragonfruit cyanotype matcha-strawberry mariana riso-print kingfisher saffron-plum oil-slick verdigris arctic-tern skylight-dusk; do n=$((n + 1)); cp "color-$t.png" "themes/$n.png"; done
  ffmpeg -v error -y -framerate 1/1.3 -start_number 1 -i themes/%d.png -vf "scale=1000:-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=single[p];[b][p]paletteuse=new=1:dither=sierra2_4a" "$OLDPWD/docs/images/themes.gif"
fi
