extends "res://scripts/nordic/interiors/work_routine.gd"
## Genesis on its rounds (DECISIONS 143) at its map table (2026-10-08): only while the Agora server reports a round
## under way (rounds.py's report, `running`, sent as the round starts and again when it ends), the board has it on a
## live item or supervising live ones (board.py `work`), or its conversation turn is using its tools (looking over the
## agora, reading GitHub, asking someone: sidecar activity.py), and Genesis is at home (not walking with you or left
## somewhere: the companion stays the companion). It goes to the reading room's table, stands at its near side over the
## printed map of the Nordic world, leans on the table's edge and looks the map over, a hand hovering over one place
## and another. When the round is over it straightens up and goes back to its ordinary
## life; what the round decided is said as before (scripts/meetings.gd's toast, the walk to the one it checks in with).
## Where the agora can send an agent to find the owner (presence.find_owner, another change), delivering is that walk.
const Cliff = preload("res://scripts/nordic/interiors/genesis_cliff_house.gd")

const OWNER := "genesis"
## Where it stands at the map table (the room's frame), and the middle of the table's near edge it leans on.
const TABLE_STAND := Vector3(2.62, 0.0, 0.33)

func setup(owner_world: Node3D, cliff: Node3D) -> void:
	setup_routine(owner_world, cliff, OWNER)
	if residents == null:
		return
	if world.sidecar.has_signal("rounds_changed"):
		world.sidecar.rounds_changed.connect(func(_rounds): changed())
	if world.sidecar.has_signal("board_changed"):
		world.sidecar.board_changed.connect(func(_board): changed())

## A round under way, a live board item it works or supervises, or its conversation turn using its tools, reported by
## the connected server.
func due() -> bool:
	if world == null or not world.sidecar.is_ready():
		return false
	if chat_due() or moment_due():
		return true
	var item: Dictionary = world.sidecar.board_work(OWNER) if world.sidecar.has_method("board_work") else {}
	if str(item.get("state", "")) in ["working", "supervising"]:
		return true
	var rounds = world.sidecar.get("rounds")
	return rounds is Dictionary and bool(rounds.get("running", false))

func edge() -> Vector3:
	return Vector3(TABLE_STAND.x + 0.05, Cliff.TABLE_TOP, Cliff.TABLE.position.y + 0.02)

func work(mine: int) -> void:
	if not await walk_to(at(TABLE_STAND), yaw(0.0), mine):
		return
	var centre := Vector3(Cliff.TABLE.get_center().x, Cliff.TABLE_TOP, Cliff.TABLE.get_center().y)
	while ticket == mine and due():
		if moment_due():
			if not await play_moment(mine) or not due():
				return
			if not await walk_to(at(TABLE_STAND), yaw(0.0), mine):
				return
			continue
		# Looking the map over: the eyes from one place on it to another while it leans on the edge.
		var spots := [at(centre)]
		for k in 3:
			spots.append(at(centre + Vector3(randf_range(-0.6, 0.6), 0.0, randf_range(-0.4, 0.4))))
		work_pose("lean", at(edge()), spots)
		if not await seconds(randf_range(3.0, 5.0), mine):
			return
