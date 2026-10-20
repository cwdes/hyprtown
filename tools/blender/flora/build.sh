#!/bin/bash
# Regenerates the Nordic flora (assets/nordic/flora: the foliage atlases and every tree and plant .glb) from the
# scripts in this folder.
#   tools/blender/flora/build.sh                        # the atlases and every model (about a minute)
#   tools/blender/flora/build.sh --only pine_old_a,fern # just these (an atlas name, pine/spruce/plants, repaints it)
#   tools/blender/flora/build.sh --no-textures          # the models only, keeping the painted atlases
#   tools/blender/flora/build.sh --splice mats --only crowberry,lingonberry --no-textures
#                                                       # re-render one plants cell into the atlas, then those models
#   tools/blender/flora/build.sh --sheet                # also render the previews (docs/images/nordic/flora)
#   tools/blender/flora/build.sh --sheet --no-build     # only the previews, from the files as they are
# Needs Blender 5.2 (`blender` on PATH, ~/.local/bin/blender, or AGORA_BLENDER); the previews want the bark and the
# overcast sky that `python3 tools/fetch_assets.py` fetches. Work files land in tools/blender/flora/.build/ (not
# committed). After a rebuild, let Godot import the new files: tools/import_assets.sh.
cd "$(dirname "$0")/../../.." || exit 1
BLENDER=${AGORA_BLENDER:-$(command -v blender || echo "$HOME/.local/bin/blender")}
here=tools/blender/flora
only=""
sheet=false
build=true
textures=""
samples=48
splice=""
while [ $# -gt 0 ]; do
	case $1 in
		--only) only=$2; shift ;;
		--only=*) only=${1#--only=} ;;
		--sheet) sheet=true ;;
		--no-build) build=false ;;
		--no-textures) textures=--no-textures ;;
		--splice) splice=$2; shift ;;
		--splice=*) splice=${1#--splice=} ;;
		--samples=*) samples=${1#--samples=} ;;
		*) echo "Unknown option $1" >&2; exit 2 ;;
	esac
	shift
done
if $build; then
	"$BLENDER" -b --factory-startup --python-exit-code 1 --python "$here/build.py" -- --out assets/nordic/flora \
		${only:+--only "$only"} ${splice:+--splice "$splice"} $textures 2>&1 | grep -E "^FLORA|^ATLAS|^Unknown|Error|Traceback|line [0-9]+" || exit 1
	[ "${PIPESTATUS[0]}" -eq 0 ] || exit 1
fi
if $sheet; then
	work="$here/.build/sheet"
	mkdir -p "$work" docs/images/nordic/flora
	"$BLENDER" -b --factory-startup --python-exit-code 1 --python "$here/preview.py" -- --flora assets/nordic/flora \
		--out "$work" --samples "$samples" 2>&1 | grep -E "^PREVIEW|Error|Traceback|line [0-9]+" || exit 1
	magick "$work/trees.png" -resize 2000x -strip -quality 82 docs/images/nordic/flora/trees.jpg || exit 1
	magick "$work/plants.png" -crop 2400x470+0+225 +repage -resize 2000x -strip -quality 84 docs/images/nordic/flora/plants.jpg || exit 1
	magick "$work/lods_side.png" "$work/lods_above.png" -append -resize 1600x -strip -quality 80 \
		docs/images/nordic/flora/lods.jpg || exit 1
	magick "$work/grove.png" -resize 1800x -strip -quality 82 docs/images/nordic/flora/grove.jpg || exit 1
	for f in trees plants lods grove; do
		echo "SHEET docs/images/nordic/flora/$f.jpg ($(du -k docs/images/nordic/flora/$f.jpg | cut -f1) KB)"
	done
fi
