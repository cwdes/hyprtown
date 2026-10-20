#!/bin/bash
# Rebuild one of the Mason's buildings (tools/blender/mason/<name>.py -> assets/nordic/mason/<model>.glb) IN THE
# SANDBOX, the only place a script the Mason wrote may run (DECISIONS 187; tools/blender/mason/README.md):
#   tools/blender/mason.sh <name>              # from the committed script, on a throwaway copy; copies back the checked .glb
#   tools/blender/mason.sh <name> --preview    # and a Cycles preview (its path is printed)
# Needs bubblewrap and Blender ($AGORA_BLENDER, `blender` on the PATH or ~/.local/bin/blender). Never run a Mason
# script with `blender --python` or tools/blender/build.sh: that would run an agent's code on your machine, unconfined.
cd "$(dirname "$0")/../.." || exit 1
AGORA_REPO="$PWD" exec uv run --project sidecar python -m agora_sidecar.blender "$@"
