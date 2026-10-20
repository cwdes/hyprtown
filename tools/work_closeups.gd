extends SceneTree
## Close-ups of every agent at every work action, to check that hands meet the work they do: the Nordic world offline, each routine fed the Agora server's own message shapes (as
## tests/work_poses_test.gd does), and for each action stills from a few angles close to the hands and a short clip, with
## the contact measured: how far each hand's fingertips are from the prop point the work names (the key row, the sheet,
## the table's edge, the stamp's paper). Needs a real window; offline (AGORA_PORT=1); on a shared machine, a GPU slot helper (gpu-slot) if one is installed.
##
##   godot --path . --fixed-fps 30 --script tools/work_closeups.gd -- --out=DIR [--only=lab,mason,genesis,mailman]
##       [--actions=type,stamp] [--window=1280x720] [--clip=4] [--quality=ultra] [--angles=side,hands,back,front,wide]
##       [--rooms] [--sortclip=SECONDS] [--tallclip=SECONDS] [--clip_angle=side|hands|back|front|wide]
##       [--probe=x0,z0,x1,z1] [--limit=SECONDS]
##
## The Mailman's actions beyond the clips' own: "tall" (a letter into the top row he reaches from the floor, then one
## he files from the kick step, each followed from the table for --tallclip seconds, TALL lines with his fingertips'
## miss) and "errand" (his envelope on the way to the Lab, stills).
##
## Writes <out>/<agent>_<action>_<angle>.jpg and <out>/<agent>_<action>_clip/ (15 frames a second, for ffmpeg), and
## prints "CONTACT <agent> <action> <hand> fingertip <m> from where the work puts it" (work_pose.gd's posed tip and goal)
## for each hand as it is shot. --rooms shoots each workplace wide and its newer things close (room_*.jpg); --sortclip
## films the Mailman filing a small sort from across the post; --probe prints the floor's (or furniture's) height under a
## line in the Mason's hall's frame, to place things; --limit is the run's watchdog. Before/after: run it once on the
## change and once with the routines and work_pose.gd checked out from before it (docs/images/nordic/workplaces/).
const Levels = preload("res://scripts/charter_levels.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Post = preload("res://scripts/nordic/interiors/correspondent_post.gd")

var options := {}
var scene: Node3D
var camera: Camera3D
var film: SubViewport
var out := ""
var only: PackedStringArray
var actions: PackedStringArray
var angles: PackedStringArray

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if DisplayServer.get_name() == "headless":
		push_error("work_closeups.gd needs a real window.")
		quit(1)
		return
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(float(options.get("limit", "500"))).timeout
	push_error("work_closeups.gd ran out of time.")
	quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func until(check: Callable, limit: float) -> bool:
	var left := limit
	while left > 0.0:
		if check.call():
			return true
		await process_frame
		left -= 1.0 / 30.0
	return check.call()

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var pixels := str(options.get("window", "1280x720")).split("x")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(pixels[0]), int(pixels[1])))
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(int(pixels[0]), int(pixels[1]))
	out = str(options.get("out", "user://closeups"))
	DirAccess.make_dir_recursive_absolute(out)
	only = str(options.get("only", "lab,mason,genesis,mailman")).split(",", false)
	actions = str(options.get("actions", "")).split(",", false)
	angles = str(options.get("angles", "side,hands,back")).split(",", false)
	var Settings = load("res://scripts/ui/settings.gd")
	Settings.use_file("")
	Settings.config().set_value("genesis", "follows", false)
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.ui.set_photo_mode(true)
	scene.ui.finish_transitions()
	Motion.forced = 1
	scene.set_graphics(str(options.get("quality", "ultra")))
	scene.set_light("overcast")
	scene.residents.still = true
	scene.sidecar.set_process(false)
	if scene.player:
		scene.player.process_mode = Node.PROCESS_MODE_DISABLED
	# A picture of a fixed size whatever the window manager makes of the window (tools/film_view.gd's way).
	film = SubViewport.new()
	film.size = Vector2i(int(pixels[0]), int(pixels[1]))
	film.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(film)
	var Quality = load("res://scripts/nordic/quality.gd")
	var NordicLight = load("res://scripts/nordic/light.gd")
	Quality.tune_rendering(film, NordicLight.quality_options({"quality": str(options.get("quality", "ultra"))}))
	camera = Camera3D.new()
	camera.near = 0.03
	camera.far = 400.0
	camera.fov = 40.0
	film.add_child(camera)
	camera.make_current()
	root.disable_3d = true
	load("res://scripts/nameplate.gd").eye = camera
	load("res://scripts/nordic/budget.gd").eye = camera
	if scene.get("sky_display") != null:
		scene.sky_display.eye_camera = camera
	connect_server()
	await frames()
	var interiors = scene.interiors
	for routine in [interiors.hall_routine, interiors.cliff_routine, interiors.post_routine, interiors.lab_routine]:
		routine.force = true
	if options.has("probe"):
		# --probe=x0,z0,x1,z1 in the Mason's hall's frame: the floor's height under a line (to measure furniture).
		var c := str(options["probe"]).split(",")
		var hall: Node3D = interiors.hall_routine.room
		for k in 21:
			var t := k / 20.0
			var local := Vector3(lerpf(float(c[0]), float(c[2]), t), 3.0, lerpf(float(c[1]), float(c[3]), t))
			var from := hall.global_transform * local
			var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 5.0))
			print("PROBE %s -> %s" % [local, (hall.global_transform.affine_inverse() * hit["position"]).y if not hit.is_empty() else -1.0])
	if options.has("rooms"):
		await rooms(interiors)
	if "lab" in only:
		await analyst(interiors.lab_routine)
	if "mason" in only:
		await mason(interiors.hall_routine)
	if "genesis" in only:
		await genesis(interiors.cliff_routine)
	if "mailman" in only:
		await mailman(interiors.post_routine)
	print("CLOSEUPS DONE")
	quit()

func wanted(action: String) -> bool:
	return actions.is_empty() or action in actions

# ---- the records (tests/work_poses_test.gd's shapes) -----------------------------------------------------------------

func connect_server() -> void:
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null,
			"grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	feed({"type": "ready", "live": true, "model": "test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	feed({"type": "approvals", "pending": 0, "items": []})

func run_record(id: String, who: String, state: String, detail: String, phase: String, status := "running") -> Dictionary:
	var at := "2030-01-01T12:00:00+00:00"
	return {"type": "run", "id": id, "contractor_id": who, "title": "Sample: close-up", "source": "sample", "status": status,
		"started_at": at, "finished_at": at if status != "running" else null, "lead_state": state, "lead_detail": detail,
		"phase": phase, "helpers": [], "artifacts": []}

func mail(state: String, step: String, sorted := {}) -> Dictionary:
	var status := {"state": state, "detail": "", "checked_at": "", "sample": false, "address": "you@example.com", "every_minutes": 15}
	if step != "":
		status["step"] = step
	return {"type": "mail", "status": status, "window_days": 7, "counts": {"important": 2, "later": 1, "promotions": 1, "unsorted": 0},
		"important": [], "lists": [], "promotions_in_inbox": 0, "tidy": {"pending": "", "last": {}},
		"spend_today": {"usd": 0.0, "calls": 0, "model": ""}, "sorted": sorted}

func activity(id: String, tool: String, action: String, state: String) -> Dictionary:
	var now := Time.get_datetime_string_from_system(true) + "+00:00"
	return {"type": "activity", "items": [{"agent_id": id, "turn": "turn-closeup", "channel": "world", "since": now,
		"state": state, "tool": tool, "action": action, "label": "Close-up", "detail": "", "started": now, "steps": []}]}

func near(id: String, point: Vector3) -> void:
	scene.residents.residents[id].walker.place(point)

# ---- the agents --------------------------------------------------------------------------------------------------------

func analyst(routine) -> void:
	var lab: Node3D = routine.room
	near("lab", lab.global_transform * routine.DESK_STAND)
	for step: Array in [["type", "working", "Editing scripts/flag_screens.py", "write", "type"],
			["read", "reviewing", "Reading the work order", "read", "read"],
			["screen", "reviewing", "Reading outputs/dashboard/checks.csv", "read", "screen"],
			["watch", "working", "Running flag_screens.py on the project's data", "run", "watch"],
			["check", "overseeing", "Running the project's checks", "check", "check"],
			["stamp", "reviewing", "Committing the change", "commit", "stamp"]]:
		if not wanted(step[0]):
			continue
		feed(run_record("run_closeup", "lab", step[1], step[2], step[3]))
		if await until(func(): return routine.doing == step[4], 40.0):
			await shoot("lab", step[0], routine)
	if wanted("pin"):
		feed({"type": "lab", "state": "ready", "sample": true, "detail": "", "project": {}, "screens": [], "dashboards": {},
			"board": {}, "foia": {}, "findings": [{"id": "finding_closeup", "title": "Sample"}], "intake": [], "changed": [],
			"refused_drops": [], "run": {}})
		if await until(func(): return routine.doing == "pin", 40.0):
			await shoot("lab", "pin", routine, 0.9)
	feed(run_record("run_closeup", "lab", "idle", "", "done", "cancelled"))
	await until(func(): return not routine.working, 20.0)

func mason(routine) -> void:
	var hall: Node3D = routine.room
	near("builder", hall.global_transform * (routine.CONSOLE_STAND + Vector3(0.5, 0.0, -0.4)))
	for step: Array in [["type", "working", "Editing the jetty's boards", "write", "type"],
			["check", "overseeing", "Running the checks", "check", "check"],
			["stamp", "reviewing", "Committing the change", "commit", "stamp"],
			["oversee", "overseeing", "Watching the helpers", "oversee", "point"],
			["review", "reviewing", "Reviewing the change", "read", "point"]]:
		if not wanted(step[0]):
			continue
		routine.step_clock = -1000.0
		feed(run_record("run_mason", "builder", step[1], "Working on it", step[3]))
		await frames(5)
		if await until(func(): return routine.doing == step[4] and routine.r.walker.get("moving") != true, 60.0):
			await frames(30)
			await shoot("mason", step[0], routine)
	feed(run_record("run_mason", "builder", "idle", "", "done", "cancelled"))
	await until(func(): return not routine.working, 20.0)

func genesis(routine) -> void:
	var cliff: Node3D = routine.room
	scene.residents.companion_mode = "home"
	scene.residents.residents["genesis"].walker.stop()
	scene.residents.pause(scene.residents.residents["genesis"], 30.0)
	near("genesis", cliff.global_transform * (routine.TABLE_STAND + Vector3(-0.6, 0.0, -0.3)))
	feed({"type": "rounds", "settings": {}, "items": [], "next_at": "", "running": true})
	if await until(func(): return routine.doing == "lean", 40.0):
		await shoot("genesis", "lean", routine, 5.0)
	feed({"type": "rounds", "settings": {}, "items": [], "next_at": "", "running": false})
	await until(func(): return not routine.working, 15.0)

func mailman(routine) -> void:
	var post: Node3D = routine.room
	near("correspondent", post.global_transform * Vector3(0.0, 0.0, 1.6))
	if wanted("write"):
		feed(mail("checking", "foia"))
		if await until(func(): return routine.pose != null and routine.pose.mode == "write", 40.0):
			await shoot("mailman", "write", routine)
		feed(mail("ready", ""))
		await frames(30)
	if wanted("read"):
		feed(activity("correspondent", "read_mail", "mail", "tool"))
		if await until(func(): return routine.holding == "letter", 40.0):
			await frames(30)
			await shoot("mailman", "read", routine)
		feed({"type": "activity", "items": []})
		await until(func(): return not routine.working, 15.0)
	if wanted("sort"):
		var now := Time.get_datetime_string_from_system(true) + "+00:00"
		var sorted := {"id": "sort_closeup", "at": now, "items": [{"uid": 1, "category": "important"},
			{"uid": 2, "category": "later"}, {"uid": 3, "category": "promotions"}]}
		feed(mail("ready", "", sorted))
		# Each motion of the first letter: the pick, the read, the filing.
		for motion: String in ["pick", "read", "file"]:
			var before: int = routine.played[motion]
			if await until(func(): return routine.played[motion] > before, 40.0):
				await shoot("mailman", "sort_" + motion, routine, 0.0, false)
		await until(func(): return not routine.working, 60.0)
	if wanted("errand"):
		# The envelope he carries to the Lab on his errand (errands.gd), in his palm on the way.
		var errand := {"id": "er_closeup", "from": "correspondent", "to": "lab", "purpose": "handoff", "state": "walking",
			"anchor": {"kind": "foia_delivery", "id": "handoff_closeup"}, "subject": "Records", "headline": "", "lines": [],
			"travel": {"seconds": 30.0, "waiting": false}, "carries": {}, "child_job_id": "", "outcome": null}
		scene.residents.still = false  # (an errand isn't walked by a body held still)
		feed({"type": "errands", "items": [errand]})
		await until(func(): return false, 5.0)
		var f := focus(routine)
		f["point"] = routine.r.body.global_position + Vector3.UP * 0.9
		for angle in ["side", "front"]:
			place(angle, f)
			await frames(6)
			await RenderingServer.frame_post_draw
			film.get_texture().get_image().save_jpg("%s/mailman_errand_%s.jpg" % [out, angle], 0.88)
		feed({"type": "errands", "items": []})
		scene.residents.still = true
		await until(func(): return false, 2.0)
	if wanted("tall"):
		# The higher holes (2026-10-10, round two): a letter into the top row he reaches from the floor, then one into a
		# row he files from the kick step. The record's counts put the next lit hole there (the room lights the
		# record's count less the letters he holds back).
		var cells: Array = post.cells["important"]
		var rh: float = (Post.HOLES_Y.y - Post.HOLES_Y.x) / Post.ROWS
		var top_floor := -1
		for index in Post.REACH_ROWS * Post.COLUMNS:
			if float(cells[index][1]) > Post.HOLES_Y.x + (Post.REACH_ROWS - 1) * rh - 0.01:
				top_floor = index
				break
		var stepped := -1
		for index in cells.size():
			if float(cells[index][1]) > Post.HOLES_Y.x + Post.REACH_ROWS * rh - 0.01:
				stepped = index
				break
		for spec: Array in [["tall_floor", top_floor], ["tall_step", stepped]]:
			var now := Time.get_datetime_string_from_system(true) + "+00:00"
			var record := mail("ready", "", {"id": "sort_" + spec[0], "at": now, "items": [{"uid": 21, "category": "important"}]})
			record["status"]["checked_at"] = now
			record["counts"]["important"] = int(spec[1]) + 1
			var picked: int = routine.played["read"]
			var filed_before: int = routine.played["file"]
			feed(record)
			# Filmed following him from the moment he turns from the table with the letter read: the walk, the step
			# kicked along, up, the hole, down.
			if await until(func(): return routine.played["read"] > picked and routine.pose != null and routine.pose.mode == "", 60.0):
				await follow_film(routine, "mailman_" + spec[0], float(options.get("tallclip", "12")))
			await until(func(): return routine.played["file"] > filed_before, 60.0)
			print("TALL %s reach %s" % [spec[0], routine.get("last_reach")])
			await until(func(): return not routine.working, 30.0)
	if options.has("sortclip"):
		# The whole filing of a small sort, from across the room: tools/work_closeups.sh makes it a clip.
		var now := Time.get_datetime_string_from_system(true) + "+00:00"
		var sorted := {"id": "sort_film", "at": now, "items": [{"uid": 11, "category": "important"},
			{"uid": 12, "category": "later"}]}
		feed(mail("ready", "", sorted))
		await film_room(post, "mailman_sorting", Vector3(1.6, 1.75, -1.2), Vector3(-0.6, 1.0, 1.4), float(options["sortclip"]))

## Films `seconds` following a body round its room from behind its left side and above (the room's frame: the camera
## this far from the body), into <out>/<name>_clip.
func follow_film(routine, name: String, seconds: float) -> void:
	var room: Node3D = routine.room
	camera.fov = 50.0
	var folder := "%s/%s_clip" % [out, name]
	DirAccess.make_dir_recursive_absolute(folder)
	var look: Vector3 = routine.r.body.global_position
	for frame in int(seconds * 15.0):
		await process_frame
		await process_frame
		look = look.lerp(routine.r.body.global_position, 0.2)
		var target: Vector3 = look + Vector3.UP * 1.45
		var at: Vector3 = target + room.global_basis * Vector3(1.25, 0.25, -2.1)
		camera.global_transform = Transform3D(Basis.looking_at(target - at, Vector3.UP), at)
		await RenderingServer.frame_post_draw
		film.get_texture().get_image().save_jpg("%s/%04d.jpg" % [folder, frame], 0.85)
	print("CLIP ", folder)

## Films `seconds` from a fixed camera in `room`'s frame into <out>/<name>_clip (15 frames a second).
func film_room(room: Node3D, name: String, at_local: Vector3, look_local: Vector3, seconds: float) -> void:
	var at: Vector3 = room.global_transform * at_local
	camera.fov = 58.0
	camera.global_transform = Transform3D(Basis.looking_at(room.global_transform * look_local - at, Vector3.UP), at)
	var folder := "%s/%s_clip" % [out, name]
	DirAccess.make_dir_recursive_absolute(folder)
	for frame in int(seconds * 15.0):
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		film.get_texture().get_image().save_jpg("%s/%04d.jpg" % [folder, frame], 0.85)
	print("CLIP ", folder)

## --rooms: each workplace from its door's side, wide, as you would see it walking in.
const ROOMS := {
	"lab": ["lab_routine", Vector3(3.6, 1.8, -3.0), Vector3(-0.6, 1.0, 1.6)],
	"post": ["post_routine", Vector3(1.0, 1.7, 0.2), Vector3(-3.0, 0.9, -2.2)],
	"hall": ["hall_routine", Vector3(-5.4, 1.8, 0.4), Vector3(-8.4, 0.9, 3.3)],
	"cliff": ["cliff_routine", Vector3(2.1, 1.9, -1.4), Vector3(2.9, 0.9, 1.1)],
	"near_lighttable": ["lab_routine", Vector3(2.2, 1.6, -0.4), Vector3(3.7, 0.9, -0.9)],
	"near_board": ["lab_routine", Vector3(1.0, 1.6, 1.0), Vector3(1.6, 0.6, 2.9)],
	"near_stampdesk": ["post_routine", Vector3(-1.8, 1.5, -1.6), Vector3(-3.1, 0.85, -2.2)],
	"near_drafting": ["hall_routine", Vector3(-7.0, 1.7, 1.5), Vector3(-8.2, 1.0, 3.5)],
	"near_maptable": ["cliff_routine", Vector3(2.4, 1.8, 0.0), Vector3(2.9, 0.92, 1.1)],
}

func rooms(interiors) -> void:
	for key: String in ROOMS:
		var spec: Array = ROOMS[key]
		var room: Node3D = interiors.get(spec[0]).room
		var at: Vector3 = room.global_transform * (spec[1] as Vector3)
		var look: Vector3 = room.global_transform * (spec[2] as Vector3)
		camera.fov = 62.0
		camera.global_transform = Transform3D(Basis.looking_at(look - at, Vector3.UP), at)
		for frame in 20:
			await process_frame
		await RenderingServer.frame_post_draw
		var path := "%s/room_%s.jpg" % [out, key]
		film.get_texture().get_image().save_jpg(path, 0.88)
		print("SHOT ", path)

# ---- the camera --------------------------------------------------------------------------------------------------------

## The work's point (the pose's desk, else between the hands, else the chest) and the body's frame.
func focus(routine) -> Dictionary:
	var body: Node3D = routine.r.body
	var skeleton: Skeleton3D = body.get("skeleton")
	var hands := []
	for side in ["L", "R"]:
		var bone := skeleton.find_bone("DEF-hand." + side)
		hands.append(skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin)
	var mid: Vector3 = (hands[0] + hands[1]) * 0.5
	var pose = routine.pose
	var point: Vector3 = mid
	if pose != null and is_instance_valid(pose) and pose.mode in ["type", "scroll", "write", "stamp", "lean"] and pose.desk.is_finite():
		point = (pose.desk + mid) * 0.5
	var forward: Vector3 = body.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var left := Vector3.UP.cross(forward).normalized()
	return {"point": point, "forward": forward, "left": left, "body": body, "skeleton": skeleton, "hands": hands}

func place(angle: String, f: Dictionary) -> void:
	var p: Vector3 = f["point"]
	var fw: Vector3 = f["forward"]
	var left: Vector3 = f["left"]
	var at: Vector3
	var look := p
	match angle:
		"side":
			# From the body's right, a little ahead and above: the hands on the work, the face toward it.
			at = p - left * 1.25 + fw * 0.15 + Vector3.UP * 0.35
			look = p + Vector3.UP * 0.18
			camera.fov = 42.0
		"hands":
			# Close, from the right and above, a little ahead: the fingers on the keys or the paper.
			at = p - left * 0.5 + fw * 0.35 + Vector3.UP * 0.45
			camera.fov = 40.0
		"back":
			# Over the left shoulder: what it sees, what its hands are on.
			at = p - fw * 1.0 + left * 0.55 + Vector3.UP * 0.75
			camera.fov = 48.0
		"front":
			at = p + fw * 1.1 - left * 0.3 + Vector3.UP * 0.55
			look = p + Vector3.UP * 0.25
			camera.fov = 46.0
		"wide":
			at = p - left * 2.6 - fw * 1.2 + Vector3.UP * 1.0
			camera.fov = 55.0
	camera.global_transform = Transform3D(Basis.looking_at(look - at, Vector3.UP), at)

## The fingertips' distance from the work's point, per hand (the contact the pose claims; work_pose.gd posed["tip.L"]).
func contact(agent: String, action: String, routine) -> void:
	var pose = routine.pose
	if pose == null or not is_instance_valid(pose) or not pose.showing():
		print("CONTACT %s %s no pose (doing %s, mode %s, desk %s)" % [agent, action, routine.doing, pose.mode if pose != null and is_instance_valid(pose) else "-", pose.desk if pose != null and is_instance_valid(pose) else "-"])
		return
	for side in ["L", "R"]:
		var tip: Vector3 = pose.posed.get("tip." + side, Vector3.INF)
		var goal: Vector3 = pose.posed.get("goal." + side, Vector3.INF)
		if not tip.is_finite():
			continue
		if goal.is_finite():
			print("CONTACT %s %s %s fingertip %.3f m from where the work puts it (%.3f over it); lean %.2f" % [agent, action, side,
				tip.distance_to(goal), tip.y - goal.y, pose._lean])
		else:
			print("CONTACT %s %s %s no contact claimed (%s)" % [agent, action, side, pose.mode])

func shoot(agent: String, action: String, routine, settle := 2.0, clip := true) -> void:
	if settle > 0.0:
		await until(func(): return false, settle)
	var f := focus(routine)
	contact(agent, action, routine)
	for angle in angles:
		place(angle, f)
		await frames(6)
		await RenderingServer.frame_post_draw
		var path := "%s/%s_%s_%s.jpg" % [out, agent, action, angle]
		film.get_texture().get_image().save_jpg(path, 0.88)
		print("SHOT ", path)
	if clip:
		await film_clip(agent, action, f)

## The clip of an action from beside it (or --clip_angle), --clip seconds at 15 frames a second.
func film_clip(agent: String, action: String, f: Dictionary) -> void:
	var seconds := float(options.get("clip", "4"))
	if seconds > 0.0:
		place("side" if not "clip_angle" in options else str(options["clip_angle"]), f)
		var folder := "%s/%s_%s_clip" % [out, agent, action]
		DirAccess.make_dir_recursive_absolute(folder)
		for frame in int(seconds * 15.0):
			await process_frame
			await process_frame
			await RenderingServer.frame_post_draw
			film.get_texture().get_image().save_jpg("%s/%04d.jpg" % [folder, frame], 0.85)
		print("CLIP ", folder)
