#!/bin/bash
# The Nordic cast's in-engine character sheet: every body front, side and back in the animated idle pose, and the
# height lineup, on light grey like docs/reference/nordic/round2/10_characters_A_ceramic.jpg. The models' own sheet,
# rendered in Blender, comes from tools/blender/characters/build.sh --sheet.
#   tools/previews/nordic_characters_sheet.sh [output.jpg]
# Needs a real window (no --headless) and ImageMagick. Offline: the stage never talks to the Agora server.
cd "$(dirname "$0")/../.." || exit 1
set -e
final=${1:-docs/images/nordic/characters/godot_sheet.jpg}
out=$(mktemp -d "${TMPDIR:-/tmp}/nordic-sheet.XXXXXX")
font=$(fc-match -f '%{file}' 'sans' 2>/dev/null || true)
run() { # name, layout, who, camera, extra...
	local name=$1 layout=$2 who=$3 cam=$4; shift 4
	AGORA_PORT=1 tools/run_godot.sh 150 "$out/$name.log" --path . --script tools/shot.gd -- --window=1500x1000 --size=1500x1000 \
		--build=res://tools/previews/nordic_characters.gd --look=none --layout="$layout" --who="$who" \
		--out="$out/$name" --cam="$cam" --sheet=none --seconds=0.4 --wait=30 --pose=idle:0.8 "$@"
	[ -f "$out/${name}_0.png" ] || { echo "no picture for $name: $out/$name.log"; exit 1; }
}
# Long lenses from far away, so the three views read like the reference's flat elevations.
run genesis turntable genesis "0,1.16,21 > 0,1.12,0 @6.6" --spacing=1.0
run builder turntable builder "0,0.95,17 > 0,0.92,0 @6.6" --spacing=0.92
run correspondent turntable correspondent "0,0.93,17 > 0,0.9,0 @6.6" --spacing=0.92
run townsfolk turntable townsfolk "0,0.9,16 > 0,0.87,0 @6.6" --spacing=0.8
run motion motion x "0,1.12,32 > 0,1.08,0 @6.6" --spacing=0.95
run scale scale x "0,1.3,60 > 0,1.25,0 @4.2" --spacing=1.45
label() { # image, title
	magick "$out/$1_0.png" -resize 960x640 -gravity north -background '#999999' -splice 0x58 ${font:+-font "$font"} \
		-pointsize 26 -fill '#222222' -annotate +0+14 "$2" "$out/$1_panel.png"
}
label genesis "GENESIS   2.2 m      front · side · back"
label builder "BUILDER   1.8 m      front · side · back"
label correspondent "MAILMAN   1.75 m      front · side · back"
label townsfolk "PLAIN FIGURE   1.7 m      front · side · back"
label motion "IN MOTION      walk · work · talk · walk"
magick "$out/scale_0.png" -resize 2880x -gravity center -crop 2880x1150+0+60 +repage "$out/scale_strip.png"
magick "$out/genesis_panel.png" "$out/builder_panel.png" "$out/correspondent_panel.png" +append "$out/row1.png"
magick "$out/townsfolk_panel.png" "$out/motion_panel.png" +append "$out/row2.png"
magick "$out/row1.png" "$out/row2.png" -append -resize 2880x "$out/panels.png"
magick "$out/scale_strip.png" "$out/panels.png" -append -resize 2400x -strip -quality 82 "$final"
echo "SHEET $final ($(du -k "$final" | cut -f1) KB)"
rm -rf "$out"
