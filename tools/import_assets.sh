#!/bin/bash
# Import newly fetched assets into Godot's cache, one importer at a time.
# Several agents may share this checkout; two simultaneous imports can corrupt .godot/imported,
# so everyone takes this lock first. Usage: tools/import_assets.sh
cd "$(dirname "$0")/.." || exit 1
LOCK=.godot/agora-import.lock
mkdir -p .godot
until mkdir "$LOCK" 2>/dev/null; do
	# A lock older than 20 minutes belongs to a dead importer.
	if [ -d "$LOCK" ] && [ -n "$(find "$LOCK" -maxdepth 0 -mmin +20 2>/dev/null)" ]; then rmdir "$LOCK" 2>/dev/null; fi
	sleep 3
done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
# `ln -s <checkout>/assets/external assets/external` where the folder (or the link) is already there makes a link
# back to it inside it. Godot follows that loop some 40 deep and imports every asset 41 times (16 Oct: four minutes
# a launch, 40 GB of imports; DECISIONS 252), so a link inside that leads back to the folder or above it goes.
here=$(realpath assets/external 2>/dev/null)
for link in assets/external/*; do
	[ -n "$here" ] && [ -L "$link" ] || continue
	case "$here/" in "$(realpath "$link")"/*) unlink "$link" && echo "Removed $link: it looped back into assets/external." ;; esac
done
. tools/godot_path.sh
"$GODOT" --headless --path . --import 2>&1 | tail -5
