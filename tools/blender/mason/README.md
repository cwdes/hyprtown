# The Mason's Blender scripts

**Never run these outside the sandbox.** Each `<name>.py` here was written by the Mason, an agent (DECISIONS 187).
Blender Python is arbitrary code: it can read your files, reach the network and start programs. So a script in this
folder runs only where the Agora server runs it, in bubblewrap (`sidecar/agora_sidecar/blender.py`: no network, no
home folder, no other programs, writes only to the task's private copy). Not with `blender --python`, not from
`tools/blender/build.sh` (which builds only the owner's own models, `build_nordic.py`'s `MODULES`), not from an
editor's "run script", and not by another agent "just to check".

To rebuild one yourself, run it in the same sandbox:

```sh
tools/blender/mason.sh <name>              # builds assets/nordic/mason/<model>.glb from tools/blender/mason/<name>.py
tools/blender/mason.sh <name> --preview    # and a Cycles preview, printed path under ~/.agent-agora/sandbox/
```

What it makes (`assets/nordic/mason/*.glb`) is data, checked before every commit and merge, and safe to load.

What the Mason may write here: `<name>.py`, lower-case letters, digits and `_`, no subfolders (not this README). The
kit it builds with stays the owner's and is read-only to it: `../nordic_kit.py` (primitives, glazing, boards,
colliders, markers), `../mason_parts.py` (the pavilion family's modules) and `../mason_build.py` (the runner, which
refuses to start outside the sandbox). The guide is `docs/MASON_BUILDINGS.md`.
