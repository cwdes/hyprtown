#!/bin/bash
# Regenerates every Nordic character model (assets/nordic/characters/*.glb) from the scripts in this folder.
#   tools/blender/characters/build.sh                 # all eight bodies
#   tools/blender/characters/build.sh genesis,builder # just these
#   tools/blender/characters/build.sh --rig           # first re-read the mannequin's skeleton from the game (rig.json)
#   tools/blender/characters/build.sh --poses         # after building, re-read each body's seated pose from the game
#                                                     # (poses.json, for the cloth correctives) and build again
#   tools/blender/characters/build.sh --sheet         # also render the Blender character sheet (docs/images/nordic/characters)
#   tools/blender/characters/build.sh --sheet --no-build   # only the sheet, from the last build's .blend files
# Needs Blender 5.2 (`blender` on PATH, ~/.local/bin/blender, or AGORA_BLENDER) and, for --rig, Godot and the
# mannequin (python3 tools/fetch_assets.py). The .blend files land in tools/blender/characters/.build/ (not committed).
cd "$(dirname "$0")/../../.." || exit 1
BLENDER=${AGORA_BLENDER:-$(command -v blender || echo "$HOME/.local/bin/blender")}
here=tools/blender/characters
only=""
rig=false
poses=false
sheet=false
build=true
for arg in "$@"; do
	case $arg in
		--rig) rig=true ;;
		--poses) poses=true ;;
		--sheet) sheet=true ;;
		--no-build) build=false ;;
		*) only=$arg ;;
	esac
done
mkdir -p "$here/.build/blend"
if $rig || [ ! -f "$here/rig.json" ]; then
	. tools/godot_path.sh
	"$GODOT" --headless --path . --script "$here/dump_rig.gd" -- "$here/rig.json" "$here/.build/mannequin_stance.obj" 2>&1 | grep -E "^RIG|ERROR" || exit 1
fi
if $build; then
	"$BLENDER" -b --factory-startup --python "$here/build.py" -- --rig "$here/rig.json" --out assets/nordic/characters \
		--blend "$here/.build/blend" ${only:+--only "$only"} 2>&1 | grep -E "^BUILT|^CORRECTIVE|Error|Traceback|line [0-9]+" || exit 1
fi
if $poses; then
	. tools/godot_path.sh
	"$GODOT" --headless --path . --script "$here/dump_poses.gd" -- "$here/poses.json" 2>&1 | grep -E "^POSES|ERROR" || exit 1
	"$BLENDER" -b --factory-startup --python "$here/build.py" -- --rig "$here/rig.json" --out assets/nordic/characters \
		--blend "$here/.build/blend" ${only:+--only "$only"} 2>&1 | grep -E "^BUILT|^CORRECTIVE|Error|Traceback|line [0-9]+" || exit 1
fi
if $sheet; then
	# The lineup, and a row of close-ups under it with captions, like the reference sheet.
	work="$here/.build/sheet"
	mkdir -p "$work" docs/images/nordic/characters
	"$BLENDER" -b --factory-startup --python "$here/sheet.py" -- --blend "$here/.build/blend" --out "$work" 2>&1 \
		| grep -E "^SHEET|Error|Traceback" || exit 1
	font=$(fc-match -f '%{file}' 'sans' 2>/dev/null || true)
	captions=("GENESIS · seam" "GENESIS · coat and sleeve" "BUILDER · back: straps and tool belt" "BUILDER · mechanical forearm"
		"MAILMAN · hood and cowl" "MAILMAN · satchel" "PLAIN FIGURE · back: lumbar mechanics")
	tiles=()
	for k in "${!captions[@]}"; do
		magick "$work/detail_$k.png" -resize 450x450 -gravity south -background '#9a9a9a' -splice 0x40 \
			${font:+-font "$font"} -pointsize 17 -fill '#222222' -annotate +0+10 "${captions[$k]}" "$work/tile_$k.png" || exit 1
		tiles+=("$work/tile_$k.png")
	done
	magick "${tiles[@]}" +append -resize 3600x "$work/details.png" || exit 1
	magick "$work/lineup.png" -crop 3600x870+0+0 +repage "$work/details.png" -append -resize 2400x -strip -quality 84 \
		docs/images/nordic/characters/blender_sheet.jpg || exit 1
	echo "SHEET docs/images/nordic/characters/blender_sheet.jpg ($(du -k docs/images/nordic/characters/blender_sheet.jpg | cut -f1) KB)"
fi
