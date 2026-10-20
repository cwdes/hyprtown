# Sourced by the tools: which Godot to run. AGORA_GODOT wins; then the macOS app; then `godot` on PATH (Linux).
MAC_GODOT=/Applications/Godot.app/Contents/MacOS/Godot
if [ -n "$AGORA_GODOT" ]; then GODOT="$AGORA_GODOT"
elif [ -x "$MAC_GODOT" ]; then GODOT="$MAC_GODOT"
else GODOT="$(command -v godot || echo godot)"
fi

# Agents' game windows tell themselves apart from the owner's (DECISIONS 275). Godot names its window after the project
# (`application/config/name`) from the moment it maps, so in an agent's checkout, a linked git worktree (its .git is a
# file; the owner plays from the main checkout, whose .git is a folder), an untracked override.cfg at its root names
# the project "Hyprtown (agent)". A Hyprland window rule can match that name to keep agents' windows out of the way and
# leave the owner's own game ("Hyprtown") be. Written once, never over a file someone else wrote; .gitignore keeps it out.
_agora_checkout="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$_agora_checkout/.git" ] && [ -f "$_agora_checkout/project.godot" ] && [ ! -e "$_agora_checkout/override.cfg" ]; then
	printf '%s\n' \
		"; Written by tools/godot_path.sh in an agent's worktree, never in the owner's checkout (DECISIONS 275): this" \
		"; project's windows are named \"Hyprtown (agent)\", so Hyprland can tell them from the owner's game." \
		"" "[application]" "" 'config/name="Hyprtown (agent)"' > "$_agora_checkout/override.cfg"
fi
unset _agora_checkout
