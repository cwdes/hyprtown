extends Node3D
## Runtime bindings only. The visible environment already exists in the saved scene.
## Records come from two sources: the checked-in seed (places and founding contractors)
## and the sidecar's charter (grants, plus contractors created through approvals).
const Walker = preload("res://scripts/player.gd")
const Interface = preload("res://scripts/interface.gd")
const SidecarClient = preload("res://scripts/sidecar_client.gd")
const AgoraServer = preload("res://scripts/agora_server.gd")
const ContractorBody = preload("res://scripts/contractor.gd")
const Nameplate = preload("res://scripts/nameplate.gd")
const Residents = preload("res://scripts/residents.gd")
const Couriers = preload("res://scripts/couriers.gd")
const Notices = preload("res://scripts/notices.gd")
const Away = preload("res://scripts/away.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
## The world's light (overcast, dusk) and its grant architecture.
const NordicLight = preload("res://scripts/nordic/light.gd")
const NordicGrants = preload("res://scripts/nordic/grants.gd")
const NordicInteriors = preload("res://scripts/nordic/interiors/interiors.gd")
const NordicNavigation = preload("res://scripts/nordic/navigation.gd")
const NordicForest = preload("res://scripts/nordic/forest.gd")
const NordicSkyDisplay = preload("res://scripts/nordic/sky_display.gd")
const NordicProbes = preload("res://scripts/nordic/probes.gd")
const NordicGroundMap = preload("res://scripts/nordic/ground_map.gd")
const NordicRainMap = preload("res://scripts/nordic/rain_map.gd")
const NordicDecals = preload("res://scripts/nordic/decals.gd")
const NordicBudget = preload("res://scripts/nordic/budget.gd")
const NordicWind = preload("res://scripts/nordic/wind.gd")
const NordicAmbience = preload("res://scripts/nordic/ambience.gd")
const NordicMoorings = preload("res://scripts/nordic/moorings.gd")
const NordicBirds = preload("res://scripts/nordic/birds.gd")
const NordicSmoke = preload("res://scripts/nordic/smoke.gd")
const NordicSeaLife = preload("res://scripts/nordic/sea_life.gd")
const NordicMotes = preload("res://scripts/nordic/motes.gd")
const NordicSurfaces = preload("res://scripts/nordic/surfaces.gd")
const NordicFootsteps = preload("res://scripts/nordic/footsteps.gd")
const NordicSmallLife = preload("res://scripts/nordic/small_life.gd")
const NordicTraces = preload("res://scripts/nordic/traces.gd")
const NordicSpray = preload("res://scripts/nordic/spray.gd")
const NordicWeather = preload("res://scripts/nordic/weather.gd")
const NordicRain = preload("res://scripts/nordic/rain.gd")
## One sound palette: a soft glass tone for what the records announce (approvals, replies, runs done, mail).
const Chimes = preload("res://scripts/chimes.gd")
const NavWalker = preload("res://scripts/walker.gd")
const Updates = preload("res://scripts/updates.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Records = preload("res://scripts/ui/records.gd")
const Motion = preload("res://scripts/ui/motion.gd")
## Push-to-talk and the agents' spoken replies (DECISIONS 97).
const Voice = preload("res://scripts/voice/voice.gd")
## The world browser's screens (scripts/browser/: a real Chromium on in-world surfaces, DECISIONS 100).
const BrowserScreens = preload("res://scripts/browser/screens.gd")
## Sitting down on the world's chairs, sofas, benches and stools (DECISIONS 102).
const Seating = preload("res://scripts/seating/seating.gd")
## Explainers on their makers' tables (scripts/explainers/; for now the offline test server's illustrations only).
const Explainers = preload("res://scripts/explainers/explainers.gd")
## The agents' nameplates say its state in a word and what you can ask of it (thesis move 5).
const AgentAsks = preload("res://scripts/nordic/agent_asks.gd")
const Breakpoints = preload("res://scripts/breakpoints.gd")
const Foia = preload("res://scripts/foia.gd")
const Meetings = preload("res://scripts/meetings.gd")
const Finds = preload("res://scripts/finds.gd")
const Errands = preload("res://scripts/errands.gd")
const CouncilStage = preload("res://scripts/council.gd")
const CouncilResidents = preload("res://scripts/council_residents.gd")
## The four proximity zones the world and the interface share (move 4): E reaches as far as the personal zone.
const Proximity = preload("res://scripts/proximity.gd")
const INTERACT_RANGE := Proximity.ACT_REACH
## Runtime behaviors (DECISIONS 58): Builder's scripts for what in the world reacts while you play, such as doors.
const BEHAVIORS := "res://scripts/behaviors"

var seed: Dictionary
## The grant architecture, drawn from the charter (scripts/nordic/grants.gd), and the homes' interiors
## (scripts/nordic/interiors/interiors.gd: furnished at runtime, Builder's hall and the mail room bound to the server,
## the lodge's live window).
var grants: Node
var interiors: Node
## The trees and ground cover, grown from the bake's placements (scripts/nordic/forest.gd).
var forest: Node3D
## The sky display (scripts/nordic/sky_display.gd: the time and date, mail, agents, what waits for you, Builder's run, the
## world's weather). Under the Environment, so the light reaches it; nothing on it is interactable.
var sky_display: Node3D
## The ambient sound (scripts/nordic/ambience.gd).
var ambience: Node3D
## What is underfoot and the footsteps on it (DECISIONS 114).
var surfaces: Node
var footsteps: Node3D
## Honest traces (scripts/nordic/traces.gd).
var traces: Node3D
## The weather (scripts/nordic/weather.gd: Calm, Changing or Rain, the "?" sheet's) and the rain near the camera
## (scripts/nordic/rain.gd).
var weather: Node
var rain: Node3D
## One of Quality.QUALITIES: "fast" (3D at 60% through FSR or MetalFX, FXAA, cheap shadows), "high" (stills and video)
## or "ultra" (a desktop graphics card). The game starts in Quality.default_quality(): "ultra" on a capable desktop card.
var quality := "fast"
## The light the world is seen in: "overcast" (the default) or "dusk", scripts/nordic/light.gd's LIGHTS.
var light: String = NordicLight.DEFAULT_LIGHT
var player: CharacterBody3D
var ui: CanvasLayer
var sidecar: Node
## Starting the Agora server from the world, and again after it stops to restart (scripts/agora_server.gd).
var agora_server: Node
## The residents going about their homes, and Genesis walking with the user (scripts/residents.gd).
var residents: Node
## Under it, one node per script in scripts/behaviors/ (load_behaviors).
var behaviors: Node
## What Genesis says while it walks with the user (scripts/notices.gd), and the couriers who bring the
## user what needs their attention (scripts/couriers.gd).
var notices: Node
var couriers: Node
## What happened while you were away, and Genesis saying so when you come back (scripts/away.gd).
var away: Node
## Merged changes loading into this world as they arrive, without closing it (scripts/updates.gd).
var updates: Node
## The glass tones the records ring (scripts/chimes.gd).
var chimes: Node
## Push-to-talk: the microphone while the talk key is held, who heard, and the replies spoken (scripts/voice/voice.gd).
var voice: Node
## The browser screens standing in this world, and the one controller that uses them (E at a screen).
var browser_screens: Node
var screen_use: Node
## The seats and you sitting on them (scripts/seating/seating.gd): E near a free seat you face sits you down.
var seating: Node
## Explainers on the agents' tables (scripts/explainers/explainers.gd).
var explainers: Node
## Breakpoint delivery (scripts/breakpoints.gd): what can wait waits until you close a page, stand up or leave a screen.
var breakpoints: Node
## What the agents' nameplates say about what you can ask (scripts/nordic/agent_asks.gd).
var agent_asks: Node
## Public records (scripts/foia.gd): the line that a records delivery was handed to the Lab, at a pause.
var foia: Node
## Agents meeting while they really talk, and Genesis on its rounds (scripts/meetings.gd, DECISIONS 142 and 142).
var meetings: Node
## Agents coming to find you with a watch's news, and where you are for the server (scripts/finds.gd, DECISIONS 150).
var finds: Node
## Agents walking to each other on errands, from the server's records (scripts/errands.gd, DECISIONS 164).
var errands: Node
## The owner's council at its table, from the session records (scripts/council.gd, DECISIONS 189).
var council: Node
## Its members at home in the council hall between sessions (scripts/council_residents.gd, DECISIONS 195).
var council_residents: Node
var destinations: Array[Node3D] = []
## contractor id -> body in the scene, founding and created alike.
var bodies := {}
## Things E can act on besides contractors: {node, label, action}, and optionally the `prompt` the
## interface shows when you are near ("Convene the council"); without one it says "Look at <label>". Something
## brought to you (a courier's envelope, Genesis' draft) says `priority`: within reach, it comes first.
var interactables: Array[Dictionary] = []

## The first charter has been seen: contractors spawned after it are newcomers worth announcing.
var _charter_seen := false

func _ready() -> void:
	var options := launch_options()
	# The "?" sheet's volume for everything (and the ambience's, where there is one).
	NordicAmbience.apply_volumes()
	# After a change loaded (in place, or by a restart): where the player was, and what they had open.
	var carry := Updates.take_carry(self)
	# The graphics: carried across a reload, else --quality, else AGORA_QUALITY or what this machine's card runs.
	set_graphics(carry.get("quality", options.get("quality", Quality.default_quality())))
	# The light: carried across a reload, else --light or AGORA_LIGHT (development), else the user's saved choice. The
	# baked world is already in the default light, as scenes/nordic_atmosphere.tres says (tuned in the editor or not).
	var chosen: String = NordicLight.light_name(carry.get("light", options.get("light", OS.get_environment("AGORA_LIGHT") if OS.get_environment("AGORA_LIGHT") != "" else Settings.light())))
	if chosen != light:
		set_light(chosen)
	seed = JSON.parse_string(FileAccess.get_file_as_string("res://data/world_seed.json"))
	# The seed's contractors and their home ids, at the places the bake laid out (the lodge, the cliff house, the hall,
	# the post...).
	seed["places"] = ($Environment.get_meta("places") as Array).duplicate(true)
	NavWalker.thresholds = []
	for place in seed["places"]:
		destinations.append(get_node("Environment/Places/" + place["id"]))
	for record in seed["contractors"]:
		if record.has("appears"):
			continue  # one that comes with the charter (spawn_created_contractors)
		bodies[record["id"]] = get_node("Environment/Places/%s/%s" % [record["home_place_id"], record["id"]])
	player = Walker.new()
	player.name = "Player"
	# The baked world says where visitors arrive: the Arrival viewpoint is at the player's eye.
	var arrival := get_node("Environment/Viewpoints/Arrival") as Node3D
	player.position = arrival.position - Vector3(0, 1.7, 0)
	# How the world holds the player: its reach, its sea and where a fall brings them back.
	var hold: Dictionary = $Environment.get_meta("player")
	player.bounds = hold["reach"]
	player.fall_net = hold["fall_net"]
	player.home = hold["home"]
	player.sea_level = hold["sea_level"]
	player.wade = hold["wade"]
	player.home_look = arrival.transform * Vector3(0, 0, -20)
	add_child(player)
	Updates.place_player(player, carry)
	Updates.place_movers(self, carry)
	player.interact_requested.connect(interact_nearest)
	player.screen_requested.connect(use_screen)
	player.destination_requested.connect(travel)
	player.stuck.connect(on_stuck)
	# The connection the last world handed on when a change loaded in place, still open; otherwise a new one.
	sidecar = Updates.adopt_connection(self)
	var adopted := sidecar != null
	if not adopted:
		sidecar = SidecarClient.new()
		sidecar.name = "Sidecar"
		# A preview window shows a change in a sandbox with no network: it never talks to the server.
		sidecar.enabled = not options.has("preview")
		add_child(sidecar)
	agora_server = AgoraServer.new()
	agora_server.name = "AgoraServer"
	add_child(agora_server)
	agora_server.setup(self)
	# News that can wait for a pause (thesis move 7), before anything that has news to give.
	breakpoints = Breakpoints.new()
	breakpoints.name = "Breakpoints"
	add_child(breakpoints)
	breakpoints.setup(self)
	ui = Interface.new()
	ui.name = "Interface"
	add_child(ui)
	ui.setup(self)
	if options.has("preview"):
		ui.show_preview_banner(options["preview"])
	player.panel_close_requested.connect(ui.escape)
	# The nameplate of the agent you are talking with goes quiet (scripts/nameplate.gd asks the interface who that is; a
	# weak reference, never a lambda in a static: one outlived the world and corrupted the heap at exit).
	Nameplate.talking = weakref(ui)
	voice = Voice.new()
	voice.name = "Voice"
	add_child(voice)
	voice.setup(self)
	chimes = Chimes.new()
	add_child(chimes)
	chimes.setup(self)
	residents = Residents.new()
	residents.name = "Residents"
	add_child(residents)
	# A capture of a named view keeps everyone at their Stand.
	residents.setup(self, options.has("capture"))
	notices = Notices.new()
	notices.name = "Notices"
	add_child(notices)
	notices.setup(self)
	away = Away.new()
	away.name = "Away"
	add_child(away)
	away.setup(self)
	foia = Foia.new()
	foia.name = "Foia"
	add_child(foia)
	foia.setup(self)
	meetings = Meetings.new()
	meetings.name = "Meetings"
	add_child(meetings)
	meetings.setup(self)
	finds = Finds.new()
	finds.name = "Finds"
	add_child(finds)
	finds.setup(self)
	errands = Errands.new()
	errands.name = "Errands"
	add_child(errands)
	errands.setup(self)
	council = CouncilStage.new()
	council.name = "Council"
	add_child(council)
	council.setup(self)
	couriers = Couriers.new()
	couriers.name = "Couriers"
	add_child(couriers)
	couriers.setup(self, options.has("capture"))
	load_behaviors()
	sidecar.charter_changed.connect(spawn_created_contractors)
	grants = NordicGrants.new()
	grants.name = "Grants"
	add_child(grants)
	grants.setup(self)
	interiors = NordicInteriors.new()
	interiors.name = "Interiors"
	add_child(interiors)
	interiors.setup(self)
	forest = NordicForest.grow($Environment)
	# Reflections outside each pavilion, captured once the forest and the rooms are there.
	NordicProbes.add($Environment)
	# The ground's colour at the plants' roots, drawn once from above.
	$Environment.add_child(NordicGroundMap.new())
	# Where the rain reaches the decks (out of every roof's and crown's shelter), drawn once from above.
	$Environment.add_child(NordicRainMap.new())
	# Weathering: damp at the walls' feet, rain runs, the high-water mark on the piles.
	$Environment.add_child(NordicDecals.new())
	# The frame budget: work the GPU skips where it cannot change the picture (the falls' volumetric fog far off).
	var budget := NordicBudget.new()
	budget.name = "Budget"
	$Environment.add_child(budget)
	# The one wind's and swell's clock, shared by the shaders and everything on the CPU that follows them.
	$Environment.add_child(NordicWind.new())
	# The weather over the light (clear, drizzle, rain, clearing), and the rain near the camera; before the ambience
	# and the smoke, which listen to it.
	weather = NordicWeather.new()
	$Environment.add_child(weather)
	weather.setup(self)
	rain = NordicRain.new()
	$Environment.add_child(rain)
	rain.setup(self)
	# The Mailman's boat riding the swell at its mooring, its lines sagging and tightening (it never leaves).
	var moorings := NordicMoorings.new()
	$Environment.add_child(moorings)
	moorings.setup($Environment)
	sky_display = NordicSkyDisplay.new()
	$Environment.add_child(sky_display)
	sky_display.setup(self)
	# The world's ambient sound, once the rooms, their fires and the forest are there (nature only: it follows the
	# listener, the wind and the light, never a record).
	# Smoke from the lodge's chimney at dusk, bent by the wind's gusts.
	var smoke := NordicSmoke.new()
	$Environment.add_child(smoke)
	smoke.setup(self)
	# Now and then a fish ring on the water near you; very rarely a seal off the eastern skerries.
	var sea_life := NordicSeaLife.new()
	$Environment.add_child(sea_life)
	sea_life.setup(self)
	# Dust drifting in the window light of the lodge and the hall (Ultra).
	var motes := NordicMotes.new()
	$Environment.add_child(motes)
	motes.setup(self)
	# Gulls over the water and on the posts, lifting off as you come near (nature: they follow no record).
	var birds := NordicBirds.new()
	$Environment.add_child(birds)
	birds.setup(self)
	ambience = NordicAmbience.new()
	$Environment.add_child(ambience)
	ambience.setup(self)
	# What is underfoot (the built floors' kinds laid into a grid, the ground's own masks) and the footsteps on it.
	surfaces = NordicSurfaces.new()
	$Environment.add_child(surfaces)
	surfaces.setup($Environment, interiors)
	print("Nordic surfaces: %d floor triangles in %d ms." % [surfaces.triangles, surfaces.built_ms])
	footsteps = NordicFootsteps.new()
	$Environment.add_child(footsteps)
	footsteps.setup(self, surfaces, ambience)
	# Moths round the lamps near you and midges over the heath, at dusk.
	var small_life := NordicSmallLife.new()
	$Environment.add_child(small_life)
	small_life.setup(self)
	# Spray off the skerries' rocks as a swell crest comes in, and off the falls' pool as a gust peaks.
	var spray := NordicSpray.new()
	$Environment.add_child(spray)
	spray.setup(self)
	# Honest traces from real records, fading on their clocks: steam off Builder's mug after a run, the post's desk
	# lamp after the inbox was read, damp prints where a record sent someone walking.
	traces = NordicTraces.new()
	$Environment.add_child(traces)
	traces.setup(self)
	browser_screens = BrowserScreens.new()
	browser_screens.name = "BrowserScreens"
	add_child(browser_screens)
	browser_screens.setup(self)
	# The seats, once the rooms are furnished: markers made from the furniture's own data.
	seating = Seating.new()
	seating.name = "Seating"
	add_child(seating)
	seating.setup(self)
	# The council's members living in the council hall (DECISIONS 195), once its studies have their seats.
	council_residents = CouncilResidents.new()
	council_residents.name = "CouncilResidents"
	add_child(council_residents)
	council_residents.setup(self, options.has("capture"))
	explainers = Explainers.new()
	explainers.name = "Explainers"
	add_child(explainers)
	explainers.setup(self)
	agent_asks = AgentAsks.new()
	agent_asks.name = "AgentAsks"
	add_child(agent_asks)
	agent_asks.setup(self)
	# Walkers cross the pavilions' doorways square on, and walk a mesh rebaked with the rooms' furniture in it
	# (scripts/nordic/navigation.gd refine(): on the navigation server's thread, swapped in when done).
	NavWalker.thresholds = NordicNavigation.thresholds()
	NordicNavigation.refine(self)
	updates = Updates.new()
	updates.name = "Updates"
	add_child(updates)
	updates.setup(self, carry)
	updates.resume(carry, adopted)
	if options.has("capture"):
		capture_frame.call_deferred(options)

## Each script in `folder` (scripts/behaviors/ unless a test says otherwise) becomes a node under Behaviors, in name
## order, once the world is set up; its setup(world), if it has one, may read the player, the residents and the baked
## Environment. Builder writes these (the baked world itself holds no scripts); one that doesn't load, or isn't a
## Node, is left out with a warning. Nothing else is loaded from there.
func load_behaviors(folder: String = BEHAVIORS) -> void:
	if behaviors == null:
		behaviors = Node.new()
		behaviors.name = "Behaviors"
		add_child(behaviors)
	if not DirAccess.dir_exists_absolute(folder):
		return
	var names := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		var script_name := file.trim_suffix(".remap")  # an exported build lists its compiled scripts so
		if script_name.ends_with(".gd") and not names.has(script_name):
			names.append(script_name)
	names.sort()
	for file in names:
		var script = load(folder.path_join(file))
		if not script is GDScript or not script.can_instantiate():
			push_warning("A behavior didn't load: " + file)
			continue
		var made = script.new()
		if not made is Node:
			push_warning("A behavior isn't a Node, so it was left out: " + file)
			if made is Object and not made is RefCounted:
				made.free()
			continue
		made.name = file.get_basename().to_pascal_case()
		behaviors.add_child(made)
		if made.has_method("setup"):
			made.setup(self)

## `--key=value` arguments after `--` (development hooks such as --capture, --quality=fast|high|ultra and
## --light=overcast|dusk).
func launch_options() -> Dictionary:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	return options

## Switches the renderer to one of Quality.QUALITIES (F9 steps through them); anything else means this machine's
## default. On an Apple M2, High costs about three times Fast's frame time; Ultra is for a desktop graphics card.
func set_graphics(level: String) -> void:
	quality = Quality.quality_name(level)
	# The presets with the world's own keys (its Ultra: FSR 2 as anti-aliasing, no SDFGI), and the sun's own softness
	# and reach.
	NordicLight.set_quality($Environment, {"quality": quality}, light)

## Switches the world's light, in place (the "?" sheet's Light setting saves the choice): "overcast" or "dusk".
## Anything else means the default.
func set_light(choice: String) -> void:
	light = NordicLight.light_name(choice)
	NordicLight.set_light($Environment, light, {}, {"quality": quality})

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F9:
		set_graphics(Quality.QUALITIES[(Quality.QUALITIES.find(quality) + 1) % Quality.QUALITIES.size()])
		ui.toast("Graphics: %s" % quality)
		ui.controls_sheet.refresh(ui.hud.is_fullscreen())

func _exit_tree() -> void:
	ContractorBody.Kit.clear_caches()
	ContractorBody.release()

func get_sun() -> DirectionalLight3D:
	return $Environment/Sun

## Seed records merged with the sidecar's view of them; created contractors appended.
func contractor_records() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for record in seed["contractors"]:
		var held: Dictionary = sidecar.charter_record(record["id"])
		if record.has("appears") and held.is_empty():
			continue  # joins with the charter (the Analyst): not one of yours until the charter names it
		var merged: Dictionary = record.duplicate()
		merged.merge(held, true)
		records.append(merged)
	for record in sidecar.charter.get("contractors", []):
		if record.get("origin") == "created":
			records.append(record)
	return records

func contractor_record(contractor_id: String) -> Dictionary:
	for record in contractor_records():
		if record["id"] == contractor_id:
			return record
	return {}

func place_record(place_id: String) -> Dictionary:
	for place in seed["places"]:
		if place["id"] == place_id:
			return place
	return {}

func spawn_created_contractors(charter: Dictionary) -> void:
	var arrived: Array[String] = []
	# A founding contractor that joins with the charter (data/world_seed.json "appears": "with_charter", the Analyst)
	# comes in at its home's Stand once the charter the server sends names it, and not before: until then its home stands
	# empty and nothing says it is there.
	var named: Array = charter.get("contractors", []).map(func(record): return str(record.get("id", "")))
	for record in seed.get("contractors", []):
		if str(record.get("appears", "")) != "with_charter" or bodies.has(record["id"]) or not named.has(record["id"]):
			continue
		var place := get_node_or_null("Environment/Places/" + str(record.get("home_place_id", ""))) as Node3D
		var stand := place.get_node_or_null("Stand") as Node3D if place else null
		if stand == null:
			continue
		var body := ContractorBody.new()
		body.build(record, Color(record["accent"]))
		body.name = record["id"]
		place.add_child(body)
		body.transform = stand.transform
		bodies[record["id"]] = body
		residents.adopt(record["id"])
		arrived.append(record["id"])
	var slots := get_node_or_null("Environment/Court/Commons")
	for record in charter.get("contractors", []):
		if record.get("origin") != "created" or bodies.has(record["id"]):
			continue
		var body := ContractorBody.new()
		body.build(record, Color(record["accent"]))
		body.name = record["id"]
		var slot: int = record.get("slot", 0)
		var marker: Node3D = slots.get_node_or_null("Slot%d/Stand" % slot) if slots else null
		var residence := building_home(str(record.get("home_place_id", "")), str(record["id"]))
		if residence != null:
			# Homed in a building of its own (the Mason built it, DECISIONS 187): at its Stand inside, facing the door.
			residence.add_child(body)
			body.transform = (residence.get_node("Stand") as Node3D).transform
		elif marker:
			marker.add_child(body)
		else:
			# More contractors than authored slots: a spiral that stays on the court.
			add_child(body)
			var turn := slot % 100  # a contractor homed in a building has a slot from 100 up (DECISIONS 187)
			var angle := 2.4 * turn
			body.position = Vector3(sin(angle), 0, cos(angle)) * (6.5 + 0.35 * turn)
			body.look_at(Vector3(0, 0, 0), Vector3.UP, true)
		bodies[record["id"]] = body
		residents.adopt(record["id"])
		arrived.append(record["id"])
	if not arrived.is_empty() and ui != null and ui.hud != null:
		# The bar gains a slot (and a number key) for each newcomer.
		ui.hud.rebuild_places()
	# One approved while the world is open says where it lives; those already there at the first charter are not news.
	if _charter_seen and ui != null:
		for contractor_id in arrived:
			announce_newcomer(contractor_id)
	_charter_seen = true

## A created contractor's home in a building of its own (its record's home_place_id names a building the world placed,
## not "commons": DECISIONS 187), as `Environment/Buildings/<Name>/Residence_<id>` holding its `Stand`: the building's
## next free seat (the model's `Marker_CouncilSeat_<n>`, n from 1, facing as the marker faces: a council chamber
## houses several members, each in its seat), else a spot in the room (the layout's DOORWAYS spot for it, a step aside
## for each resident already there) facing out of the door. Null when it has no such building.
func building_home(label: String, contractor_id: String) -> Node3D:
	return home_in(get_node_or_null("Environment/Buildings") as Node3D, label, contractor_id)

## building_home() under a world's `Buildings` node (static, so a test can stage one).
static func home_in(buildings: Node3D, label: String, contractor_id: String) -> Node3D:
	if buildings == null or label == "" or label == "commons":
		return null
	var holder := buildings.get_node_or_null(label.to_pascal_case()) as Node3D
	if holder == null:
		return null
	var residence := holder.get_node_or_null("Residence_" + contractor_id) as Node3D
	if residence != null:
		return residence
	var already := holder.get_children().filter(func(child: Node): return String(child.name).begins_with("Residence_")).size()
	residence = Node3D.new()
	residence.name = "Residence_" + contractor_id
	holder.add_child(residence)
	var stand := Marker3D.new()
	stand.name = "Stand"
	var seat := holder.find_child("Marker_CouncilSeat_%d" % (already + 1), true, false) as Node3D
	if seat != null:
		# A marker faces its -Z (toward the speaker); a body faces its +Z.
		var at: Transform3D = load("res://scripts/nordic/interiors/interior_kit.gd").relative(seat, holder)
		stand.transform = Transform3D(at.basis * Basis(Vector3.UP, PI), at.origin)
	else:
		var Layout: GDScript = load("res://scripts/nordic/layout.gd")
		var spot: Vector3 = (Layout.DOORWAYS.get(label, [Vector3.ZERO, Vector3.ZERO]) as Array)[1]
		# A body faces its +Z; the building's door is out of its -Z.
		stand.transform = Transform3D(Basis(Vector3.UP, PI), spot + Vector3(0.9 * already, 0.0, 0.0))
	residence.add_child(stand)
	return residence

## What Genesis says when a newcomer first meets it (usability fix 1): what it is for, in plain words, and the one key
## that teaches the rest.
const FIRST_LINE := "Hi, I'm Genesis. Ask me what's important in your mail, or to draft you a helper. ? shows the keys."

## The first launch (scripts/ui/chrome.gd show_first_launch_hint()): Genesis walks with you and stands just behind you
## on arrival, where a newcomer never looks, so the view turns gently to face it and it introduces itself, with Talk.
## Returns false when Genesis isn't walking with you (the caller shows the plain "Press ? for controls" instead).
func meet_genesis() -> bool:
	if not Settings.companion_follows() or not bodies.has(Residents.COMPANION):
		return false
	# Once the residents are set up and Genesis has settled behind you.
	get_tree().create_timer(1.2).timeout.connect(_face_genesis)
	return true

func _face_genesis() -> void:
	if not is_inside_tree() or residents == null or not residents.is_following(Residents.COMPANION):
		ui.toast("Press ? for controls", "", Callable(), 6.0)
		return
	var genesis: Node3D = bodies[Residents.COMPANION]
	# The player faces its -Z. Genesis may still be settling into its place behind you, so each step of the turn
	# aims at where it is now (the short way round), and the view ends on Genesis, not where it was.
	var start := player.rotation.y
	var aim := func() -> float:
		var toward := genesis.global_position - player.global_position
		return atan2(-toward.x, -toward.z)
	if Motion.reduced():
		player.rotation.y = start + wrapf(aim.call() - start, -PI, PI)
	else:
		var turn := func(t: float) -> void:
			player.rotation.y = start + wrapf(aim.call() - start, -PI, PI) * t
		create_tween().tween_method(turn, 0.0, 1.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	notices.say_now("first-run", FIRST_LINE, "Talk", ui.show_contractor.bind(Residents.COMPANION))
	residents.speak(4.0)

## A contractor approved while the world was open says where it moved in and how to get there (usability fixes 2 and
## 7): "Coach has moved in north of Home · 5 travels there", with Go there.
func announce_newcomer(contractor_id: String) -> void:
	var index := stop_of(contractor_id)
	var key := (" · %d travels there" % (index + 1)) if index >= 0 and index < 9 else ""
	var words := "%s has moved in %s" % [contractor_record(contractor_id).get("name", contractor_id), where_words(bodies[contractor_id])]
	# News that can wait for a pause (you approved it from a page): it shows when you close it, with Go there.
	breakpoints.toast(words + key, "Go there", travel.bind(index), 10.0)
	# Genesis says it too, walking with you (usability fix 7's other half).
	notices.notice("moved-in:" + contractor_id, words + ".", 2)
	# And the newcomer introduces itself on its plot, in words from its charter record (DECISIONS 142).
	var record := contractor_record(contractor_id)
	if meetings != null and not record.is_empty():
		meetings.say_over(contractor_id, "I'm %s: %s." % [record.get("name", contractor_id), str(record.get("role", "")).trim_suffix(".")])

## Where something stands, as people say it: "north of Home".
func where_words(node: Node3D) -> String:
	var home := place_record("lodge")
	if home.is_empty() or destinations.is_empty():
		return "here"
	var from: Vector3 = destinations[seed["places"].find(home)].get_node("Arrival").global_position
	var offset := node.global_position - from
	if Vector2(offset.x, offset.z).length() < 8.0:
		return "beside Home"
	# 0 degrees north (-z), 90 east (+x), as the layout's facings count.
	var degrees := fposmod(rad_to_deg(atan2(offset.x, -offset.z)), 360.0)
	var compass := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	return "%s of Home" % compass[int(roundf(degrees / 45.0)) % 8]

# ---- travel: the bar and the number keys -------------------------------------------------------------------------

## Where the bar and the number keys take you, in order (usability fix 2): each place someone lives in, named by who
## you'll meet there ("Genesis", "Builder", "Mailman"), Home, then each contractor created since, at its plot. Places
## nobody lives in besides Home (the Nordic draft islet and the cliff's landing) are left off; teleport() and the "?"
## sheet still reach them. Each stop is {label, tooltip, place (a destination index, or -1), contractor ("" for Home)}.
func travel_stops() -> Array[Dictionary]:
	var stops: Array[Dictionary] = []
	for index in destinations.size():
		var place: Dictionary = seed["places"][index]
		var resident := resident_of(str(place["id"]))
		if resident.is_empty() and place["id"] != "lodge":
			continue
		var building := str(place.get("name", ""))
		var label: String = resident.get("name", building)
		var where := Records.place_phrase(self, str(place["id"]))
		stops.append({"label": label, "place": index, "contractor": str(resident.get("id", "")),
			"tooltip": ("Travel to %s at %s" % [label, where]) if not resident.is_empty() and where != "" else "Travel to " + label})
	var created := contractor_records().filter(func(record): return record.get("origin") == "created" and bodies.has(record["id"]))
	created.sort_custom(func(a, b): return int(a.get("slot", 0)) < int(b.get("slot", 0)))
	for record in created:
		stops.append({"label": str(record["name"]), "place": -1, "contractor": str(record["id"]),
			"tooltip": "Travel to %s, %s" % [record["name"], where_words(bodies[record["id"]])]})
	for index in mini(stops.size(), 9):
		stops[index]["tooltip"] += " · %d" % (index + 1)
	return stops

## The places the bar leaves off (nobody lives there): [{label, place}].
func other_places() -> Array[Dictionary]:
	var shown := travel_stops().map(func(stop): return int(stop["place"]))
	var out: Array[Dictionary] = []
	for index in destinations.size():
		if not shown.has(index):
			out.append({"label": str(seed["places"][index].get("name", "")), "place": index})
	return out

## The founding contractor whose home is this place, or {}.
func resident_of(place_id: String) -> Dictionary:
	for record in seed["contractors"]:
		if record.get("home_place_id", "") == place_id and bodies.has(record["id"]):
			return contractor_record(record["id"])
	return {}

## Seconds between two "stuck" toasts (the body is still eased free each time).
const STUCK_TOAST_GAP := 45.0
var _stuck_said_at := -INF

## The walk got stuck (scripts/player.gd, usability fix 11): the body has been eased aside if it could be; a toast
## says the quick ways out, at most every STUCK_TOAST_GAP seconds.
func on_stuck(nudged: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if ui == null or now - _stuck_said_at < STUCK_TOAST_GAP:
		return
	_stuck_said_at = now
	var keys := "1–%d" % mini(travel_stops().size(), 9)
	ui.toast(("Can't get through there, so you stepped aside. " if nudged else "Can't go that way. ")
		+ "%s travel to anyone on the bar; ? has a map." % keys, "Map", ui.show_controls, 8.0)

## "Take me to Builder", "go home", "Genesis, bring me to the post" (voice, usability finding 6 and thesis move 12): the
## stop those words ask to travel to, by who you'll meet there or the building's name, or -1 when they ask no such
## thing. Only an utterance that opens with the request counts ("can you take me to…" too); a name elsewhere is talk.
const TRAVEL_WORDS := "^\\W*(?:(?:hey|hi|ok|okay|so|please)[\\s,]+)?(?:[\\w']+,\\s*)?(?:please\\s+)?(?:(?:can|could|would) you\\s+)?(?:take me|bring me|walk me|go|travel|teleport me|get me)\\s+(?:back\\s+)?(?:over\\s+)?(?:(home)\\b|to\\s+(?:see\\s+)?(?:the\\s+)?(.+?))\\W*(?:please)?\\W*$"
static var _travel_words: RegEx

func stop_named(text: String) -> int:
	if _travel_words == null:
		_travel_words = RegEx.create_from_string("(?i)" + TRAVEL_WORDS)
	var found := _travel_words.search(text.strip_edges())
	if found == null:
		return -1
	var wanted := ("home" if found.get_string(1) != "" else found.get_string(2)).to_lower().trim_suffix("'s").strip_edges()
	var stops := travel_stops()
	for index in stops.size():
		var stop: Dictionary = stops[index]
		var names := [str(stop["label"]).to_lower()]
		if int(stop["place"]) >= 0:
			names.append(str(seed["places"][int(stop["place"])].get("name", "")).to_lower())
		if str(stop["contractor"]) != "":
			names.append(str(stop["contractor"]).to_lower())
		for name in names:
			if name != "" and (wanted == name or wanted == name.trim_suffix("'s hall") or wanted.trim_prefix("the ") == name):
				return index
	return -1

## Which stop takes you to a contractor (-1 if none does).
func stop_of(contractor_id: String) -> int:
	var stops := travel_stops()
	for index in stops.size():
		if stops[index]["contractor"] == contractor_id:
			return index
	return -1

## The bar's and the number keys' travel: to a place (teleport()), or to stand facing a created contractor at its plot.
func travel(stop: int) -> void:
	var stops := travel_stops()
	if stop < 0 or stop >= stops.size():
		return
	if int(stops[stop]["place"]) >= 0:
		teleport(int(stops[stop]["place"]))
		return
	var body: Node3D = bodies.get(stops[stop]["contractor"])
	if body == null or not is_instance_valid(body):
		return
	ui.close_panel()
	if seating:
		seating.stand(true)
	# A few metres from it on the side you come from, on walkable ground, facing it.
	var at := body.global_position
	var toward := player.global_position - at
	toward.y = 0.0
	toward = toward.normalized() if toward.length() > 0.1 else Vector3(0, 0, 1)
	var spot := at + toward * 2.6
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		var walkable := NavigationServer3D.map_get_closest_point(map, spot)
		if walkable.distance_to(spot) < 4.0:
			spot = walkable
	player.teleport_to(spot + Vector3(0, 0.08, 0), body.global_position)
	player.fade_in()
	residents.arrived(body.get_parent())
	couriers.player_travelled()

## How far from whoever lives at a place travelling there puts you: well inside E's reach (INTERACT_RANGE), as
## travel() does for a created contractor, so "Talk to …" shows as you land.
const LANDING_GAP := 2.6

## Where travelling to `destination` puts you: its Arrival, or, when the one who lives there is at home (at its Stand,
## at a beat or between them) beyond E's reach from the Arrival, LANDING_GAP short of it along the walkable way from
## the Arrival, so you come up on the side you'd walk in from (the Nordic arrivals stand 5.8 to 6.8 m from the
## Stands; DECISIONS 118's note). Nobody home, or no walkable way found: the Arrival.
func landing(destination: Node3D) -> Vector3:
	var arrival: Vector3 = destination.get_node("Arrival").global_position
	var host: Node3D = residents.host_of(destination) if residents else null
	if host == null or arrival.distance_to(host.global_position) <= INTERACT_RANGE - 0.4:
		return arrival
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return arrival
	var spot: Vector3 = residents.meet_point(arrival, host.global_position, LANDING_GAP)
	if spot.distance_to(host.global_position) > INTERACT_RANGE - 0.4:
		return arrival
	return spot + Vector3(0, 0.08, 0)

func _notification(what: int) -> void:
	# Lets the Agora server stop a preview window whose exit stalls: the user's work there is done.
	if what == NOTIFICATION_WM_CLOSE_REQUEST and launch_options().has("preview"):
		print("PREVIEW CLOSING")

func teleport(index: int) -> void:
	if index < 0 or index >= destinations.size():
		return
	ui.close_panel()
	if seating:
		# Travelling from a seat: up at once, then away.
		seating.stand(true)
	var destination := destinations[index]
	# Looking at the resident wherever it is at home (or at its Stand); it turns to you, and the companion comes too.
	player.teleport_to(landing(destination), residents.focus(destination))
	player.fade_in()
	residents.arrived(destination)
	couriers.player_travelled()

## What E would act on from where the player stands, as {prompt, action}: the nearest contractor
## ("Talk to Builder") or thing ("Read the charter") within reach, or {} when there is none. The interface
## asks this ten times a second for its prompt, so it only measures distances. Genesis walking with you is
## always at hand, so it never takes E from anything else: only when nothing else is in reach and you look
## at it (G talks to it anyway).
func nearest_interaction() -> Dictionary:
	# Seated, E is the seat's: get up (the screen it faces is the screen key's, screen_offer()).
	if seating:
		var held: Dictionary = seating.held_interaction()
		if not held.is_empty():
			return held
	var other := _nearest_other()
	# A free seat you are at and facing, if nothing else is nearer (a seat is offered only within reach of it), unless
	# you are looking at the agent within reach: travelling to the Analyst lands you facing her with her chair between
	# you, a step nearer than she is, and E is still "Talk to Analyst".
	if seating:
		var spot: Dictionary = seating.offer()
		if not spot.is_empty() and float(spot["distance"]) < float(other.get("distance", INF)) and not _looking_at_agent(other):
			return spot
	return other

## Whether `other` (from _nearest_other) is an agent you are looking at.
func _looking_at_agent(other: Dictionary) -> bool:
	return other.has("contractor") and residents != null and is_instance_valid(other.get("node")) \
		and residents.looked_at(other["node"], INTERACT_RANGE + 1.0)

## nearest_interaction() without the seats: {prompt, action, distance}, or {}.
func _nearest_other() -> Dictionary:
	var distance := INTERACT_RANGE
	var nearest_contractor := ""
	var nearest_entry := {}
	# Something brought to you comes first while it is within reach: a courier stopped in front of you near
	# Builder opens its envelope, and "Talk to Builder" comes back once it has gone.
	for entry in interactables:
		if entry.get("priority", false) and is_instance_valid(entry["node"]):
			var reach: float = player.global_position.distance_to(entry["node"].global_position)
			if reach < distance:
				distance = reach
				nearest_entry = entry
	if not nearest_entry.is_empty():
		return {"prompt": nearest_entry["prompt"], "action": nearest_entry["action"], "distance": -1.0, "node": nearest_entry["node"]}
	for contractor_id in bodies:
		var body: Node3D = bodies[contractor_id]
		if not is_instance_valid(body) or residents.is_following(contractor_id):
			continue
		var candidate: float = player.global_position.distance_to(body.global_position)
		if candidate < distance:
			distance = candidate
			nearest_contractor = contractor_id
	for entry in interactables:
		if not is_instance_valid(entry["node"]):
			continue
		var candidate: float = player.global_position.distance_to(entry["node"].global_position)
		if candidate < distance:
			distance = candidate
			nearest_entry = entry
	if not nearest_entry.is_empty():
		return {"prompt": nearest_entry.get("prompt", "Look at " + str(nearest_entry["label"])), "action": nearest_entry["action"], "distance": distance, "node": nearest_entry["node"]}
	if nearest_contractor == "" and residents.is_following(Residents.COMPANION) and bodies.has(Residents.COMPANION) \
			and residents.looked_at(bodies[Residents.COMPANION], INTERACT_RANGE):
		nearest_contractor = Residents.COMPANION
	if nearest_contractor != "":
		var who: String = contractor_record(nearest_contractor).get("name", nearest_contractor.capitalize())
		return {"prompt": "Talk to " + who, "action": ui.show_contractor.bind(nearest_contractor), "distance": distance,
			"node": bodies[nearest_contractor], "contractor": nearest_contractor}
	return {}

## The screen key (C): use the screen in view, or leave the one in use (scripts/browser/screen_use.gd). Nothing in a
## world without browser screens.
func use_screen() -> void:
	if screen_use != null:
		screen_use.use_in_view()

## What the screen key would do from where the player is, for its prompt: {prompt, action}, or {}.
func screen_offer() -> Dictionary:
	return screen_use.offer() if screen_use != null else {}

func interact_nearest() -> void:
	var nearest := nearest_interaction()
	if nearest.is_empty():
		ui.toast("Move closer to a contractor, or open Contractors.")
	else:
		# The window it opens grows out of the thing (action 17); if it opened nothing, nothing is left pending.
		ui.shell.grow_from(nearest.get("node"))
		nearest["action"].call()
		if not player.panel_open:
			ui.shell.grow_from(null)

## Development-only render capture (needs a real window, not --headless):
##   godot --path . -- --capture=out.png [--view=Overview] [--place=1]
##                      [--panel=charter|work|job:<id>|directory|about|controls|browser|contractor:genesis[:work]|change:builder]
##                      [--watch] [--browse=<address or words>] [--sample=builder] [--window=2880x1800] [--seconds=30]
##                      [--wait=90] [--expand] [--solid] [--focus=<control name>] [--toast=<text>] [--say=<text>] [--voice=<words>]
##                      [--sit=<furniture>[:<n>]] [--seat-view=third[:<turn>[:<pitch>]]] [--look=<yaw>,<pitch>]
##                      [--light=overcast|dusk] [--panel=board_item:<id>] [--chart=table|large] [--chart-point=<n>]
## `--expand` opens the panel expanded (focus mode), `--solid` in Solid (reduced-transparency) glass. `--focus` gives
## the named control the keyboard focus (to judge its focus ring), `--toast` shows a toast (with a Review action),
## `--say` sends a message from a contractor's chat (a live turn; only ever against a --fake server).
## `--voice` shows words push-to-talk heard for Genesis, waiting in the voice bar (nothing is sent).
## `--sit` seats the player on the n-th seat of that furniture (scripts/seating/seat_spots.gd: sofa_dark, deck_chair,
## bench...), seated at once (`<furniture>@<building>`: that building's, `desk_chair@claude_code`); `--use-screen` then
## presses the screen key there (`--sit=desk_chair@claude_code --use-screen` frames the Workshop's glass); `--seat-view=third` shows them from a little way off (F5; from `turn` degrees round from
## in front of them, `pitch` up), and `--look` turns the first-person view (degrees from the seat's facing, up or down).
## `--light` photographs the world in one of its lights; `--panel=board_item:<id>` opens one board item whole;
## `--chart` waits for the first chart card in the window and shows its table, or opens it large (⤢);
## `--chart-point` waits for a chart drawn in the window and gives point n of it the keyboard focus, so its tooltip
## shows (scripts/ui/chart_plot.gd).
## `--view` renders from a named Environment/Viewpoints camera with the interface hidden. `--place=<n>`
## travels to place n (scripts/nordic/layout.gd PLACES' order: 0 Home, 1 Genesis' cliff house, 2 Builder's hall...)
## before any panel opens. `--browse` with `--panel=browser` opens that page in the browser panel.
## It prints the interface's canvas size and scale ("UI canvas (1710, 1040) scale (2, 2)") before the result.
func capture_frame(options: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Capture requires a real renderer.")
		get_tree().quit(1)
		return
	if options.has("window"):
		# A window of exactly WxH pixels: the project opens maximized, which --windowed --resolution
		# does not override. 2880x1800 on a Retina display is the mocks' 1440x900 pt frame.
		var pixels := (options["window"] as String).split("x")
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(int(pixels[0]), int(pixels[1])))
		DisplayServer.window_set_position(Vector2i(40, 40))
		# A compositor may tile the window to another size: the picture is still rendered at exactly WxH (the
		# interface laid out for that canvas), stretched into whatever the window became.
		var window := get_window()
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		window.content_scale_size = Vector2i(int(pixels[0]), int(pixels[1]))
		window.content_scale_factor = DisplayServer.screen_get_scale()
		for frame in 3:
			await get_tree().process_frame
	if options.has("place"):
		teleport(int(options["place"]))
	if options.has("light"):
		set_light(str(options["light"]))
	if options.has("view"):
		var camera: Camera3D = get_node("Environment/Viewpoints/" + options["view"])
		camera.make_current()
		ui.set_photo_mode(true)
	if options.has("thesis-view"):
		await thesis_view(str(options["thesis-view"]))
	if options.has("sit") and seating:
		var parts := str(options["sit"]).split(":")
		var chosen: Node3D = seating.find(parts[0], int(parts[1]) if parts.size() > 1 else 0)
		if parts[0].contains("@"):
			# <furniture>@<building>: that furniture's seat in that building (desk_chair@claude_code).
			var held := parts[0].split("@")
			var building := get_node_or_null("Environment/Buildings/" + held[1].to_pascal_case())
			var found: Array = seating.seats.filter(func(seat: Node3D): return seat.furniture == held[0] and building != null and building.is_ancestor_of(seat))
			chosen = found[0] if not found.is_empty() else null
		if chosen == null:
			push_error("No seat %s to sit on." % options["sit"])
		elif options.has("use-screen") and not Motion.reduced():
			# Sat down as the owner sits, with the motion (an instant sit settles the eye a few centimetres back), to use
			# the screen the seat faces.
			player.teleport_to(chosen.floor_point() + chosen.forward() * 0.6, chosen.global_position + chosen.forward() * 3.0)
			await get_tree().physics_frame
			seating.sit(chosen)
			var settled := Time.get_ticks_msec() + 8000
			while seating.phase != "seated" and Time.get_ticks_msec() < settled:
				await get_tree().process_frame
		else:
			seating.sit_now(chosen)
			if options.has("look"):
				var turn := str(options["look"]).split(",")
				player.rotation.y = player.look_centre + deg_to_rad(float(turn[0]))
				player.camera.rotation.x = deg_to_rad(float(turn[1])) if turn.size() > 1 else 0.0
			var seen := str(options.get("seat-view", "")).split(":")
			if seen[0] == "third":
				seating.toggle_view()
				if seen.size() > 1:
					seating.turn_view(float(seen[1]), float(seen[2]) if seen.size() > 2 else 14.0)
	if options.has("use-screen"):
		# The screen key from where you are (seated: a seat facing a screen, --sit), the view eased onto the glass.
		for frame in 4:
			await get_tree().process_frame
		use_screen()
		await get_tree().create_timer(1.0).timeout
	if options.has("sample"):
		# Start a labelled sample run for this contractor and capture it in progress.
		await get_tree().create_timer(1.0).timeout
		sidecar.start_sample_run(options["sample"])
	var panel: String = options.get("panel", "")
	if panel != "":
		await get_tree().create_timer(1.0).timeout  # let the sidecar connect and report
		if panel.begins_with("contractor:"):
			# contractor:<id> or contractor:<id>:<tab>
			var parts := panel.trim_prefix("contractor:").split(":")
			ui.show_contractor(parts[0], parts[1] if parts.size() > 1 else "chat")
		elif panel.begins_with("board_item:"):
			ui.show_board_item(panel.trim_prefix("board_item:"))
		elif panel.begins_with("job:"):
			ui.show_job(panel.trim_prefix("job:"))
		elif panel.begins_with("change:"):
			# The latest change a contractor's task produced, in the 2D diff reader.
			var run: Dictionary = sidecar.latest_run(panel.trim_prefix("change:"))
			var change: Dictionary = ui.artifact_of(run, "diff")
			if not change.is_empty():
				ui.show_artifact(run["id"], change["id"])
		else:
			ui.call("show_" + panel)
		if options.has("expand"):
			ui.toggle_focus()
		if options.has("solid"):
			ui.set_reduced_transparency(true)
		ui.finish_transitions()
		if options.has("focus"):
			var focused := ui.root.find_child(str(options["focus"]), true, false) as Control
			if focused:
				focused.grab_focus()
		if options.has("say") and panel.begins_with("contractor:"):
			# Sends a message from the chat once its transcript has loaded, to capture a live turn (use a --fake server).
			var loaded := Time.get_ticks_msec() + 10000
			while not ui.history_loaded and Time.get_ticks_msec() < loaded:
				await get_tree().process_frame
			if sidecar.live:
				push_warning("--say is for the offline test model; nothing was sent to a live server.")
			else:
				ui.chat_input.text = str(options["say"])
				ui.submit_chat()
		if options.has("chart"):
			var shown := Time.get_ticks_msec() + 15000
			var card: Control = null
			while Time.get_ticks_msec() < shown:
				card = ui.root.find_child("ChartCard", true, false) as Control
				if card != null and not card.record().is_empty():
					break
				await get_tree().process_frame
			if card != null and str(options["chart"]) == "table":
				card.set_view("table")
			elif card != null:
				card.expand()
			ui.finish_transitions()
		if options.has("chart-point"):
			# A chart card's point with the keyboard focus, its tooltip showing, once the chart has arrived and drawn.
			var drawn := Time.get_ticks_msec() + 15000
			var plot: Control = null
			while Time.get_ticks_msec() < drawn:
				plot = ui.root.find_child("Plot", true, false) as Control
				if plot != null and not plot.targets.is_empty():
					break
				await get_tree().process_frame
			# A page redrawn by a server update (the board's) draws its card again: hold the focus for a moment.
			var hold := Time.get_ticks_msec() + 3000
			while Time.get_ticks_msec() < hold:
				plot = ui.root.find_child("Plot", true, false) as Control
				if plot != null and plot.focused != int(options["chart-point"]) and not plot.targets.is_empty():
					plot.mouse_filter = Control.MOUSE_FILTER_IGNORE  # the hidden window's pointer must not move it
					plot.grab_focus()
					plot.set_focus(int(options["chart-point"]))
				await get_tree().process_frame
		if options.has("browse") and panel == "browser":
			# What the browser opens, as if typed into its address field, once it has had a moment to start.
			await get_tree().create_timer(1.5).timeout
			ui.browser_page.navigate(options["browse"])
	if options.has("screen"):
		# At the lodge's browser screen, using it (--screen=use) or looking at it (--screen=look), --screen-url=<page>.
		await browser_screens.stage(self, options)
	if options.has("toast"):
		ui.toast(str(options["toast"]), "Review", ui.show_approvals)
	if options.has("voice"):
		# Words heard and waiting to be sent to Genesis, as push-to-talk shows them (the countdown held).
		voice.heard = {"text": str(options["voice"]), "to": "genesis", "how": "named"}
		voice.phase = "confirming"
		voice.confirm_left = 999.0
		voice.refresh()
	# Real time for staged moments (macOS throttles background windows, so frames are unreliable),
	# then frames for Forward+ to converge screen-space effects and compile pipelines.
	if options.has("seconds"):
		await get_tree().create_timer(float(options["seconds"])).timeout
	for frame in int(options.get("wait", "90")):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var canvas := get_viewport().get_visible_rect().size
	var stretch := get_viewport().get_final_transform().get_scale()
	print("UI canvas (%s, %s) scale (%s, %s)" % [plain_number(canvas.x), plain_number(canvas.y), plain_number(stretch.x), plain_number(stretch.y)])
	var result := get_viewport().get_texture().get_image().save_png(options["capture"])
	print("Capture result: ", result)
	get_tree().quit(result)

## A development picture of the explainer kit (docs/research/hci_thesis.md), once its record has arrived from the server
## (use a --fake one): --thesis-view=explainer (Genesis' table with --explainer-demo). The player stands where the
## picture is taken.
func thesis_view(which: String) -> void:
	var parts := which.split(":")
	var deadline := Time.get_ticks_msec() + 15000
	var eye := Transform3D.IDENTITY
	var stand := Vector3.ZERO
	match parts[0]:
		"explainer":
			while (explainers == null or explainers.shown.is_empty()) and Time.get_ticks_msec() < deadline:
				await get_tree().process_frame
			var object: Node3D = explainers.shown.get("genesis") if explainers else null
			if object == null:
				push_error("No explainer arrived (run a --fake server and --explainer-demo=bars).")
				return
			eye = object.global_transform * Transform3D(Basis.looking_at(Vector3(0, 0.12, -0.05) - Vector3(0.0, 0.85, 1.25), Vector3.UP), Vector3(0.0, 0.85, 1.25))
			stand = object.global_transform * Vector3(0.0, -0.76, 1.0)
		_:
			push_error("Unknown --thesis-view: " + which)
			return
	player.teleport_to(stand, eye.origin + (-eye.basis.z) * 3.0)
	var camera := Camera3D.new()
	camera.name = "ThesisCamera"
	camera.fov = 50.0
	add_child(camera)
	camera.global_transform = eye
	camera.make_current()
	ui.set_photo_mode(true)

## 2 for 2.0, 2.311 for 2.3111: capture logs read like the sizes they report.
func plain_number(value: float) -> String:
	return str(roundi(value)) if is_equal_approx(value, roundf(value)) else "%.3f" % value
