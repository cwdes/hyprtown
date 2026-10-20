extends RefCounted
## The Nordic world's places by the names people use for them, and a camera on any of them as if someone walked there
## and looked: so the owner can say "the stairs at my house" to an agent, and a picture of a place (the Mason's before
## and after, Genesis' pictures) shows that place from where a person would stand, not from a fixed judging view.
##
## Every place is drawn from the layout (scripts/nordic/layout.gd: BUILDINGS, MODEL_MARKERS, MODEL_FLOORS, MODEL_PARTS,
## PLOTS, the grant pieces, the cliff's landing and stair, BOARDWALKS, PATHS, the falls, the sky display, and ROOMS: the
## rooms the owner names, each seen by a judged view of tools/nordic_views.gd), never from
## coordinates of its own, so the places follow the layout when it moves, and a building the Mason adds (BUILDINGS, on a
## plot's `used_by`) is a place by its label's words, its plot's name an alias of it.
##
##   Places.all()                           # name -> {"target" (its middle, to look at), "size" (m to frame), "facing"
##                                          #  (degrees: its front, 0 north, 90 east), "floor" (its floor's height; NAN
##                                          #  for the ground, found by the camera), "about" (one line), "aliases",
##                                          #  "kind", "building" (its building's label, or "")}
##   Places.find("the stairs at my house")  # -> "lodge front stair" ("" when nothing fits)
##   Places.camera("lodge front stair", "west", 6.0, environment, [player_rid])
##   # -> {"transform", "fov", "place", "side", "metres", "floor" (stands on a floor found), "clear" (its sight line
##   #     is clear), "blocked" (sight rays blocked), "haze": true, "ortho": 0.0}, shaped like NordicViews.resolve
##   Places.parse("lodge front stair|west|6") or ("lodge front stair from west 6m")   # -> {"words", "side", "metres"}
##   Places.view_of("lodge office", "")     # -> "interior_home_office": a room, a building seen "inside" and a
##                                          #  building in the wood are photographed by a judged view (camera() uses it)
##
## The camera stands on walkable floor (a ray down onto the colliders, the floor checked against the navigation mesh,
## which keeps only floor someone can walk to: no roofs, rail tops or bare skerries; the grant pieces' decks, added at
## runtime, count too) at eye level (EYE, as tools/nordic_views.gd's), `metres` off (else enough to frame the place at
## FOV, NEAREST to FARTHEST) on `side` (else its front), looking at its middle. A spot in the sea, inside a wall or rock,
## too far above or below the place, or whose sight line is blocked (a ray to the middle, and four to its edges, hits
## something well short of it; a tree's crown, which has no collider, is tested as a cylinder from the forest's own
## placements) gives way to the spots round it (TURNS, then FARTHER for a building, then CLOSER), the first clear one
## taken, else the least blocked: a building is seen whole, in what is round it, from a boardwalk or path a little
## farther off rather than from its own deck. A spot moved onto floor (SNAP) must stay most of its distance (KEEP).
## A plot (plot(), plot_camera()) is seen from its way in, the paths to it through the trees, far enough off for a
## building on it to be seen whole (PLOT_ROOM), with no trunk across the middle of the picture, and from the same spot
## whatever stands on it; a building on a plot without a judged front (the Mason's) is seen from there too.
## Nothing is added to the scene and nothing runs per frame.
const Layout = preload("res://scripts/nordic/layout.gd")
const Flora = preload("res://scripts/nordic/flora.gd")

## Eye height over the floor (tools/nordic_views.gd's EYE).
const EYE := 1.65
const FOV := 60.0
const INSIDE_FOV := 70.0
## The default distance's range (m), and how far off "inside" stands in from the door.
const NEAREST := 3.0
const FARTHEST := 40.0
const IN_FROM_DOOR := 0.9
const SIDES := ["north", "south", "east", "west", "front", "back", "left", "right", "above", "inside"]
const BEARINGS := {"north": 0.0, "east": 90.0, "south": 180.0, "west": 270.0}
## The spots tried round the first (degrees off its bearing), then nearer (shares of the distance).
const TURNS := [0.0, 20.0, -20.0, 40.0, -40.0, 60.0, -60.0, 80.0, -80.0, 100.0, -100.0, 120.0, -120.0]
const CLOSER := [1.0, 0.75, 0.55, 0.4]
## A building is seen with this much more of what is round it (m farther off than framing it alone): the boardwalk or
## path to it, its island, its neighbours, as the owner would picture it, not its glass from its own deck.
const CONTEXT := 10.0
## A building with nowhere clear to stand at its distance is tried farther off (shares of it, up to FARTHEST) before nearer.
const FARTHER := [1.4, 1.9, 2.5]
## A spot moved onto the nearest floor keeps at least this share of its distance (else a building's own deck stands in
## for the boardwalk round it, and the picture is its glass at arm's length).
const KEEP := 0.7
## A building's picture is taken from open ground: nothing within CRAMPED m of the eye to either side of the view
## (SIDE_TURN degrees off it) or over it (a roof, a wall filling half the frame).
const CRAMPED := 5.0
## A trunk this near the middle of a plot's picture (degrees, of about 90 across) and wider than this blocks it.
const TRUNK_SPREAD := 14.0
const TRUNK_WIDTH := 3.0
## A plot is seen from no nearer than this beyond its half-width (m): room for a pavilion that fills it to be seen whole.
const PLOT_ROOM := 4.5
## A plot is looked at this high over its ground: the middle of a pavilion that goes up on it, its ground low in the frame.
const PLOT_HEIGHT := 2.0
## How far round from its front (degrees) a building is seen before its back is tried.
const FRONT_SIDE := 75.0
const SIDE_TURN := 38.0
## "above": a high three-quarter view, this far off the front, looking down this steeply, this much farther off.
const THREE_QUARTER := 30.0
const ABOVE_PITCH := 32.0
const ABOVE_REACH := 1.25
## A stair seen from its top (its upper floor) is seen from near its head, looking down the flight to its foot.
const STAIR_HEAD := 3.4
## How far a spot with no floor under it moves to the nearest walkable floor (a boardwalk is narrow).
const SNAP := 3.0
## A floor is no steeper than this (its normal's y), and not the sea floor.
const FLOOR_NORMAL := 0.6
const SEA_CLEAR := 0.3

# ---- names --------------------------------------------------------------------------------------------------------

## What people call each building (a building not named here, the Mason's, is called by its label's words).
const BUILDING_NAMES := {"lodge": "lodge", "builders_hall": "hall", "correspondent_post": "post",
	"genesis_cliff_house": "cliff house", "lab": "lab", "claude_code": "workshop", "council_hall": "council hall"}
## Each model marker's words after its building's name (a marker not here: its own words; "": not a place, as the
## post's jetty marker, where the jetty, a place of its own, meets its deck).
const MARKER_NAMES := {"Marker_StairFront": "front stair", "Marker_StairEast": "east stair",
	"Marker_Door_front": "front door", "Marker_Door_east": "east door", "Marker_Door_courtyard": "courtyard door",
	"Marker_Courtyard": "courtyard", "Marker_StairFoot": "stair", "Marker_Entrance": "door", "Marker_Jetty": "",
	"Marker_Terrace": "terrace", "Marker_Board": "board", "Marker_Screens": "screens", "Marker_Desk": "desk"}
## Each building's decks and terraces (MODEL_FLOORS), in order (more than named: "deck 2", "deck 3").
const DECK_NAMES := {"lodge": ["deck", "side deck"], "council_hall": ["stoa"]}
## Which door "inside" goes in by, by building (else its first door or entrance).
const DOORS := {"lodge": "Marker_Door_front"}
## The rooms the owner names, each seen by a judged view (tools/nordic_views.gd) that shows it whole: [building, view,
## the view from its other side ("back"), one line]. A room's name starts with its building's, so the owner's words for
## the building ("my house") count for the room too.
const ROOMS := {
	"lodge kitchen": ["lodge", "interior_lodge_fire", "interior_lodge_window",
		"The lodge's main room: the kitchen, the dining table and the hearth, the glass to the deck."],
	"lodge lounge": ["lodge", "interior_home_living", "home_living_back",
		"The living room in the lodge's home wing: the sofa, the TV and the linear fire."],
	"lodge office": ["lodge", "interior_home_office", "home_shelves",
		"The owner's office (the computer room) in the back corner of the lodge's home wing: the desk with the wall screen, the built-in shelves, the glass to the fjord."],
	"lodge reading corner": ["lodge", "home_reading", "",
		"The reading corner by the home wing's west glass: the armchair, the globe."],
}
## The buildings in the wood, seen by their judged front (from their path, between the trees) when no side or distance
## is asked: from anywhere else a trunk or a neighbour fills half the picture.
const OUTSIDE_VIEWS := {"lab": "lab_front", "claude_code": "ccb_path"}
## A building seen "inside": its judged view of its main room (the lodge's is its main room's).
const INSIDE_VIEWS := {"lodge": "interior_lodge_fire", "builders_hall": "interior_hall_threshold",
	"correspondent_post": "interior_mail_table", "genesis_cliff_house": "interior_cliff_shelves",
	"lab": "interior_lab_board", "claude_code": "ccb_hall", "council_hall": "interior_council_table"}

## What the owner and the agents call places: the way people name them to the agents ("my house", "the stairs at the
## Mason's house", "the Mailman's"), the org (data/agent-comms-org.json: the Well, the Post) and the words
## Genesis' pictures and the Mason's before-and-after pictures were matched by (reach.py, automerge.py). Layout.PLACES'
## names and ids, and each used plot's "plot <n>", are added to these.
const ALIASES := {
	"lodge": ["my house", "my home", "home", "the house", "the owner's house", "your house", "your home", "main house",
		"home base", "the lodge", "center of the main island", "middle of the main island", "the house in the middle"],
	"lodge front stair": ["lodge stair", "front stair", "front steps"],
	"lodge east stair": ["lodge side stair", "lodge south stair", "side stair", "south stair"],
	"lodge front door": ["front door", "my front door"],
	"lodge east door": ["lodge side door", "side door"],
	"lodge courtyard": ["courtyard", "my courtyard"],
	"lodge deck": ["deck", "my deck", "arrival", "the arrival", "lodge porch"],
	"lodge side deck": ["lodge south deck"],
	"home wing": ["lodge home wing", "private wing"],
	"lodge kitchen": ["main room", "great room", "kitchen", "my kitchen", "dining room", "dining table",
		"hearth", "fireplace", "inside my house", "inside the lodge"],
	"lodge lounge": ["living room", "my living room", "tv room", "lounge", "sofa", "couch", "tv",
		"my tv"],
	"lodge office": ["office", "the office", "computer room", "my computer room", "the computer room", "my office",
		"home office", "study", "my study", "my desk", "the desk", "desk", "computer", "my computer", "workroom",
		"office at home", "office in my house"],
	"lodge reading corner": ["reading corner", "reading nook", "reading chair", "armchair"],
	"hall": ["the well", "well", "mason's hall", "mason's house", "mason", "the mason's", "builder's hall", "builder",
		"construction", "the hall"],
	"hall stair": ["hall steps", "well stair", "mason's stair"],
	"hall door": ["well door", "hall entrance"],
	"hall deck": ["hall terrace", "well deck"],
	"post": ["the post", "mailman's post", "mailman", "mailman's", "mailman's house", "mailman area", "mail",
		"post office", "correspondence", "mail room"],
	"jetty": ["post jetty", "mailman's jetty", "the jetty", "pier", "mooring"],
	"boat": ["mailman's boat", "the boat"],
	"cliff house": ["genesis' house", "genesis' home", "genesis", "genesis' place", "genesis pavilion", "ledge",
		"cliff ledge", "the cliff house"],
	"cliff house terrace": ["genesis' terrace"],
	"cliff house door": ["genesis' door"],
	"mast": ["radio mast", "antenna", "genesis' mast"],
	"cliff stair": ["stair up the cliff", "stairs to the cliff house", "genesis' stair", "cliff steps", "the climb"],
	"landing": ["cliff landing", "the landing", "foot of the cliff"],
	"falls": ["waterfall", "the falls", "the waterfall", "plunge pool", "falls pool", "the pool"],
	"lab": ["project lab", "the lab", "analyst", "analyst's lab", "analyst's house"],
	"lab board": ["pin board", "string board", "the board"],
	# The Workshop: the owner's own coding room, where their terminal comes up over the glass (building id claude_code).
	# The word "workshop" is its own; the Mason's hall is the Well.
	"workshop": ["the workshop", "workshop building", "coding building", "the coding building", "code building",
		"code workshop", "terminal", "my terminal", "the terminal", "terminal building"],
	"workshop desk": ["foreman's desk", "workshop screen", "terminal screen", "my terminal desk"],
	"council hall": ["council", "the council", "council chamber", "council table", "rotunda"],
	"council hall stair": ["council steps"],
	"council hall stoa": ["stoa"],
	"draft islet": ["draft", "formwork", "the draft islet"],
	"junction": ["the junction", "junction islet", "boardwalk junction"],
	"sky display": ["sky", "the sky display", "display", "sky screen"],
	"west boardwalk": ["side boardwalk", "boardwalk to the landing", "boardwalk to the cliff"],
	"east boardwalk": ["lodge boardwalk", "front boardwalk", "boardwalk from my house"],
	"hall boardwalk": ["boardwalk to the hall", "well boardwalk", "mason's boardwalk"],
	"post boardwalk": ["boardwalk to the post", "mail boardwalk", "mailman's boardwalk"],
	"draft boardwalk": ["boardwalk to the draft islet"],
	"council boardwalk": ["boardwalk to the council"],
	"north path": ["path to the lab"],
	"south path": ["path to the south plot"],
	"southwest path": ["path to the workshop"],
	"crown path": ["path to the crown"],
	"plot 3": ["south plot", "the south plot"],
	"plot 4": ["crown", "the crown", "mason's plot"],
}
## One line on the places that need more than their name.
const ABOUT := {
	"lodge": "The owner's home (the lodge), in the centre of the main island on its east shore; you arrive on its deck.",
	"lodge front stair": "The lodge's front stair, where its deck steps down to the east boardwalk.",
	"lodge east stair": "The lodge's side stair, on its south side, where its deck steps down to the west boardwalk.",
	"lodge courtyard": "The narrow courtyard between the lodge's back wing and its home wing, open to the west.",
	"home wing": "The lodge's private wing behind its main wing, seen from outside: the living room and the office.",
	"hall": "The Mason's hall (the Well), on its own island by the cliff and the falls; the world's map lies in it.",
	"post": "The Mailman's post, on an eastern skerry; its jetty runs east from the deck.",
	"jetty": "The Mailman's jetty, east from the post's deck to the boat (shown while his mail grant holds).",
	"cliff house": "Genesis' cliff house, on the ledge cut into the fjord's cliff, up the stair from the landing.",
	"cliff stair": "The stair cut into the cliff, three flights from the landing up to the cliff house's ledge.",
	"landing": "The concrete landing at the cliff's foot, where the west boardwalk ends and the cliff stair starts.",
	"falls": "The waterfall off the cliff's top into the pool behind the hall.",
	"lab": "The Analyst's Project Lab on the main island's north plot, the pin board on its back wall.",
	"workshop": "The Workshop on the main island's south-west plot, where the owner runs their own terminal and Claude Code: a long sawtooth-roofed hall, six benches, the desk at its far end.",
	"workshop desk": "The desk on the dais at the Workshop's west end, its screen facing the chair, the hall before it.",
	"council hall": "The council's hall on its own islet south of the draft boardwalk: a round chamber under a lantern.",
	"draft islet": "The bare draft islet, where formwork stands while a Genesis draft waits for the owner.",
	"junction": "The junction islet, where the east boardwalk meets the post's and the draft islet's.",
	"sky display": "The sky display, high over the open sea east of the skerries.",
	"west boardwalk": "From the lodge's side stair across the main island and the channel to the landing.",
	"east boardwalk": "From the lodge's front stair over the water to the junction islet.",
	"hall boardwalk": "From the west boardwalk's junction down the hall's front to its steps.",
	"post boardwalk": "From the junction islet north-east to the post.",
	"draft boardwalk": "From the junction islet south-east to the draft islet.",
	"council boardwalk": "From the draft boardwalk's turn to the council hall's steps.",
	"north path": "From the east boardwalk north through the wood to the lab.",
	"northwest path": "Off the north path to the free plot north-west.",
	"south path": "From the west boardwalk south to the free plot on the main island's south shore.",
	"southwest path": "Off the south path to the Workshop.",
	"crown path": "Off the north path up to the crown north-west of the lodge (plot 4).",
}

## Words that say nothing about which place (dropped once the aliases have had their say: "my house" is one).
const STOP := {"the": true, "a": true, "an": true, "at": true, "by": true, "of": true, "my": true, "to": true, "on": true,
	"in": true, "near": true, "next": true, "from": true, "with": true, "and": true, "our": true, "your": true, "his": true,
	"her": true, "its": true, "that": true, "this": true, "there": true, "here": true, "over": true, "up": true,
	"down": true, "around": true, "round": true, "outside": true, "inside": true, "place": true, "area": true,
	"spot": true, "one": true, "which": true, "where": true, "is": true, "leads": true, "lead": true, "that's": true,
	"between": true, "behind": true, "beside": true, "for": true, "o": true, "it": true, "go": true, "corner": true,
	"back": true, "new": true, "old": true, "little": true, "big": true}
## Words worth less than a name's own when they stand alone ("the lab house" is the lab).
const GENERIC := {"house": true, "home": true, "building": true, "island": true, "main": true}
## Words that mean the same here.
const SYNONYMS := {"stairs": "stair", "steps": "stair", "step": "stair", "staircase": "stair", "stairway": "stair",
	"waterfall": "falls", "dock": "jetty", "entrance": "door", "entry": "door", "entryway": "door", "walkway": "boardwalk",
	"centre": "center", "middle": "center", "masons": "mason", "mailmans": "mailman", "genesiss": "genesis",
	"builders": "builder", "analysts": "analyst", "owners": "owner"}
## Compass words written as two, as one ("north-west" and "north west" are "northwest").
const COMPOUNDS := [["north", "west"], ["north", "east"], ["south", "west"], ["south", "east"]]

static var _all := {}
static var _keys := {}       # name or alias's words, joined -> place
static var _bare := {}       # the same without STOP words
static var _phrases := []    # [tokens, place], longest first
static var _labels := {}     # place -> [its name's and aliases' meaningful tokens, each an Array]
static var _vocabulary := {}

## Every place, by name (see the header).
static func all() -> Dictionary:
	if _all.is_empty():
		_all = _build()
		_index()
	return _all

static func names() -> PackedStringArray:
	return PackedStringArray(all().keys())

static func has(name: String) -> bool:
	return all().has(name)

## Whether the world's navigation mesh answers yet (it syncs a few physics frames after the world loads): until it
## does, a camera can't tell walkable floor from a roof or a rail's top. Wait for it before the first camera.
static func ready(environment: Node3D) -> bool:
	if environment == null or not environment.is_inside_tree():
		return false
	return _answers(environment.get_world_3d().navigation_map)

## Whether a navigation map has synced its regions (asked before its first sync, it logs an error).
static func _answers(map: RID) -> bool:
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	var arrival: Vector2 = Layout.PLACES[0]["arrival"]
	return NavigationServer3D.map_get_closest_point(map, Vector3(arrival.x, Layout.LODGE_FLOOR, arrival.y)) != Vector3.ZERO

# ---- the places, from the layout -----------------------------------------------------------------------------------

static func _build() -> Dictionary:
	var places := {}
	var a := Layout.anchors()
	var homes: Dictionary = a["homes"]
	var plot_of := {}
	for index in Layout.PLOTS.size():
		var used: String = (Layout.PLOTS[index] as Dictionary).get("used_by", "")
		if used != "":
			plot_of[used] = index
	for label: String in Layout.BUILDINGS:
		var spec: Dictionary = Layout.BUILDINGS[label]
		var home: Dictionary = homes[label]
		var frame: Transform3D = home["frame"]
		var size: Vector3 = spec["size"]
		var name := building_name(label)
		var entry := {"target": frame * Vector3(0.0, size.y * 0.45, 0.0), "size": maxf(size.x, size.z),
			"facing": float(spec["facing"]), "floor": frame.origin.y, "kind": "building", "building": label,
			"extent": size}
		var door: Variant = _door(label, home)
		if door != null:
			entry["door"] = door
		if plot_of.has(label):
			entry["also"] = ["plot %d" % plot_of[label]]
			entry["plot"] = plot_of[label]
		_add(places, name, entry)
		for marker: String in home["markers"]:
			var words: String = MARKER_NAMES.get(marker, _words(marker.trim_prefix("Marker_")))
			if words != "":
				_add(places, "%s %s" % [name, words], _part(label, marker, home["markers"][marker], frame))
		var decks: Array = home["decks"]
		var deck_names: Array = DECK_NAMES.get(label, ["deck"])
		for index in decks.size():
			var deck: Dictionary = decks[index]
			var xform: Transform3D = deck["transform"]
			var area: Vector2 = deck["size"]
			var words: String = deck_names[index] if index < deck_names.size() else "deck %d" % (index + 1)
			# Seen from on it, along its length (as a way is), the glass on one side and the view on the other.
			var along := xform.basis.x if area.x >= area.y else xform.basis.z
			var reach := maxf(area.x, area.y) * 0.45
			var seen := _way(PackedVector3Array([xform.origin - along * reach, xform.origin + along * reach]))
			seen.merge({"kind": "deck", "building": label, "size": clampf(maxf(area.x, area.y) * 0.6, 6.0, 18.0)}, true)
			_add(places, "%s %s" % [name, words], seen)
		for part: String in (Layout.MODEL_PARTS.get(label, {}) as Dictionary):
			var given: Array = Layout.MODEL_PARTS[label][part]
			var rect: Rect2 = given[0]
			var turn := frame.basis * Basis(Vector3.UP, deg_to_rad(float(given[2])))
			_add(places, part, {"target": frame * Vector3(rect.get_center().x, float(given[1]), rect.get_center().y),
				"size": maxf(rect.size.x, rect.size.y), "facing": _bearing(-turn.z), "floor": frame.origin.y, "kind": "part",
				"building": label})
	for name: String in ROOMS:
		var room: Array = ROOMS[name]
		var building: Dictionary = places.get(building_name(room[0]), {})
		if building.is_empty():
			continue
		_add(places, name, {"target": building["target"], "size": 8.0, "facing": building["facing"],
			"floor": building["floor"], "kind": "room", "building": room[0], "about": room[3]})
	# The plots still free (a used one is its building's place, above; one whose building isn't in BUILDINGS yet is a
	# place by that building's words).
	for index in Layout.PLOTS.size():
		var used: String = (Layout.PLOTS[index] as Dictionary).get("used_by", "")
		if used != "" and Layout.BUILDINGS.has(used):
			continue
		var entry := plot(index)
		entry.erase("name")
		entry.erase("aliases")
		if used != "":
			entry["also"] = ["plot %d" % index]
			_add(places, _words(used), entry)
		else:
			_add(places, "plot %d" % index, entry)
	# The grant pieces (shown only with their grants, but always somewhere).
	var jetty_root: Vector3 = (homes["correspondent_post"]["markers"]["Marker_Jetty"] as Transform3D).origin
	var jetty_at: Vector3 = Layout.JETTY["at"]
	var out := Layout.front(Layout.JETTY["facing"])
	var half := (jetty_at - jetty_root).dot(out)
	_add(places, "jetty", {"target": jetty_at + Vector3(0.0, 0.6, 0.0), "size": half * 2.0,
		"facing": _bearing(-out), "floor": jetty_at.y, "kind": "way",
		"line": PackedVector3Array([jetty_root, jetty_at + out * half])})
	var boat_at: Vector3 = Layout.BOAT["at"]
	var to_jetty := jetty_at - boat_at
	to_jetty -= out * to_jetty.dot(out)
	_add(places, "boat", {"target": boat_at + Vector3(0.0, 0.9, 0.0), "size": 9.0, "facing": _bearing(to_jetty),
		"floor": jetty_at.y, "kind": "thing", "about": "The Mailman's boat at the jetty's end (shown with his GitHub grant)."})
	var mast_at: Vector3 = Layout.MAST["at"]
	var ledge_middle := Vector3(Layout.LEDGE.get_center().x, Layout.LEDGE_Y, Layout.LEDGE.get_center().y)
	_add(places, "mast", {"target": mast_at + Vector3(0.0, 5.0, 0.0), "size": 12.0, "facing": _bearing(ledge_middle - mast_at),
		"floor": Layout.LEDGE_Y, "kind": "thing", "about": "Genesis' radio mast at the ledge's north-west corner (with its phone grant)."})
	var pad: Rect2 = Layout.DRAFT["pad"]
	var pad_middle := Vector3(pad.get_center().x, float(Layout.DRAFT["level"]), pad.get_center().y)
	var draft_way: Array = Layout.BOARDWALKS["draft"]
	_add(places, "draft islet", {"target": pad_middle + Vector3(0.0, 1.0, 0.0), "size": maxf(pad.size.x, pad.size.y),
		"facing": _bearing((draft_way[-2] as Vector3) - pad_middle), "floor": pad_middle.y, "kind": "area"})
	# The cliff: its landing, its stair and the falls.
	var landing := Vector3(Layout.LANDING.get_center().x, Layout.LANDING_Y, Layout.LANDING.get_center().y)
	var west_way: Array = Layout.BOARDWALKS["west"]
	_add(places, "landing", {"target": landing + Vector3(0.0, 1.0, 0.0),
		"size": maxf(Layout.LANDING.size.x, Layout.LANDING.size.y), "facing": _bearing((west_way[-2] as Vector3) - landing),
		"floor": Layout.LANDING_Y, "kind": "area"})
	var stair := PackedVector3Array(Layout.stair_way())
	_add(places, "cliff stair", {"target": _along(stair, _length(stair) * 0.5) + Vector3(0.0, 1.0, 0.0),
		"size": 34.0, "facing": _bearing(Vector3(Layout.stair_lane(0) - Layout.stair_lane(1), 0.0, 0.0)),
		"floor": Layout.LANDING_Y, "kind": "stair", "near": 4.0})
	_add(places, "falls", {"target": Layout.FALLS_FOOT + Vector3(0.0, 14.0, 0.0), "size": 34.0,
		"facing": _bearing(Layout.FALLS_FOOT - Layout.FALLS_TOP), "floor": Layout.SEA_LEVEL, "kind": "thing", "near": 5.0})
	var east_way: Array = Layout.BOARDWALKS["east"]
	var junction: Vector3 = east_way[-1]
	_add(places, "junction", {"target": junction + Vector3(0.0, 0.9, 0.0), "size": 10.0,
		"facing": _bearing((east_way[-2] as Vector3) - junction), "floor": junction.y, "kind": "area"})
	var display: Transform3D = a["sky_display"]
	_add(places, "sky display", {"target": display.origin, "size": 0.0, "facing": _bearing(display.basis.z),
		"floor": NAN, "kind": "far"})
	# The ways: each boardwalk and footpath, seen along itself from toward its start.
	for route: String in Layout.BOARDWALKS:
		_add(places, "%s boardwalk" % _words(route), _way(PackedVector3Array(Layout.BOARDWALKS[route])))
	for route: String in Layout.PATHS:
		var points := PackedVector3Array()
		for point: Vector2 in Layout.PATHS[route]:
			points.append(Vector3(point.x, NAN, point.y))
		_add(places, "%s path" % _words(route), _way(points))
	# What the places are called besides.
	for record: Dictionary in Layout.PLACES:
		var label: String = record.get("building", "")
		var name := building_name(label) if label != "" else ""
		if name == "":
			name = {"lodge": "lodge", "draft-islet": "draft islet", "cliff-landing": "landing"}.get(record["id"], "")
		if places.has(name):
			_alias(places[name], (record["name"] as String).to_lower())
			_alias(places[name], (record["id"] as String).replace("-", " "))
	for name: String in places:
		var entry: Dictionary = places[name]
		for alias: String in ALIASES.get(name, []) + entry.get("also", []):
			_alias(entry, alias)
		entry.erase("also")
		if not entry.has("about"):
			entry["about"] = ABOUT.get(name, _about(name, entry))
	return places

static func _add(places: Dictionary, name: String, entry: Dictionary) -> void:
	var unique := name
	var count := 2
	while places.has(unique):
		unique = "%s %d" % [name, count]
		count += 1
	entry["name"] = unique
	entry.merge({"building": "", "aliases": PackedStringArray()}, false)
	places[unique] = entry

static func _alias(entry: Dictionary, alias: String) -> void:
	var aliases: PackedStringArray = entry["aliases"]
	if alias != entry["name"] and not aliases.has(alias):
		aliases.append(alias)
	entry["aliases"] = aliases

## A building's place name: what people call it, else its label's words.
static func building_name(label: String) -> String:
	return BUILDING_NAMES.get(label, _words(label))

## A model marker as a place: its middle, how much to frame, and which way it faces out.
static func _part(label: String, marker: String, at: Transform3D, frame: Transform3D) -> Dictionary:
	var out := _flat(-at.basis.z)
	var entry := {"floor": at.origin.y, "building": label}
	if "Stair" in marker:
		# A stair's marker is its foot, facing away from the building: its steps rise back from it to the deck.
		entry.merge({"target": at.origin - out * 0.8 + Vector3(0.0, 0.5, 0.0), "size": 6.0, "kind": "stair",
			"foot": at.origin + Vector3(0.0, 0.3, 0.0)})
	elif "Door" in marker or "Entrance" in marker:
		if "Entrance" in marker:
			out = -out  # an entrance's marker faces in
		entry.merge({"target": at.origin + Vector3(0.0, 1.1, 0.0), "size": 4.0, "kind": "door",
			"door": Transform3D(Basis.looking_at(out, Vector3.UP), at.origin)})
	elif "Courtyard" in marker:
		# Between the wings, open to the building's back.
		out = _flat(frame.basis.z)
		entry.merge({"target": at.origin + Vector3(0.0, 1.0, 0.0), "size": 9.0, "kind": "area"})
	elif "Terrace" in marker:
		# It looks out with the building's glass.
		out = _flat(-frame.basis.z)
		entry.merge({"target": at.origin + Vector3(0.0, 0.8, 0.0), "size": 8.0, "kind": "area"})
	else:
		# A thing in a room (a board, screens, a telescope), seen from the room before it.
		entry.merge({"target": at.origin + Vector3(0.0, 1.2, 0.0), "size": 4.0, "kind": "thing"})
	entry["facing"] = _bearing(out)
	return entry

## The door "inside" goes in by (facing out), or null.
static func _door(label: String, home: Dictionary) -> Variant:
	var doors: Dictionary = home["doors"]
	var chosen: String = DOORS.get(label, "")
	if not doors.has(chosen):
		chosen = "Marker_Entrance" if doors.has("Marker_Entrance") else (doors.keys()[0] if not doors.is_empty() else "")
	if chosen == "":
		return null
	var at: Transform3D = doors[chosen]
	var out := _flat(-at.basis.z)
	if "Entrance" in chosen:
		out = -out
	return Transform3D(Basis.looking_at(out, Vector3.UP), at.origin)

## Plot `index` of Layout.PLOTS as a place, whatever stands on it now (a used plot is otherwise its building's place):
## its middle on the ground, framed with room round it, facing its way in (`way`: the paths someone walks to it, then its
## middle, which its camera stands on first), and the building on it (`building`, "" for none: a hit on it is a hit on
## the plot, so the plot is seen from the same spot before and after a building goes up on it).
static func plot(index: int) -> Dictionary:
	var spec: Dictionary = Layout.PLOTS[index]
	var centre: Vector2 = spec["centre"]
	var area: Vector2 = spec["size"]
	var way := _way_in(index)
	var way_in: Vector3 = way[way.size() - 2]
	var used: String = spec.get("used_by", "")
	return {"name": "plot %d" % index, "target": Vector3(centre.x, NAN, centre.y), "size": maxf(area.x, area.y) + 4.0,
		"nearest": maxf(area.x, area.y) * 0.5 + PLOT_ROOM,
		"facing": _bearing(Vector3(way_in.x - centre.x, 0.0, way_in.z - centre.y)), "floor": NAN, "kind": "plot",
		"plot": index, "way": way, "building": used if Layout.BUILDINGS.has(used) else "", "aliases": PackedStringArray(),
		"about": "A clearing kept for a new building (plot %d), staked out." % index}

## The way in to plot `index`: the paths the walk probe takes to it (Layout.PLOT_WAYS), each from its point to its
## point, then the plot's middle (heights NAN: the ground's); without one, the path nearest it.
static func _way_in(index: int) -> PackedVector3Array:
	var centre: Vector2 = Layout.PLOTS[index]["centre"]
	var points: Array[Vector2] = []
	if index < Layout.PLOT_WAYS.size():
		for step: Array in Layout.PLOT_WAYS[index][3]:
			var route: Array = Layout.PATHS[step[0]]
			for point: Vector2 in route.slice(int(step[1]), int(step[2]) + 1 if step.size() > 2 else route.size()):
				if points.is_empty() or points[-1] != point:
					points.append(point)
	if points.is_empty():
		points.append(_nearest_path_point(centre))
	points.append(centre)
	var way := PackedVector3Array()
	for point in points:
		way.append(Vector3(point.x, NAN, point.y))
	return way

## The point on `way` (walking back from its end) `reach` m from `target` as the crow flies, else the way's start.
static func _back_along(way: PackedVector3Array, target: Vector3, reach: float) -> Vector3:
	var length := _length(way)
	var walked := 0.0
	while walked < length:
		var at := _along(way, length - walked)
		if Vector2(at.x - target.x, at.z - target.z).length() >= reach:
			return at
		walked += 0.25
	return way[0]

## A boardwalk or path seen along itself: its middle looked at from toward its start.
static func _way(points: PackedVector3Array) -> Dictionary:
	var length := _length(points)
	var middle := _along(points, length * 0.55)
	var back := _along(points, maxf(length * 0.55 - 4.0, 0.0))
	return {"target": middle + Vector3(0.0, 0.9, 0.0), "size": clampf(length * 0.6, 8.0, 24.0),
		"facing": _bearing(back - middle), "floor": middle.y, "kind": "way", "line": points}

static func _about(name: String, entry: Dictionary) -> String:
	var label: String = entry.get("building", "")
	if label != "" and entry["kind"] != "building":
		var owner := building_name(label)
		return "The %s's %s." % [owner, name.trim_prefix(owner + " ")]
	return "The %s." % name

## The point of the footpaths nearest (x, z): where a plot's way comes in.
static func _nearest_path_point(at: Vector2) -> Vector2:
	var best := at + Vector2(0.0, 1.0)
	var nearest := INF
	for route: String in Layout.PATHS:
		for point: Vector2 in Layout.PATHS[route]:
			if point.distance_to(at) < nearest:
				nearest = point.distance_to(at)
				best = point
	return best

# ---- finding a place in the owner's words ------------------------------------------------------------------------

## The place the words name, or "": an exact name, then an alias, then the best overlap of meaningful words, a phrase
## that is a place's alias ("my house", "the mailman's") standing for that place's name. A part beats its building when
## the words name the part ("the stairs at my house" is the lodge's front stair; "the side stairs at my house" its
## side one).
static func find(words: String) -> String:
	var places := all()
	var tokens := _tokens(words)
	if tokens.is_empty():
		return ""
	var joined := " ".join(tokens)
	if _keys.has(joined):
		return _keys[joined]
	var bare := " ".join(_meaningful(tokens))
	if bare != "" and _bare.has(bare):
		return _bare[bare]
	# The words as a bag of weighted tokens, each alias phrase found in them standing for its place's name.
	var bag := {}
	var first := {}   # token -> where in the words it first came
	var at := 0
	while at < tokens.size():
		var taken := false
		for phrase: Array in _phrases:
			var run: Array = phrase[0]
			if at + run.size() <= tokens.size() and tokens.slice(at, at + run.size()) == PackedStringArray(run):
				var name_tokens := _meaningful(_tokens(phrase[1]))
				if name_tokens.is_empty():
					break
				for token in name_tokens:
					bag[token] = bag.get(token, 0.0) + float(run.size()) / name_tokens.size()
					first.get_or_add(token, at)
				at += run.size()
				taken = true
				break
		if taken:
			continue
		var token := tokens[at]
		if not STOP.has(token):
			bag[token] = bag.get(token, 0.0) + (0.4 if GENERIC.has(token) else 1.0)
			first.get_or_add(token, at)
		at += 1
	# Each place by its best name or alias: the weight of its words the bag holds, less a little for each it lacks;
	# on a tie, the one the words name first, then the first in all().
	var best := ""
	var best_score := 0.0
	var best_at := 1 << 30
	for name: String in places:
		for label: Array in _labels[name]:
			var score := 0.0
			var earliest := 1 << 30
			for token: String in label:
				if bag.has(token):
					score += bag[token]
					earliest = mini(earliest, first[token])
				else:
					score -= 0.4
			if earliest == 1 << 30:
				continue
			if score > best_score + 0.001 or (absf(score - best_score) <= 0.001 and earliest < best_at):
				best = name
				best_score = score
				best_at = earliest
	return _room_named(best, tokens)

## A building's room when the words name the room too: "the office at the owner's house" is the lodge's office, not the
## lodge, nor its home wing.
static func _room_named(best: String, tokens: PackedStringArray) -> String:
	var place: Dictionary = all().get(best, {})
	if not place.get("kind", "") in ["building", "part"]:
		return best
	for room: String in ROOMS:
		var building: String = ROOMS[room][0]
		if building != place.get("building", ""):
			continue
		var own := _meaningful(_tokens(room.trim_prefix(building_name(building) + " ")))
		if not own.is_empty() and Array(own).all(func(token: String) -> bool: return tokens.has(token)):
			return room
	return best

## The words in their plain form: lower case, possessives and hyphens gone, synonyms and plurals made one.
static func _tokens(text: String, singular := true) -> PackedStringArray:
	var plain := text.to_lower().replace("’", "'").replace("`", "'").replace("-", " ")
	var cleaned := ""
	for character in plain:
		cleaned += character if (character >= "a" and character <= "z") or (character >= "0" and character <= "9") or character == "'" else " "
	var raw := PackedStringArray()
	for word in cleaned.split(" ", false):
		if word.ends_with("'s"):
			word = word.left(-2)
		word = word.replace("'", "")
		if word != "":
			raw.append(word)
	var result := PackedStringArray()
	var index := 0
	while index < raw.size():
		var word := raw[index]
		if index + 1 < raw.size() and COMPOUNDS.has([word, raw[index + 1]]):
			word += raw[index + 1]
			index += 1
		word = SYNONYMS.get(word, word)
		if singular and not _vocabulary.has(word) and word.ends_with("s") and _vocabulary.has(word.left(-1)):
			word = word.left(-1)
		result.append(word)
		index += 1
	return result

static func _meaningful(tokens: PackedStringArray) -> PackedStringArray:
	var result := PackedStringArray()
	for token in tokens:
		if not STOP.has(token):
			result.append(token)
	return result

static func _index() -> void:
	_vocabulary = {}
	for name: String in _all:
		for label: String in [name] + Array(_all[name]["aliases"]):
			for token in _tokens(label, false):
				_vocabulary[token] = true
	_keys = {}
	_bare = {}
	_phrases = []
	_labels = {}
	for name: String in _all:
		_labels[name] = []
		var own := _meaningful(_tokens(name))
		for label: String in [name] + Array(_all[name]["aliases"]):
			var tokens := _tokens(label)
			var joined := " ".join(tokens)
			if not _keys.has(joined):
				_keys[joined] = name
			var meaningful := _meaningful(tokens)
			var short := label != name and Array(meaningful).all(func(token: String) -> bool: return own.has(token))
			if not meaningful.is_empty():
				if not _bare.has(" ".join(meaningful)):
					_bare[" ".join(meaningful)] = name
				if not short:
					(_labels[name] as Array).append(Array(meaningful))
			# An alias is a phrase that stands for its place inside other words ("the stairs at my house") unless it is only
			# its name cut short ("front door", "deck"), which would take the words from another place's.
			if label != name and meaningful.size() > 0 and not short:
				_phrases.append([Array(tokens), name])
	_phrases.sort_custom(func(x: Array, y: Array) -> bool: return (x[0] as Array).size() > (y[0] as Array).size())

## A camera spec's parts: "words|side|metres" (as the Agora server sends it) or "words from side 6m" (by hand).
static func parse(spec: String) -> Dictionary:
	var words := spec.strip_edges().trim_prefix("place:")
	var side := ""
	var metres := 0.0
	if "|" in words:
		var parts := words.split("|")
		words = parts[0]
		side = parts[1] if parts.size() > 1 else ""
		metres = float(parts[2]) if parts.size() > 2 and parts[2].is_valid_float() else 0.0
	else:
		var tail := RegEx.create_from_string("(?i)^(.*?)(?:\\s+from\\s+([a-z]+))?(?:\\s+(\\d+(?:\\.\\d+)?)\\s*m)?\\s*$")
		var found := tail.search(words)
		if found:
			words = found.get_string(1)
			side = found.get_string(2)
			metres = float(found.get_string(3)) if found.get_string(3) != "" else 0.0
	side = side.strip_edges().to_lower()
	return {"words": words.strip_edges(), "side": side if SIDES.has(side) else "", "metres": metres}

# ---- a camera on a place ---------------------------------------------------------------------------------------------

## The judged view that photographs the place `name` from `side`, or "" (its camera is camera()'s): a room's own (its
## other side's for "back"), a building's main room for "inside", or a building in the wood's front when nothing is asked.
static func view_of(name: String, side := "", metres := 0.0) -> String:
	if ROOMS.has(name):
		var room: Array = ROOMS[name]
		return room[2] if side.to_lower() == "back" and room[2] != "" else room[1]
	var place: Dictionary = all().get(name, {})
	if place.get("kind", "") != "building":
		return ""
	if side.to_lower() == "inside":
		return INSIDE_VIEWS.get(place["building"], "")
	if side == "" and metres <= 0.0:
		return OUTSIDE_VIEWS.get(place["building"], "")
	return ""

## A camera on the place `name` (see the header), in the world `environment` holds; {} for no such place.
static func camera(name: String, side := "", metres := 0.0, environment: Node3D = null, exclude: Array[RID] = []) -> Dictionary:
	var place: Dictionary = all().get(name, {})
	if place.is_empty() or environment == null or not environment.is_inside_tree():
		return {}
	side = side.to_lower() if SIDES.has(side.to_lower()) else ""
	var judged := view_of(name, side, metres)
	if judged != "":
		# A room, or a building from inside: its judged view (loaded only here; the tools' views aren't the game's).
		var seen: Dictionary = load("res://tools/nordic_views.gd").resolve(judged, environment, exclude)
		if not seen.is_empty():
			var at: Transform3D = seen["transform"]
			return {"transform": at, "fov": seen["fov"], "place": name, "side": side, "view": judged, "metres": 0.0,
				"floor": seen.get("floor", true), "clear": true, "blocked": 0, "haze": true, "ortho": 0.0}
	if place["kind"] == "building" and place.has("plot") and side == "" and metres <= 0.0:
		# A building on a plot with no judged front (the Mason's): from its plot's way in, where the plot was seen
		# from before it went up, the one line in through the trees round a plot.
		var seen := camera_on(plot(place["plot"]), "", 0.0, environment, exclude)
		seen["place"] = name
		return seen
	return camera_on(place, side, metres, environment, exclude)

## A camera on plot `index` (plot()), whatever stands on it now: the same spot before and after a building goes up on
## it (tools/nordic_views.gd's plot views). {} when the world isn't there.
static func plot_camera(index: int, environment: Node3D, exclude: Array[RID] = []) -> Dictionary:
	if index < 0 or index >= Layout.PLOTS.size() or environment == null or not environment.is_inside_tree():
		return {}
	return camera_on(plot(index), "", 0.0, environment, exclude)

## A camera on `place`, a dictionary shaped like all()'s (see camera(), which looks it up by name first).
static func camera_on(place: Dictionary, side: String, metres: float, environment: Node3D, exclude: Array[RID] = []) -> Dictionary:
	var name: String = place.get("name", "")
	var sight := _Sight.new(environment, exclude)
	var target: Vector3 = place["target"]
	var floor_y: float = place["floor"]
	if is_nan(target.y):
		# A plot's ground under whatever stands on it (its building's floor or roof would move the camera after it).
		var ground := sight.floor_at(target.x, target.z, NAN, 0.0) if place["kind"] != "plot" \
			else sight.ground_at(target.x, target.z, sight.holder(place))
		floor_y = ground if not is_nan(ground) else 0.0
		target.y = floor_y + (PLOT_HEIGHT if place["kind"] == "plot" else 1.0)
	if place["kind"] == "far":
		# Seen from the arrival on the lodge's deck, where it reads square-on.
		var arrival: Vector2 = Layout.PLACES[0]["arrival"]
		var deck := sight.floor_at(arrival.x, arrival.y, NAN, 0.0)
		var eye := Vector3(arrival.x, (deck if not is_nan(deck) else Layout.LODGE_FLOOR) + EYE, arrival.y)
		return _result(name, side, eye, target, FOV, not is_nan(deck), true, 0)
	var size: float = place["size"]
	var framed := size * 0.5 / tan(deg_to_rad(FOV * 0.5)) * 1.1 + (CONTEXT if place["kind"] == "building" else 0.0)
	var distance := metres if metres > 0.0 else clampf(framed, NEAREST, FARTHEST)
	sight.prepare(place, target, distance)
	if place["kind"] == "plot":
		sight.foot = floor_y
	var front := Layout.front(place["facing"])
	if side == "inside":
		var inside := _inside(name, place, sight)
		if not inside.is_empty():
			return inside
		side = ""
	var base := front
	if side == "" and place["kind"] == "building":
		# A building is seen from three-quarters, down its glass front, as an architectural photographer would.
		base = front.rotated(Vector3.UP, deg_to_rad(THREE_QUARTER))
	match side:
		"north", "south", "east", "west":
			base = Layout.front(BEARINGS[side])
		"back":
			base = -front
		"left":
			base = front.cross(Vector3.UP).normalized()
		"right":
			base = (-front).cross(Vector3.UP).normalized()
		"above":
			base = front.rotated(Vector3.UP, deg_to_rad(THREE_QUARTER))
			distance *= ABOVE_REACH
	if place.has("foot") and side != "above" and base.dot(front) < -0.3:
		# From the stair's upper floor its steps drop out of sight: stand near its head and look down to its foot.
		target = place["foot"]
		distance = minf(distance, STAIR_HEAD)
	var flat_target := Vector3(target.x, 0.0, target.z)
	var spots: Array[Vector3] = []
	var reaches: Array[float] = []
	var shares: Array = CLOSER.slice(0, 1) + (FARTHER if place["kind"] == "building" and metres <= 0.0 and side != "above"
		else []) + CLOSER.slice(1)
	# A plot is seen from far enough off for a building on it to be seen whole (unless a distance is asked).
	var least: float = place.get("nearest", 0.0) if metres <= 0.0 else 0.0
	for share: float in shares:
		var reach := clampf(distance * share, 1.5, maxf(distance, FARTHEST))
		if not reaches.has(reach) and (reach >= least or reaches.is_empty()):
			reaches.append(reach)
	if side in ["", "front"] and place.has("line"):
		# A way is seen from on it, toward its start.
		var line: PackedVector3Array = place["line"]
		var middle := _length(line) * 0.55
		for reach in reaches:
			if middle - reach > 0.5:
				var on := _along(line, middle - reach)
				spots.append(Vector3(on.x, 0.0, on.z))
	var way_from := spots.size()
	if side in ["", "front"] and place.has("way"):
		# A plot is seen from its way in first, as someone arriving would: the path is the one open line through the
		# trees round it. From as far off as frames it to as near as still leaves room, a metre at a time.
		var reach := distance
		var nearest := maxf(least, reaches[reaches.size() - 1])
		while true:
			var on := _back_along(place["way"], target, reach)
			spots.append(Vector3(on.x, 0.0, on.z))
			if reach <= nearest:
				break
			reach = maxf(reach - 1.0, nearest)
	var way_to := spots.size()
	var way_best := {}
	# A building is seen from its front's side at any distance before from round its back (its glass faces its front).
	var building: bool = place["kind"] == "building" and side != "above"
	# (A turn is from the three-quarter view, THREE_QUARTER off the front.)
	var lean := THREE_QUARTER if building and side == "" else 0.0
	var wide := FRONT_SIDE if building and side == "" else 360.0
	var front_spots := -1
	for pass_turns: Array in [TURNS.filter(func(t: float) -> bool: return absf(t + lean) <= wide),
			TURNS.filter(func(t: float) -> bool: return absf(t + lean) > wide)]:
		for reach in reaches:
			for turn: float in pass_turns:
				spots.append(flat_target + base.rotated(Vector3.UP, deg_to_rad(turn)) * reach)
		if front_spots < 0:
			front_spots = spots.size()
	var best := {}
	var best_cost := INF
	var snapped := {}
	var plot_kind: bool = place["kind"] == "plot"
	for index in spots.size():
		# The best of the front's side, if nothing blocks the place, before any spot round its back.
		if index == front_spots and best_cost <= 2 and not best.is_empty() and building:
			return best
		# Off the way in only when nowhere on it sees the plot.
		if index == way_to and not way_best.is_empty():
			return way_best
		var spot := spots[index]
		var eye: Vector3
		var stood := true
		if side == "above":
			var away := Vector3(spot.x - target.x, 0.0, spot.z - target.z)
			var reach := away.length()
			eye = target + away.normalized() * reach * cos(deg_to_rad(ABOVE_PITCH)) + Vector3.UP * reach * sin(deg_to_rad(ABOVE_PITCH))
			if sight.solid(eye):
				continue
		else:
			var reach := Vector2(spot.x - target.x, spot.z - target.z).length()
			var band := maxf(2.5, reach * 0.35)
			var found := sight.floor_at(spot.x, spot.z, floor_y, band)
			if is_nan(found):
				# Nothing to stand on here (the sea beside a boardwalk, a wall): the nearest walkable floor, if near.
				var nearest := sight.nearest_floor(spot, floor_y)
				if not nearest.is_finite() or Vector2(nearest.x - target.x, nearest.z - target.z).length() < maxf(1.5, reach * KEEP):
					continue
				var key := Vector2i(roundi(nearest.x * 2.0), roundi(nearest.z * 2.0))
				if snapped.has(key):
					continue
				snapped[key] = true
				spot = Vector3(nearest.x, 0.0, nearest.z)
				found = sight.floor_at(spot.x, spot.z, floor_y, band)
				if is_nan(found):
					continue
			eye = Vector3(spot.x, found + EYE, spot.z)
			if not sight.room(eye, found) or ((building or plot_kind) and _on_a_deck(eye)):
				continue
		var blocked: Array = sight.blocked(eye, target)
		var cramped := sight.cramped(eye, target) if building else 0
		var cost := (3 if blocked[0] else 0) + int(blocked[1]) + cramped
		if index >= way_from and index < way_to and not blocked[0]:
			# On the way in, a sight of the whole plot first (a crest of the path hides its ground from farther off),
			# else the farthest that sees its middle.
			if int(blocked[1]) == 0:
				return _result(name, side, eye, target, FOV, stood, true, cost)
			if int(blocked[1]) <= 1 and way_best.is_empty():
				way_best = _result(name, side, eye, target, FOV, stood, true, cost)
			continue
		if not blocked[0] and int(blocked[1]) <= 1 and cramped == 0:
			return _result(name, side, eye, target, FOV, stood, true, cost)
		if cost < best_cost:
			best_cost = cost
			best = _result(name, side, eye, target, FOV, stood, false, cost)
	if not way_best.is_empty():
		return way_best
	if not best.is_empty():
		return best
	# Nowhere to stand: the first spot at the place's own height, and the camera says so.
	var first := spots[spots.size() - TURNS.size() * reaches.size()] if side != "above" else spots[0]
	return _result(name, side, Vector3(first.x, floor_y + EYE, first.z), target, FOV, false, false, 5)

static func _result(name: String, side: String, eye: Vector3, target: Vector3, fov: float, stood: bool, clear: bool,
		blocked: int) -> Dictionary:
	var up := Vector3.UP if absf((target - eye).normalized().y) < 0.99 else Vector3.FORWARD
	return {"transform": Transform3D(Basis.looking_at(target - eye, up), eye), "fov": fov, "place": name, "side": side,
		"metres": snappedf(Vector2(target.x - eye.x, target.z - eye.z).length(), 0.1), "floor": stood, "clear": clear,
		"blocked": blocked, "haze": true, "ortho": 0.0}

## Whether `point` stands on a building's deck or terrace (MODEL_FLOORS): under its roof, or at its glass.
static func _on_a_deck(point: Vector3) -> bool:
	var homes: Dictionary = Layout.anchors()["homes"]
	for label: String in homes:
		for deck: Dictionary in homes[label]["decks"]:
			var local: Vector3 = (deck["transform"] as Transform3D).affine_inverse() * point
			var area: Vector2 = deck["size"]
			if absf(local.x) <= area.x * 0.5 + 0.5 and absf(local.z) <= area.y * 0.5 + 0.5 and absf(local.y) < 4.0:
				return true
	return false

## Just inside the place's building's door, looking in to where its resident stands (else across the room); {} when
## it has no door.
static func _inside(name: String, place: Dictionary, sight: _Sight) -> Dictionary:
	var label: String = place.get("building", "")
	if label == "":
		return {}
	var building: Dictionary = all().get(building_name(label), {})
	var door: Variant = place.get("door", building.get("door"))
	if door == null:
		return {}
	var at: Transform3D = door
	var into := at.basis.z  # the door's frame looks out (-Z)
	var spot := at.origin + into * IN_FROM_DOOR
	var found := sight.floor_at(spot.x, spot.z, at.origin.y, 1.0)
	var eye := Vector3(spot.x, (found if not is_nan(found) else at.origin.y) + EYE, spot.z)
	var extent: Vector3 = building.get("extent", Vector3(8.0, 4.0, 8.0))
	var look_at := at.origin + into * clampf(minf(extent.x, extent.z) * 0.6, 3.0, 8.0) + Vector3(0.0, 1.3, 0.0)
	for record: Dictionary in Layout.PLACES:
		if record.get("building", "") == label and Layout.STANDS.has(record["id"]):
			var stand: Vector3 = Layout.home_spot(label, Layout.STANDS[record["id"]])[0]
			look_at = Vector3(stand.x, at.origin.y + 1.3, stand.z)
	if place["kind"] != "building" and place["kind"] != "door":
		look_at = place["target"]
	return _result(name, "inside", eye, look_at, INSIDE_FOV, not is_nan(found), true, 0)

# ---- what the camera can stand on and see ------------------------------------------------------------------------

## The world's colliders, its navigation mesh and its trees' crowns, as one camera's search sees them.
class _Sight:
	const SEE_THROUGH := ["*Guard*", "*Rail*", "RoofLid", "Player"]
	var space: PhysicsDirectSpaceState3D
	var environment: Node3D
	var exclude: Array[RID] = []
	var unseen: Array[RID] = []
	var map: RID
	var walkable := false
	var grants: Node
	var own: Node
	var trees: Array = []   # [x, z, crown radius, crown's foot y, top y, trunk radius, foot y]
	var people: Array = []  # [x, z, radius, feet y, head y]
	var size := 4.0
	var near := 1.0
	var past_people := false
	var trunks := false  # a plot's: a trunk standing in the middle of the picture blocks it (the plots are in the wood)
	var foot := NAN  # a plot's ground: the lowest of the lines to it goes to its ground, not just under its middle
	var sphere := SphereShape3D.new()

	func _init(world: Node3D, excluded: Array[RID]) -> void:
		environment = world
		space = world.get_world_3d().direct_space_state
		exclude = excluded.duplicate()
		unseen = excluded.duplicate()
		for pattern: String in SEE_THROUGH:
			for body in world.get_tree().root.find_children(pattern, "CollisionObject3D", true, false):
				unseen.append((body as CollisionObject3D).get_rid())
		map = world.get_world_3d().navigation_map
		walkable = NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map,
				Vector3(Layout.PLACES[0]["arrival"].x, Layout.LODGE_FLOOR, Layout.PLACES[0]["arrival"].y)) != Vector3.ZERO
		grants = world.get_node_or_null("Grants")
		if grants == null and world.get_parent() != null:
			grants = world.get_parent().get_node_or_null("Grants")
		sphere.radius = 0.25

	## The place's own building (a hit on it is a hit on the place), its size, and the trees round it.
	func prepare(place: Dictionary, target: Vector3, distance: float) -> void:
		size = float(place["size"])
		match String(place["kind"]):
			"building":
				var extent: Vector3 = place.get("extent", Vector3.ONE * size)
				near = clampf(minf(extent.x, extent.z) * 0.5, 1.0, 6.0)
				own = holder(place)
			"plot":
				near = clampf(size * 0.3, 1.0, 5.0)
				own = holder(place)
				past_people = true
				trunks = true
			"door", "thing":
				near = 1.0
			"stair":
				near = 1.5
			_:
				near = clampf(size * 0.3, 1.0, 5.0)
		near = float(place.get("near", near))
		# The people about (residents at their stands): no colliders, so cylinders of their own.
		for body in environment.get_tree().get_nodes_in_group("nordic_bodies"):
			if body is Node3D and (body as Node3D).is_visible_in_tree():
				var at := (body as Node3D).global_position
				if Vector2(at.x - target.x, at.z - target.z).length() < distance + 6.0:
					people.append([at.x, at.z, 0.35, at.y, at.y + 1.85])
		var flora := environment.get_node_or_null("Flora")
		if flora == null or not flora.has_meta("instances"):
			return
		var reach := distance + 12.0
		var placed: Dictionary = flora.get_meta("instances")
		for variant: String in placed:
			if not Flora.TREES.has(variant):
				continue
			var spec: Dictionary = Flora.TREES[variant]
			var data: PackedFloat32Array = placed[variant]
			for index in range(0, data.size() - 15, 16):
				var x := data[index + 3]
				var z := data[index + 11]
				if Vector2(x - target.x, z - target.z).length() > reach:
					continue
				var scale := Vector3(data[index + 1], data[index + 5], data[index + 9]).length()
				var height := float(spec["height"]) * scale
				var low := 0.15 if variant.begins_with("spruce") else 0.4
				trees.append([x, z, float(spec["crown"]) * scale * 0.8, data[index + 7] + height * low, data[index + 7] + height,
					float(spec["trunk"]) * scale, data[index + 7]])

	## The place's building in the scene (a plot's, the one on it), or null.
	func holder(place: Dictionary) -> Node:
		var label := String(place.get("building", ""))
		return environment.get_node_or_null("Buildings/" + label.to_pascal_case()) if label != "" else null

	## The ground's height under (x, z) beneath `skip` (a building, whose colliders the ray passes through), or NAN: the
	## first level collider down over the sea, walkable or not (the ground under a building is off the navigation mesh).
	func ground_at(x: float, z: float, skip: Node) -> float:
		var through := exclude.duplicate()
		if skip != null:
			for body in skip.find_children("*", "CollisionObject3D", true, false):
				through.append((body as CollisionObject3D).get_rid())
		var from := Vector3(x, 80.0, z)
		for attempt in 8:
			var query := PhysicsRayQueryParameters3D.create(from, Vector3(x, -2.0, z))
			query.exclude = through
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				return NAN
			var at: Vector3 = hit["position"]
			if (hit["normal"] as Vector3).y >= FLOOR_NORMAL and at.y > Layout.SEA_LEVEL + SEA_CLEAR:
				return at.y
			from = at - Vector3(0.0, 0.05, 0.0)
		return NAN

	## The walkable floor's height under (x, z) within `band` of `level` (any height when `level` is NAN), or NAN: the
	## first collider down that is level enough, over the sea, and on the navigation mesh (or a grant piece's deck).
	func floor_at(x: float, z: float, level: float, band: float) -> float:
		var top := 80.0 if is_nan(level) else level + band + 3.0
		var bottom := -2.0 if is_nan(level) else level - band - 0.5
		var from := Vector3(x, top, z)
		for attempt in 8:
			var query := PhysicsRayQueryParameters3D.create(from, Vector3(x, bottom, z))
			query.exclude = exclude
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				return NAN
			var at: Vector3 = hit["position"]
			if (hit["normal"] as Vector3).y >= FLOOR_NORMAL and at.y > Layout.SEA_LEVEL + SEA_CLEAR and _walkable(at, hit["collider"]):
				return at.y
			from = at - Vector3(0.0, 0.05, 0.0)
		return NAN

	func _walkable(at: Vector3, collider: Object) -> bool:
		if grants != null and collider is Node and grants.is_ancestor_of(collider):
			return true
		if not walkable:
			return true
		var closest := NavigationServer3D.map_get_closest_point(map, at)
		return Vector2(closest.x - at.x, closest.z - at.z).length() < 0.7 and absf(closest.y - at.y) < 0.7

	## The walkable floor nearest `spot` (by the navigation mesh, at the height `level`), if within SNAP; else INF.
	func nearest_floor(spot: Vector3, level: float) -> Vector3:
		if not walkable:
			return Vector3.INF
		var closest := NavigationServer3D.map_get_closest_point(map, Vector3(spot.x, level if not is_nan(level) else 4.0, spot.z))
		if Vector2(closest.x - spot.x, closest.z - spot.z).length() > SNAP:
			return Vector3.INF
		return closest

	## Whether someone fits at `eye` standing on `floor_y`: nothing overhead below the eye, nothing round the eye.
	func room(eye: Vector3, floor_y: float) -> bool:
		var query := PhysicsRayQueryParameters3D.create(Vector3(eye.x, floor_y + 0.3, eye.z), eye + Vector3(0.0, 0.3, 0.0))
		query.exclude = exclude
		if not space.intersect_ray(query).is_empty() or solid(eye):
			return false
		for person: Array in people:
			if Vector2(float(person[0]) - eye.x, float(person[1]) - eye.z).length() < 0.8:
				return false
		return true

	## Whether `point` is inside or against something.
	func solid(point: Vector3) -> bool:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = sphere
		query.transform = Transform3D(Basis.IDENTITY, point)
		query.exclude = unseen
		return not space.intersect_shape(query, 1).is_empty()

	## How many of three short lines from the eye (to either side of the view, and up over it) hit something within
	## CRAMPED m: a wall or a roof that would fill the picture's edge.
	func cramped(eye: Vector3, target: Vector3) -> int:
		var ahead := Vector3(target.x - eye.x, 0.0, target.z - eye.z).normalized()
		var hits := 0
		for way: Vector3 in [ahead.rotated(Vector3.UP, deg_to_rad(SIDE_TURN)), ahead.rotated(Vector3.UP, deg_to_rad(-SIDE_TURN)),
				(ahead + Vector3.UP).normalized() * 1.6]:
			var query := PhysicsRayQueryParameters3D.create(eye, eye + way * CRAMPED)
			query.exclude = unseen
			if not space.intersect_ray(query).is_empty():
				hits += 1
		return hits

	## [whether the line to the place's middle is blocked, how many of the four lines to its edges are].
	func blocked(eye: Vector3, target: Vector3) -> Array:
		var ahead := (target - eye).normalized()
		var across := ahead.cross(Vector3.UP).normalized()
		var spread := clampf(size * 0.3, 0.3, 6.0)
		var lift := clampf(size * 0.15, 0.2, 1.5)
		var edges := 0
		var low := target - Vector3.UP * lift * 0.6 if is_nan(foot) else Vector3(target.x, foot + 0.3, target.z)
		for point: Vector3 in [target + across * spread, target - across * spread, target + Vector3.UP * lift, low]:
			if _line_blocked(eye, point):
				edges += 1
		return [_line_blocked(eye, target) or (trunks and trunk(eye, target)), edges]

	## Whether a tree's trunk (under its crown, which _line_blocked tests) stands in the middle of the picture from
	## `eye` to `target`, near enough to read as a post through it: within TRUNK_SPREAD degrees of the middle and wider
	## than TRUNK_WIDTH degrees.
	func trunk(eye: Vector3, target: Vector3) -> bool:
		var flat := Vector2(target.x - eye.x, target.z - eye.z)
		var length := flat.length()
		if length < 0.01:
			return false
		var ahead := flat / length
		for tree: Array in trees:
			var to := Vector2(float(tree[0]) - eye.x, float(tree[1]) - eye.z)
			var along := to.dot(ahead)
			if along < 0.3 or along > length - near:
				continue
			var half := rad_to_deg(atan2(float(tree[5]), along))
			var off := rad_to_deg(atan2(absf(to.cross(ahead)), along))
			var y := lerpf(eye.y, target.y, along / length)
			if half * 2.0 > TRUNK_WIDTH and off - half < TRUNK_SPREAD and y > float(tree[6]) and y < float(tree[3]):
				return true
		return false

	func _line_blocked(eye: Vector3, point: Vector3) -> bool:
		var query := PhysicsRayQueryParameters3D.create(eye, point)
		query.exclude = unseen
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			var at: Vector3 = hit["position"]
			var on_place := own != null and hit["collider"] is Node and own.is_ancestor_of(hit["collider"])
			if at.distance_to(point) > near and not on_place:
				return true
		# The trees' crowns and the people (no colliders): a cylinder each. Not the people for a plot, which is seen from
		# the same spot whoever walks by (before and after a building goes up on it).
		var flat := Vector2(point.x - eye.x, point.z - eye.z)
		var length := flat.length()
		if length < 0.01:
			return false
		for tree: Array in trees + (people if not past_people else []):
			var to := Vector2(float(tree[0]) - eye.x, float(tree[1]) - eye.z)
			var t := clampf(to.dot(flat) / (length * length), 0.0, 1.0)
			if t < 0.02 or (1.0 - t) * length < near:
				continue
			if (flat * t - to).length() > float(tree[2]):
				continue
			var y := lerpf(eye.y, point.y, t)
			if y >= float(tree[3]) and y <= float(tree[4]):
				return true
		return false

# ---- small helpers ------------------------------------------------------------------------------------------------

## A label or marker's words: "builders_hall" and "ModelPlinth" are "builders hall" and "model plinth".
static func _words(label: String) -> String:
	var spaced := ""
	for index in label.length():
		var character := label[index]
		if index > 0 and character != character.to_lower() and label[index - 1] != "_":
			spaced += " "
		spaced += character
	return " ".join(spaced.replace("_", " ").to_lower().split(" ", false))

## A flat direction's bearing (degrees: 0 north, 90 east), 0 to 360.
static func _bearing(direction: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(direction.x, -direction.z)), 360.0)

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z).normalized()

static func _length(points: PackedVector3Array) -> float:
	var total := 0.0
	for index in range(1, points.size()):
		total += Vector2(points[index].x - points[index - 1].x, points[index].z - points[index - 1].z).length()
	return total

## The point `distance` metres along a polyline (by its flat length; its height interpolated, NAN where unknown).
static func _along(points: PackedVector3Array, distance: float) -> Vector3:
	for index in range(1, points.size()):
		var a := points[index - 1]
		var b := points[index]
		var leg := Vector2(b.x - a.x, b.z - a.z).length()
		if distance <= leg or index == points.size() - 1:
			var t := clampf(distance / maxf(leg, 0.001), 0.0, 1.0)
			return Vector3(lerpf(a.x, b.x, t), lerpf(a.y, b.y, t), lerpf(a.z, b.z, t))
		distance -= leg
	return points[0]
