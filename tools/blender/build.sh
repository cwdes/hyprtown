#!/bin/bash
# Rebuilds the Nordic buildings (assets/nordic/buildings/*.glb) from their scripts in tools/blender/, headless.
#   tools/blender/build.sh                     # every model
#   tools/blender/build.sh lodge jetty         # just these
#   tools/blender/build.sh --render            # and the preview renders (docs/images/nordic/buildings/)
#   tools/blender/build.sh --list              # the model names
# Blender 4.2 or later (made with 5.2.2 LTS): $BLENDER, else `blender` on the PATH, else ~/.local/bin/blender.
# The previews want the textures and the overcast sky: python3 tools/fetch_assets.py first.
# After a rebuild, let Godot import the new files: tools/import_assets.sh.
# Only the owner's own models (build_nordic.py's MODULES): never the Mason's scripts in tools/blender/mason/, which run
# only in the sandbox (tools/blender/mason.sh; DECISIONS 187).
cd "$(dirname "$0")/../.." || exit 1
blender=${BLENDER:-$(command -v blender || echo "$HOME/.local/bin/blender")}
if [ ! -x "$blender" ]; then
	echo "Blender not found: set BLENDER=/path/to/blender" >&2
	exit 1
fi
exec "$blender" --background --factory-startup --python-exit-code 1 --python tools/blender/build_nordic.py -- "$@"
