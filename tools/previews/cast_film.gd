extends SceneTree
## A short clip of one body of the Nordic cast on the studio stage of tools/previews/cast_fit.gd: it walks on the spot
## as the stage turns under it (a full turn), then sits down on a chair and gets up again, so the cloth is seen moving
## through a stride and into a seat from every side. Made for Godot's Movie Maker (every frame at a fixed rate):
##
##   godot --path . --write-movie <scratch>/genesis.avi --fixed-fps 30 --resolution 960x1200 \
##       --script tools/previews/cast_film.gd -- --who=genesis
##   ffmpeg -i <scratch>/genesis.avi -vf scale=480:-2 -c:v libx264 -pix_fmt yuv420p <scratch>/genesis.mp4
##
## tools/previews/cast_fit.sh --film films every body. Needs a real window; offline (it never talks to a server).
const CastFit = preload("res://tools/previews/cast_fit.gd")
const Studio = preload("res://tools/previews/nordic_characters.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Kit = preload("res://scripts/geometry.gd")
const Seat = preload("res://scripts/seating/seat.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")

const TURN_SECONDS := 6.0
const SIT_SECONDS := 4.5

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	var who := "genesis"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--who="):
			who = arg.trim_prefix("--who=")
	# The movie is the project's window (landscape); cast_film.sh crops the middle of it to a portrait.
	var stage := Node3D.new()
	root.add_child(stage)
	Studio.studio(stage)
	var paper := Kit.material(Studio.PAPER, 0.0, 0.95)
	Kit.box(stage, Vector3(40, 0.2, 40), Vector3(0, -0.1, 0), paper, false)
	Kit.box(stage, Vector3(40, 20, 0.2), Vector3(0, 10, -4.0), paper, false)
	var holder := Node3D.new()
	stage.add_child(holder)
	var body := CastFit.place(holder, who, "front", Vector3.ZERO)
	body.set_activity("walk")
	var height: float = body.get("height")
	var camera := Camera3D.new()
	camera.fov = 22.0
	stage.add_child(camera)
	camera.look_at_from_position(Vector3(0, height * 0.55, height * 3.3), Vector3(0, height * 0.5, 0))
	var clock := 0.0
	while clock < TURN_SECONDS:
		await process_frame
		clock += 1.0 / 30.0
		holder.rotation.y = TAU * clock / TURN_SECONDS
	# Then a chair behind it, three-quarters on: down into it, a while seated, and up.
	holder.rotation.y = deg_to_rad(35.0)
	body.set_activity("idle")
	var seat := Seat.new()
	seat.kind = "upright"
	seat.seat_height = 0.46
	seat.depth = 0.24
	seat.rests = [Vector3(-0.29, 0.2, -0.05), Vector3(0.29, 0.2, -0.05)]
	seat.rotation.y = PI
	seat.position = Vector3(0, 0.46, -0.12)
	holder.add_child(seat)
	var wood := Kit.material(Color("4a3b2e"), 0.0, 0.7)
	Kit.box(holder, Vector3(0.52, 0.06, 0.5), Vector3(0, 0.43, -0.12), wood)
	Kit.box(holder, Vector3(0.52, 0.6, 0.05), Vector3(0, 0.76, -0.42), wood)
	for x in [-0.29, 0.29]:
		Kit.box(holder, Vector3(0.06, 0.04, 0.42), Vector3(x, 0.66, -0.1), wood)
	var sitter = Sitter.attach(body)
	await process_frame
	sitter.sit(seat)
	clock = 0.0
	var rose := false
	while clock < SIT_SECONDS:
		await process_frame
		clock += 1.0 / 30.0
		if not rose and clock > SIT_SECONDS - 1.2:
			rose = true
			sitter.rise()
	print("FILM DONE %s" % who)
	stage.queue_free()
	await process_frame
	Contractor.release()
	quit()
