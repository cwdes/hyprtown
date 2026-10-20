#!/bin/bash
# Every body of the Nordic cast in every pose the game puts it in (tools/previews/cast_fit.gd), for judging how the
# clothes sit on the body: per body two rows (standing front, side and back, walking, striding, talking, seated in an
# upright chair; then lounging, typing at a desk, stamping, slumped, leaning on a table, pointing, at work), a close
# turntable of the head, shoulders and hands, and one contact sheet of them all.
#   tools/previews/cast_fit.sh <out-dir> [who,...]      (default: every body, the owner's own included)
# Needs a real window and ImageMagick; offline (AGORA_PORT=1). On a shared machine: ~/.local/bin/gpu-slot first.
cd "$(dirname "$0")/../.." || exit 1
set -e
out=${1:?out dir}
who=${2:-genesis,builder,correspondent,lab,townsfolk,you}
mkdir -p "$out"
font=$(fc-match -f '%{file}' 'sans' 2>/dev/null || true)
shot() { # name, poses, camera, size, spacing
	AGORA_PORT=1 tools/run_godot.sh 200 "$out/$1.log" --path . --script tools/shot.gd -- --window=1600x900 \
		--size="${4:-2400x900}" --build=res://tools/previews/cast_fit.gd --look=none --who="$w" --poses="$2" \
		--spacing="${5:-1.25}" --out="$out/$1" --cam="$3" --sheet=none --seconds=1.5 --wait=90
	[ -f "$out/${1}_0.png" ] || { echo "no picture for $1: $out/$1.log"; exit 1; }
	mv "$out/${1}_0.png" "$out/$1.png"
	rm -f "$out/$1.log"
}
sheet=()
for w in ${who//,/ }; do
	# Genesis stands 2.2 m: its rows and its close-up sit a little higher.
	y=1.1; head=1.3
	[ "$w" = genesis ] && { y=1.2; head=1.55; }
	shot "${w}_stand" front,side,back,walk,stride,talk,sit "3.75,$y,40 > 3.75,$y,0 @4.6"
	shot "${w}_work" lounge,type,stamp,slump,lean,point,work "3.75,1.0,40 > 3.75,1.0,0 @4.6"
	shot "${w}_close" front,three,side,back "1.65,$head,30 > 1.65,$head,0 @3.3" 2400x1000 1.1
	for part in stand work close; do
		magick "$out/${w}_$part.png" -resize 1600x -gravity north -background '#999999' -splice 0x44 \
			${font:+-font "$font"} -pointsize 22 -fill '#222222' -annotate +0+10 "${w^^}  ·  $part" "$out/${w}_${part}_tile.png"
		sheet+=("$out/${w}_${part}_tile.png")
	done
done
magick "${sheet[@]}" -append -resize 1600x -strip -quality 80 "$out/sheet.jpg"
rm -f "$out"/*_tile.png
echo "SHEET $out/sheet.jpg"
