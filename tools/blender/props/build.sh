#!/bin/bash
# Rebuilds the Nordic props (assets/nordic/props/*.glb and their paper atlas) from the scripts in this folder.
#   tools/blender/props/build.sh                    # the atlas and every prop (a minute or so)
#   tools/blender/props/build.sh bench cairn        # just these (or a group: outdoor, lodge, workshop, mail, library)
#   tools/blender/props/build.sh --no-atlas         # keep the painted atlas
#   tools/blender/props/build.sh --sheet            # and the props sheet, docs/images/nordic/props/sheet.jpg (Cycles)
#   tools/blender/props/build.sh --list             # the props and their groups
# Blender 4.2 or later (made with 5.2.2 LTS): $BLENDER, else `blender` on the PATH, else ~/.local/bin/blender.
# The sheet wants the textures and the overcast sky: python3 tools/fetch_assets.py first. After a rebuild, let Godot
# import what changed: tools/import_assets.sh.
cd "$(dirname "$0")/../../.." || exit 1
blender=${BLENDER:-$(command -v blender || echo "$HOME/.local/bin/blender")}
if [ ! -x "$blender" ]; then
	echo "Blender not found: set BLENDER=/path/to/blender" >&2
	exit 1
fi
"$blender" --background --factory-startup --python-exit-code 1 --python tools/blender/props/build.py -- "$@" 2>&1 \
	| grep -E "^PROPS|^Unknown|Error|Traceback|line [0-9]+|^[a-z_]+	"
exit "${PIPESTATUS[0]}"
