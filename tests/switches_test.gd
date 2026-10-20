extends SceneTree
## The world's switchable things for pictures in another state (scripts/nordic/switches.gd, DECISIONS 260): the lodge
## on its shell, its private wing furnished;
##   - a state's words read as items and a time of day, and words it can't read said back;
##   - tools/shot.gd's cameras carry their state as the Agora server writes it (a place's fourth field, a view's second,
##     a place's second by hand), and a camera without one has none;
##   - the office's lights and blinds are listed with how they start, on and up;
##   - "lights off" in the office turns them off and brings the blinds all the way down at once (as the switch does,
##     without the fall), "blinds down" brings the blinds alone, a room named in other words finds its switches, and an
##     item nothing switches is said back while the rest goes back to how the world started; a camera in the
##     kitchen never switches the office's lights, one on the home wing does.
##   godot --headless --path . --script tests/switches_test.gd
const Preview = preload("res://scripts/nordic/interiors/preview.gd")
const Switches = preload("res://scripts/nordic/switches.gd")
const Wait = preload("res://tests/wait.gd")

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	var parsed := Switches.parse("Office lights off,  blinds down, dusk, lights sideways")
	assert(parsed["items"].size() == 2 and parsed["items"][0]["which"] == "office" and parsed["items"][0]["kind"] == "lights"
		and parsed["items"][0]["value"] == "off" and parsed["items"][1]["which"] == "", "A state reads as its items: %s." % str(parsed["items"]))
	assert(parsed["time"] == "dusk" and Array(parsed["bad"]) == ["lights sideways"], "Its time of day, and what it can't read.")
	# The cameras as tools/shot.gd reads them (never run headless: its parsing only).
	var shot: SceneTree = load("res://tools/shot.gd").new()
	var place: Dictionary = shot.parse_camera("place:lodge office|back|4|office lights off, blinds down")
	assert(place["place"]["words"] == "lodge office" and place["place"]["side"] == "back" and place["place"]["metres"] == 4.0
		and place["state"]["items"].size() == 2, "A place's state is its fourth field: %s." % str(place))
	var view: Dictionary = shot.parse_camera("view:interior_home_office|lights off, dusk")
	assert(view["view"] == "interior_home_office" and view["state"]["time"] == "dusk", "A view's is its second.")
	assert(shot.parse_camera("place:lodge office|lights off")["state"]["items"][0]["value"] == "off", "By hand, a place's second.")
	assert(not shot.parse_camera("place:lodge office||").has("state") and not shot.parse_camera("view:Hall").has("state"),
		"A camera without a state has none.")
	assert(shot.parse_camera("1,2,3 > 4,5,6 @60|blinds down")["state"]["items"][0]["kind"] == "blinds", "A camera's too.")
	shot.free()
	var stage_root := Node3D.new()
	root.add_child(stage_root)
	var stage := Preview.stage(stage_root, "lodge", {"light": false})
	await process_frame
	var wing: Node3D = stage["interior"].get("wing")
	assert(Array(Switches.listed(self)) == ["office lights on|off=on", "office blinds up|down=up"], "The office's lights and blinds switch: %s." % str(Switches.listed(self)))
	var started := Switches.start(self)
	assert(started == {"office lights": "on", "office blinds": "up"}, "Lights on and blinds up as it starts.")
	var dark := Switches.apply(self, Switches.parse("lights off"), "lodge office", started)
	assert(not wing.office_lit and wing.blinds == 1.0 and wing.blind_cloth.visible, "Lights off brings the blinds down with them, at once.")
	assert(Array(dark["set"]) == ["office lights off", "office blinds down"] and dark["changed"], "And says so: %s." % str(dark["set"]))
	var blinds := Switches.apply(self, Switches.parse("blinds down"), "lodge office", started)
	assert(wing.office_lit and wing.blinds == 1.0 and Array(blinds["set"]) == ["office blinds down"], "Blinds down alone: %s." % str(blinds["set"]))
	var named := Switches.apply(self, Switches.parse("computer room lights off"), "", started)
	assert(not wing.office_lit and Array(named["missing"]).is_empty(), "The computer room's lights are the office's.")
	var none := Switches.apply(self, Switches.parse("kitchen lights off"), "lodge office", started)
	assert(Array(none["missing"]) == ["kitchen lights off"] and wing.office_lit and wing.blinds == 0.0 and not wing.blind_cloth.visible,
		"A light nothing switches is said back, and the rest is as it started.")
	var kitchen := Switches.apply(self, Switches.parse("lights off"), "lodge kitchen", started)
	assert(Array(kitchen["missing"]) == ["lights off"] and wing.office_lit, "The kitchen's lights off is never the office's.")
	var wing_off := Switches.apply(self, Switches.parse("lights off"), "home wing", started)
	assert(Array(wing_off["missing"]).is_empty() and not wing.office_lit, "The home wing's lights include its office's.")
	stage_root.queue_free()
	await process_frame
	Wait.done(self, "PASS: a state reads as items and a time; the office's lights and blinds switch for a picture, at once, by its own words or the room's, and what nothing switches is said back")
