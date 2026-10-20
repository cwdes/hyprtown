# Runtime behaviors

What in the world reacts while the user plays (a door that swings open as someone walks up, a lamp that turns toward
the user), written by Builder (decision 58). The baked world holds no scripts, so behaviors live here.

- **Each `.gd` file here is a Node script.** `scripts/world.gd` adds one node per file under `Behaviors`, in name order,
  once the world is set up, then calls its `setup(world)` if it has one. From `world` a behavior may read `world.player`
  (the user's body), `world.residents` (the contractors' bodies) and `world.get_node("Environment")` (the baked world).
- **Find what to drive by name or metadata the world modules put on baked nodes.** For example, a world module builds a
  door leaf as its own node (a pivot at the hinge, its mesh and collider under it) named `Door_<where>`, with
  `set_meta("open_angle", ...)`; a doors behavior finds every `Door_*` node and swings it while the player or a resident
  is near. Keep the navigation mesh in mind: residents must still get through.
- **Rules the Agora server checks before a commit and again before a merge** (`sidecar/agora_sidecar/workspace.py`):
  only `.gd`, `.md` and `.txt` files change here, and code added here (or anywhere under `scripts/`) may not run
  programs, reach the network, read files beyond the project's own resources, read the environment, reach classes by
  name or make the owner's decisions through the game's connection to the server. That is a speed bump, not a sandbox:
  merged code runs in the user's game.
- **The player and the interface are the Mason's to change too** (DECISIONS 170), so a behavior is no longer the only
  way to change how the player moves; the parts that show or decide permissions and approvals, the connection to the
  Agora server and what loads merged code stay out of reach (`workspace.GAME_CODE_OFF_LIMITS`).

## Shipped behaviors

- **`sea_respawn.gd`**: no invisible wall at the sea anywhere. It switches the player's wading limit off for good
  (`player.sea_level` set to NAN; the sea level and wading depth are kept here), so the player can step or jump into
  the sea from any rock, beach, deck or boardwalk. Whoever goes deeper than wading (0.35 m, and 0.05 m more) is put back on the nearest solid ground: the navigation mesh's nearest point (within 40 m) with
  ground above the sea all round it, else the last such spot they stood on, else home. No fall damage; they keep
  their facing and view angle, with the travel's short fade. It emits `returned(at)`. Nothing in a world without a sea.
