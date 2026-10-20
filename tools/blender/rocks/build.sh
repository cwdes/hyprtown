#!/bin/bash
# Rebuilds the Nordic world's loose rock (assets/nordic/rocks/rocks.glb, and its baked atlas rocks_normal.jpg and
# rocks_ao.jpg) from tools/blender/rocks/rocks.py, headless.
#   tools/blender/rocks/build.sh                     # every rock and its maps (about eight minutes: the bake, on the CPU)
#   tools/blender/rocks/build.sh --sheet out.png     # and a clay render of them all, to judge the shapes
#   tools/blender/rocks/build.sh --kits [--sheet out.png]   # the rock kits instead (kits.py: kits.glb, kits_normal.jpg,
#                                                          # kits_ao.jpg; about fifteen minutes)
#   tools/blender/rocks/build.sh --cliff [--sheet out.png]  # the fjord wall's sculpted gneiss (cliff.py: cliff.glb,
#                                                          # cliff_normal.jpg, cliff_ao.jpg)
# Blender 5.2: $BLENDER, else `blender` on the PATH, else ~/.local/bin/blender. After a rebuild, let Godot import the
# new file: tools/import_assets.sh (the .import keeps the mesh uncompressed, without LODs: rocks.gd merges the rocks
# per cell and makes the cell's LODs).
cd "$(dirname "$0")/../../.." || exit 1
blender=${BLENDER:-$(command -v blender || echo "$HOME/.local/bin/blender")}
if [ ! -x "$blender" ]; then
	echo "Blender not found: set BLENDER=/path/to/blender" >&2
	exit 1
fi
script=tools/blender/rocks/rocks.py
if [ "$1" = "--kits" ]; then
	script=tools/blender/rocks/kits.py
	shift
elif [ "$1" = "--cliff" ]; then
	script=tools/blender/rocks/cliff.py
	shift
fi
"$blender" --background --factory-startup --python-exit-code 1 --python "$script" -- "$@" 2>&1 |
	grep -E "^ROCK|^KIT|^BAKE|^MAP|^SHEET|Error|Traceback|line [0-9]+"
exit "${PIPESTATUS[0]}"
