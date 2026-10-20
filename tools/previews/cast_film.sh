#!/bin/bash
# Films every body of the Nordic cast (tools/previews/cast_film.gd: walking on a turning stage, then sitting down on a
# chair and getting up) into small MP4 clips.
#   tools/previews/cast_film.sh <out-dir> [who,...] [suffix]     (default: every body, the owner's own included)
# Needs a real window and ffmpeg; offline. On a shared machine: ~/.local/bin/gpu-slot first.
cd "$(dirname "$0")/../.." || exit 1
. tools/godot_path.sh
out=${1:?out dir}
who=${2:-genesis,builder,correspondent,lab,townsfolk,you}
suffix=${3:-}
mkdir -p "$out"
for w in ${who//,/ }; do
	avi="$out/$w$suffix.avi"
	AGORA_PORT=1 timeout 900 "$GODOT" --path . --write-movie "$avi" --fixed-fps 30 --disable-vsync --resolution 720x900 \
		--script tools/previews/cast_film.gd -- --who="$w" > "$out/$w.log" 2>&1
	grep -q "FILM DONE" "$out/$w.log" || { echo "no film for $w: $out/$w.log"; exit 1; }
	ffmpeg -loglevel error -y -i "$avi" -vf "crop=in_h*0.72:in_h,scale=432:-2" -c:v libx264 -crf 28 -preset slow -pix_fmt yuv420p -an \
		"$out/$w$suffix.mp4" || exit 1
	rm -f "$avi" "$out/$w.log"
	echo "FILM $out/$w$suffix.mp4 ($(du -k "$out/$w$suffix.mp4" | cut -f1) KB)"
done
