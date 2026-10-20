extends RefCounted
## The Nordic world's plan: where every island, place, boardwalk, plot and stair is, in one script, after
## docs/reference/nordic/round2/01_site_plan.jpg under the owner's rules (that folder's README). Everything that is
## built (the terrain, the boardwalks, the buildings, the walk probe's legs, the viewpoints) reads it from here, and
## other work places things by its anchors (`anchors()`, below: each home's decks, doors and stair feet, the jetty,
## each plot) rather than by numbers of its own.
##
## Coordinates: metres, +Y up, north is -Z and east +X. The sea's surface is y = 0. The fjord's
## cliff and its waterfall are west (its foot at x about -97), the skerries and open sea east; the lodge, where you
## arrive, stands on the east shore of the main island in between. The world is about 140 m from the cliff's foot to
## the Mailman's jetty, compact on purpose (an earlier, wider plan felt too far apart): no walk between
## neighbouring places takes more than about 15 s at the player's walking pace (5 m/s), the climb to the cliff house
## aside.

const SEA_LEVEL := 0.0
## A boardwalk's deck over open water: high enough for its posts to show, low enough to read as calm water.
const DECK := 1.6
## The width of W2's boardwalk pieces (assets/nordic/buildings/README.md): two people side by side, the player and a
## contractor. The footpaths on land are graded as wide.
const DECK_WIDTH := 2.6
## W2's boardwalk landing (the square piece at every turn and junction): its side.
const LANDING_PIECE := 4.4
const PATH_WIDTH := DECK_WIDTH

# ---- the land ---------------------------------------------------------------------------------------------------

## The islands are glacial skerries: granite the ice scoured as it moved from the north-west to the south-east (ICE, a
## bearing in degrees), so each is long along that way, smooth and gently rising on its north-west (stoss) side,
## blunt and broken off steep on its south-east (lee) side, where the ice plucked blocks out along the joints
## (terrain.gd's _whaleback). An island is one or more such humps, joined where they meet, which gives it coves,
## saddles and crowns: [x, z of its crest, half its length along the ice's way, half its width across it, its crest's
## height over the sea, and optionally its own turn off ICE in degrees]. `rough` scales its rock detail and `pluck`
## how broken its lee shore is. The main island is the largest landmass by far, long from north to south beside the
## fjord: the lodge on a low shelf by its east shore, looking out over the skerries, its crown to the north-west, the
## future plots north and south of the lodge in the wood; Builder's island is rock and pines round the hall, its
## crest behind it; the others carry one place each, or nothing, down to reefs that barely break the water (a crest
## at or under the surface).
const ICE := 135.0
const ISLANDS := [
	{"id": "main", "rough": 1.0, "pluck": 1.0, "seed": 11, "humps": [
		# The north crown, and the hump with the first plot east of it.
		[-38.0, -45.0, 16.0, 11.0, 8.5, -8.0], [-18.5, -40.5, 14.0, 10.0, 4.6, 6.0], [-30.0, -56.0, 9.0, 5.5, 3.8],
		# The island's crown north-west of the lodge, the lodge's shelf, and the east shore along the north path.
		[-41.0, -20.0, 18.0, 11.5, 10.0, -12.0], [-27.0, -5.0, 20.0, 15.0, 5.0, 4.0], [-14.0, -15.5, 12.0, 7.0, 4.2, -6.0],
		[-12.5, 1.5, 8.5, 7.0, 3.6, 10.0], [-46.0, 1.0, 8.0, 5.0, 4.0, 15.0],
		# South of the lodge: the third plot's hump (its west shore just off the Hall view's spot, (-45, 14)), the
		# fourth's, and their shores.
		[-35.5, 19.5, 11.0, 8.0, 5.5, 8.0], [-23.5, 29.0, 17.0, 12.0, 5.6, -4.0], [-11.0, 19.5, 9.0, 6.0, 3.4, 12.0],
		[-39.0, 35.0, 10.0, 6.0, 4.0], [-28.0, 45.0, 8.0, 5.0, 3.0, 15.0],
		# Between them, so it is one island with coves rather than a chain.
		[-30.0, -27.0, 11.0, 8.0, 6.0, 20.0], [-25.0, 12.0, 11.0, 8.0, 4.4], [-6.0, -30.0, 8.0, 4.0, 3.0, 25.0],
		[-18.0, -27.0, 9.0, 5.5, 3.6, 25.0]]},
	{"id": "hall", "rough": 0.9, "pluck": 0.8, "seed": 23, "humps": [
		# Under the hall (levelled for it), the crest behind its south half, and its south end; the falls' pool and the
		# landing's channel stay open water to the west and north.
		[-71.0, 18.5, 18.0, 11.0, 4.4, 15.0], [-77.5, 26.0, 11.0, 6.5, 6.8, 5.0], [-65.5, 32.0, 9.0, 6.5, 4.6, -5.0],
		[-81.5, 13.5, 5.0, 3.5, 4.2, 30.0], [-84.0, 33.0, 7.0, 4.0, 3.6], [-60.0, 38.0, 7.0, 4.0, 3.0, 20.0],
		# A low shelf of rock before its south end, where the boardwalk comes in to its steps (you arrive there).
		[-60.5, 20.5, 7.0, 4.5, 2.2, 15.0]]},
	{"id": "junction", "rough": 0.8, "seed": 31, "humps": [[5.5, 1.0, 9.0, 4.2, 2.6, 5.0], [-1.0, -5.0, 4.0, 2.0, 1.2]]},
	{"id": "stepping", "rough": 0.8, "seed": 37, "humps": [[9.5, -15.0, 6.0, 4.0, 2.7, -25.0]]},
	{"id": "post", "rough": 0.9, "seed": 41, "humps": [[14.0, -39.0, 15.0, 8.5, 4.6, 10.0], [22.5, -32.0, 7.0, 5.0, 3.2], [8.0, -47.0, 6.0, 3.0, 2.4]]},
	{"id": "draft", "rough": 0.9, "seed": 43, "humps": [[29.0, 14.0, 13.0, 8.0, 3.4, -5.0], [38.0, 24.0, 5.0, 2.5, 1.6]]},
	# Bare skerries: the read-only glass room's islet (nothing is built there until a read-only agent exists, the
	# owner's rule), and rocks that make the archipelago, big and small.
	{"id": "readonly", "rough": 1.3, "pluck": 1.2, "seed": 47, "humps": [[24.5, -7.5, 7.0, 5.0, 2.8, 30.0], [21.0, -11.0, 3.5, 2.2, 1.6, 10.0]]},
	{"id": "south", "rough": 0.9, "seed": 53, "humps": [[6.0, 41.0, 13.0, 8.0, 4.0, -20.0], [16.0, 49.0, 5.0, 2.5, 1.5, 15.0]]},
	{"id": "north", "rough": 0.9, "seed": 59, "humps": [[2.0, -61.0, 12.0, 7.5, 4.2, 20.0], [-6.0, -66.0, 5.0, 3.0, 1.8]]},
	{"id": "northwest", "rough": 0.8, "seed": 61, "humps": [[-67.0, -41.0, 11.0, 5.5, 3.2, 8.0]]},
	{"id": "far_east", "rough": 0.8, "seed": 67, "humps": [[52.0, -4.0, 6.0, 4.5, 2.2, -30.0]]},
	{"id": "far_northeast", "rough": 0.9, "seed": 71, "humps": [[46.0, -53.0, 15.0, 8.5, 4.2], [57.0, -44.0, 5.0, 2.5, 1.4]]},
	{"id": "southeast", "rough": 0.8, "seed": 73, "humps": [[47.0, 38.0, 10.0, 6.5, 3.4, 25.0], [39.0, 31.0, 4.0, 2.2, 1.2]]},
	{"id": "southwest", "rough": 0.8, "seed": 79, "humps": [[-46.0, 54.0, 12.0, 6.5, 3.4, -10.0]]},
	# Rocks and reefs, low and long, some barely breaking the water and some just under it.
	{"id": "rocks", "rough": 0.6, "seed": 83, "humps": [
		[16.0, -48.5, 4.0, 1.8, 1.2], [14.0, 25.0, 3.6, 1.6, 0.9], [-51.0, 41.0, 4.0, 2.0, 1.1], [38.5, 27.0, 3.2, 1.5, 0.8],
		[-57.0, -25.0, 4.2, 2.0, 1.1, 10.0], [-2.0, -25.0, 6.0, 1.7, 0.35], [31.0, -21.0, 5.5, 1.8, 0.25], [37.0, 1.0, 4.0, 1.6, -0.3],
		[21.0, 31.0, 6.5, 2.0, 0.2], [-3.0, 35.0, 4.5, 2.0, -0.4], [59.0, 20.0, 7.0, 2.4, 0.3], [-61.0, 40.0, 5.5, 2.0, 0.25],
		[28.0, -61.0, 6.0, 2.2, 0.3], [-9.0, -50.0, 4.0, 1.6, 0.2], [62.0, -24.0, 5.0, 1.8, -0.35], [-60.0, 22.0, 3.5, 1.5, 0.15],
		[33.0, 44.0, 4.5, 1.8, 0.35], [-70.0, -56.0, 5.0, 2.0, 0.3], [6.0, 22.0, 3.0, 1.4, -0.25], [44.0, -30.0, 4.0, 1.6, 0.25]]},
	COUNCIL_SITE["island"],
]

## The fjord's west wall: its foot runs north-south along x = CLIFF_FOOT (with a wander, terrain.gd), it stands
## CLIFF_HEIGHT over the sea, and its top is forest. Nobody can climb it; it is where the world stops in the west.
const CLIFF_FOOT := -97.0
const CLIFF_HEIGHT := 72.0

## The waterfall: it leaves the cliff's top at FALLS_TOP and falls into a pool at FALLS_FOOT, just behind Builder's
## hall (the plan's "by the waterfall"). x, y, z of the lip's middle and of where it meets the sea; width at the lip.
const FALLS_TOP := Vector3(-109.0, CLIFF_HEIGHT - 6.0, 13.0)
const FALLS_FOOT := Vector3(-97.5, 0.0, 15.0)
const FALLS_WIDTH := 7.0

# ---- places -----------------------------------------------------------------------------------------------------

## The landing at the cliff's foot where the west boardwalk ends, and the way up the cliff from it to the ledge where
## the cliff house stands: a switchback stair cut into the rock face (after the paths at the Juvet Landscape Hotel; no
## tower). Its STAIR_FLIGHTS flights run along the face between the turns at STAIR_NORTH and STAIR_SOUTH, each in a
## lane cut into the rock STAIR_STEP metres further into the cliff than the one below it and climbing the other way,
## joined at the turns by landings across both lanes (scripts/nordic/fjord.gd cuts the lanes and walls the turns in;
## scripts/nordic/cliff.gd builds the steps). The first leaves the landing's south-west corner northward (its first
## riser at STAIR_FOOT); the last arrives on the ledge at its south edge. All climb at one pitch (stair_pitch()), so
## the first, which starts at the landing's corner rather than at a turn, rises less than the others.
const LANDING := Rect2(-98.5, -20.0, 16.0, 16.5)
const LANDING_Y := 1.8
const LEDGE_Y := 29.8
const STAIR_FLIGHTS := 3
const STAIR_WIDTH := 1.5
## The first lane's middle (x), and how much further west (into the cliff) each lane above it is.
const STAIR_X := -99.25
const STAIR_STEP := 2.0
## The turns' far edges (z), how deep each turn's landing is along the face, and the first flight's first riser.
const STAIR_NORTH := -17.5
const STAIR_SOUTH := 1.0
const STAIR_TURN := 1.6
const STAIR_FOOT := -4.2
## How high one step is (about: each flight divides its rise evenly).
const STAIR_RISER := 0.17
## The ledge.
const LEDGE := Rect2(-112.0, -38.0, 13.4, 20.0)

## The buildings: W2's glTF files in assets/nordic/buildings/ (a grey placeholder of the same footprint where one is
## missing). `at` is where its origin goes (the centre of its footprint at floor level) and `facing` which way its
## glass front faces (degrees: 0 north, 90 east, 180 south, 270 west). `size` is the brief's footprint and height,
## for a placeholder. The lodge looks east over the skerries from the main island's east shore (its deck is the
## arrival, 03); Builder's hall looks east-north-east from its island toward the main island and the boardwalk coming
## in, the cliff and the waterfall behind it (04), its steps at its south end, nearest the main island; the post
## looks south at the boardwalk coming in, its jetty running east from the deck's end (06); the cliff house looks
## east over the fjord from the ledge.
const LODGE_AT := Vector3(-33.0, 4.0, -7.0)
const HALL_AT := Vector3(-72.5, 2.2, 16.0)
const POST_AT := Vector3(18.0, 1.6, -36.0)
## The Project Lab on the north plot (PLOTS[0], DECISIONS 148), level with the rock where the north path ends: its glass
## front and door face back down the path (south), its long back wall of concrete (the pin board's) to the north.
const LAB_AT := Vector3(-23.5, 2.6, -38.8)
## The Workshop on the south-west plot (PLOTS[2]): a long hall set a little into the knoll's top where the south-west
## path ends, its glass gable and door facing back along the path (east-north-east, the path's last leg its axis, so you
## look straight down the hall from where the path leaves the south one), the desk at its west end, its back wall over
## the slope down to the channel.
const CLAUDE_CODE_AT := Vector3(-38.536, 4.1, 17.924)
const BUILDINGS := {
	"lodge": {"at": LODGE_AT, "facing": 90.0, "size": Vector3(24.0, 4.2, 16.0)},
	"builders_hall": {"at": HALL_AT, "facing": 60.0, "size": Vector3(30.0, 8.15, 12.0)},
	"correspondent_post": {"at": POST_AT, "facing": 180.0, "size": Vector3(7.0, 3.6, 8.0)},
	"genesis_cliff_house": {"at": Vector3(-105.5, LEDGE_Y, -28.0), "facing": 90.0, "size": Vector3(9.0, 3.8, 7.0)},
	"lab": {"at": LAB_AT, "facing": 184.0, "size": Vector3(9.1, 3.95, 7.0)},
	"claude_code": {"at": CLAUDE_CODE_AT, "facing": 77.3, "size": Vector3(7.4, 4.3, 11.1)},
	"council_hall": COUNCIL_SITE["building"],
}
const LODGE_FLOOR := 4.0
## The lodge's placeholder is L-shaped: its main wing along the front, a wing back from one end.
const LODGE_WINGS := [Vector3(24.0, 0.0, 8.0), Vector3(9.0, 0.0, 8.0)]
## Where W2's models meet the world, in each model's own frame (assets/nordic/buildings/README.md): their decks and
## terraces as [rect (x, z), floor height], and the markers the ways and the grants join (buildings.gd warns if a
## model's marker has moved away from what is written here, and boardwalks.gd if a way no longer meets its marker,
## since the boardwalks below are laid to them).
const MODEL_FLOORS := {
	"lodge": [[Rect2(-12.0, -14.28, 28.78, 6.28), -0.04], [Rect2(12.0, -8.0, 4.78, 7.5), -0.04]],
	"builders_hall": [[Rect2(-15.0, -7.9, 30.0, 2.9), -0.03]],
	"correspondent_post": [[Rect2(-6.03, -7.23, 9.93, 3.2), -0.04]],
	"genesis_cliff_house": [],
	"lab": [[Rect2(-4.55, -5.2, 9.1, 1.64), -0.04]],
	# The deck before the glass gable, on into its frame.
	"claude_code": [[Rect2(-3.7, -5.5, 7.4, 1.54), -0.04]],
	"council_hall": COUNCIL_SITE["floors"],
}
## Rooms whose floor someone stands on at home (a resident's Stand or beats inside, DECISIONS 129), as [rect (x, z), floor
## height] in the model's frame: floors for placing those markers only (not decks: no views or ways are laid to them).
const ROOM_FLOORS := {
	"correspondent_post": [[Rect2(-3.4, -3.85, 6.5, 7.45), 0.0]],
	"lab": [[Rect2(-4.2, -3.4, 8.5, 6.55), 0.0]],
	# The hall's floor, and the dais at its west end (tools/blender/nordic_claude_code.py).
	"claude_code": [[Rect2(-3.3, -3.85, 6.6, 6.3), 0.0], [Rect2(-3.3, 3.1, 6.6, 2.1), 0.45]],
	"council_hall": COUNCIL_SITE["rooms"],
}
## Parts of a model that people name and no marker or floor marks, in the model's frame: [rect (x, z), the height of
## its middle, its own turn (degrees about Y, as MARKER_YAWS: its glass faces its -Z)]. Places only (scripts/nordic/
## places.gd): nothing is built or walked from them. The lodge's home wing: the private wing behind the main wing's
## south half (the living room with the TV and the office with the wall screen), its glass to the south.
const MODEL_PARTS := {"lodge": {"home wing": [Rect2(1.5, 0.3, 8.7, 9.3), 2.0, -90.0]}}
## Each plot building's way in, in its model's frame: just inside its door, and a clear spot in its room. The walk probe
## (tools/walk_probe.gd) walks from the plot's path in at the door to the room's spot, so a building on a plot needs
## its entry here (DECISIONS 187: the Mason's new buildings too).
const DOORWAYS := {"lab": [Vector3(-1.5, 0.0, -2.9), Vector3(-1.6, 0.0, 1.5)],
	"claude_code": [Vector3(0.0, 0.0, -3.2), Vector3(2.0, 0.45, 3.7)]}
const MODEL_MARKERS := {
	"lodge": {"Marker_StairFront": Vector3(6.0, -0.94, -14.28), "Marker_StairEast": Vector3(16.78, -0.94, -4.5),
		"Marker_Door_front": Vector3(3.77, 0.0, -8.0), "Marker_Door_east": Vector3(12.0, 0.0, -4.67),
		"Marker_Door_courtyard": Vector3(-3.06, 0.0, 2.7), "Marker_Courtyard": Vector3(-1.2, -0.51, 2.7)},
	"builders_hall": {"Marker_StairFoot": Vector3(12.25, -0.67, -7.9), "Marker_Entrance": Vector3(12.25, -0.03, -5.8)},
	"correspondent_post": {"Marker_Jetty": Vector3(-6.0, -0.04, -5.63), "Marker_Entrance": Vector3(1.66, -0.04, -4.8)},
	"genesis_cliff_house": {"Marker_Entrance": Vector3(-5.3, 0.0, 0.65), "Marker_Terrace": Vector3(-1.5, -0.02, -3.1)},
	"lab": {"Marker_Entrance": Vector3(-1.5, -0.04, -4.1), "Marker_Board": Vector3(0.0, 0.0, 3.2)},
	"claude_code": {"Marker_Entrance": Vector3(0.0, -0.04, -4.4), "Marker_Desk": Vector3(0.0, 0.45, 3.7)},
	"council_hall": COUNCIL_SITE["markers"],
}

## Grant architecture (ART_DIRECTION.md): shown only while the charter the world receives holds the grant
## (scripts/nordic/grants.gd). The jetty to open water and the boat are the Mailman's mail and GitHub (the jetty's
## shore end at the post's Marker_Jetty, the boat at the jetty's Marker_Boat, afloat); the radio mast is Genesis'
## `user.notify`, at the ledge's north-west corner.
const JETTY := {"at": Vector3(POST_AT.x + 16.0, 1.56, POST_AT.z + 5.63), "facing": 90.0}
const BOAT := {"at": Vector3(POST_AT.x + 22.0, 0.0, POST_AT.z + 8.28), "facing": 90.0}
const MAST := {"at": Vector3(-110.0, LEDGE_Y, -36.0), "facing": 90.0}
## The draft islet: bare rock, levelled at `level` over `pad` (x, z) where the formwork stands while a Genesis draft
## waits for the owner's approval.
const DRAFT := {"pad": Rect2(24.5, 10.0, 12.0, 10.0), "level": 1.8,
	"formwork": {"at": Vector3(30.5, 1.8, 15.0), "facing": 250.0}}
## The sky display (scripts/nordic/sky_display.gd): its centre high over the open sea east of the skerries (about 600 m
## out from the islands' middle, 18 to 20 degrees over the horizon from the decks: raised from 150 m to 215 on the owner's word,
## DECISIONS 127, so its lower rows clear the far ranges), its face turned to `toward` (the islands' middle at eye
## height), so it reads square-on from the lodge, the jetty and the cliff house alike.
const SKY_DISPLAY := {"at": Vector3(565.0, 215.0, -95.0), "toward": Vector3(-30.0, 4.0, -8.0)}

## Place records for the world (the ornament's places and the 1..6 keys, in this order). The three contractors'
## homes keep the seed's ids, so every record that names a home still finds it; the lodge, the draft islet and the
## cliff's landing are places of their own. `arrival` is where the player stands arriving (x, z; the floor's height
## is found under it), `look` what they face.
const PLACES := [
	{"id": "lodge", "name": "Home", "arrival": Vector2(LODGE_AT.x + 11.0, LODGE_AT.z + 10.0), "look": Vector3(7.0, 2.5, -31.5)},
	{"id": "genesis-pavilion", "name": "Cliff house", "building": "genesis_cliff_house", "arrival": Vector2(-100.6, -21.3)},
	{"id": "world-workshop", "name": "Mason's hall", "building": "builders_hall", "workbenches": 3, "arrival": Vector2(-59.1, 18.5)},
	{"id": "correspondence", "name": "Post", "building": "correspondent_post", "arrival": Vector2(POST_AT.x - 5.5, POST_AT.z + 8.2)},
	# The Project Lab: you arrive where the north path meets its deck, before the door.
	{"id": "lab", "name": "Project Lab", "building": "lab", "arrival": Vector2(-22.2, -32.9)},
	# The Workshop (building id claude_code): you arrive on the south-west path before its deck, looking down the hall.
	{"id": "claude_code", "name": "The Workshop", "building": "claude_code", "arrival": Vector2(-31.7, 16.4)},
	COUNCIL_SITE["place"],
	{"id": "draft-islet", "name": "Draft islet", "arrival": Vector2(26.0, 13.0), "look": Vector3(31.0, 2.0, 15.5)},
	{"id": "cliff-landing", "name": "Landing", "arrival": Vector2(-85.0, -7.5), "look": Vector3(-97.0, 12.0, 12.0)},
]
# ---- the council hall (DECISIONS 191) -------------------------------------------------------------------------------

## The owner's council meets in a hall of its own on its own islet, south of the draft boardwalk's turn across the bay
## (not a plot: PLOTS stay for agents). Concrete and glass outside like its neighbours; inside, a round chamber with a
## round table under a lantern (tools/blender/nordic_council_hall.py, scripts/nordic/interiors/council_hall.gd). Its
## stoa faces north up the boardwalk, which leaves the draft boardwalk's turn and comes square to its steps. Everything
## the rest of the plan needs is here, and each of its tables takes its one entry from this:
##   island     a skerry of two humps under the hall, its stoa and its terrace, joined to the bare skerry south of it
##   building   where it stands (its origin the round chamber's middle on its floor) and which way its stoa faces
##   floors     the stoa (MODEL_FLOORS), rooms the chamber and its wings (ROOM_FLOORS), markers its steps and door
##   boardwalk  from the draft boardwalk's turn to the foot of its steps (Marker_StairFoot: COUNCIL_AT + 10.61 m along
##              its facing, written out as the hall route's is)
##   place      the ? sheet's Council hall: you arrive on the stoa before the door
const COUNCIL_AT := Vector3(7.87, 2.25, 33.85)
const COUNCIL_SITE := {
	# The hall grew at the back and the sides (DECISIONS 195: the gallery of studies behind the drum): three more humps
	# carry it, south and east.
	"island": {"id": "council", "rough": 0.75, "pluck": 0.7, "seed": 89, "humps": [
		[10.0, 30.5, 10.0, 8.0, 2.6, -45.0], [17.0, 33.5, 5.0, 4.0, 2.0, -20.0], [3.0, 37.0, 6.0, 5.0, 2.8, -45.0],
		[-1.0, 44.5, 7.5, 6.0, 2.6, -20.0], [9.0, 47.0, 9.5, 6.0, 2.7, 0.0], [18.5, 43.5, 6.5, 5.0, 2.4, 20.0]]},
	"building": {"at": COUNCIL_AT, "facing": 12.0, "size": Vector3(27.0, 7.0, 27.0)},
	"floors": [[Rect2(-13.0, -9.4, 26.0, 3.9), -0.03]],
	"rooms": [[Rect2(-13.0, -5.75, 26.0, 19.0), 0.0]],
	"markers": {"Marker_StairFoot": Vector3(0.0, -0.68, -10.61), "Marker_Entrance": Vector3(0.0, 0.0, -4.9)},
	"boardwalk": [Vector3(14.0, DECK, 5.0), Vector3(10.07, 1.57, 23.47)],
	"place": {"id": "council-hall", "name": "Council hall", "building": "council_hall", "arrival": Vector2(9.4, 26.6)},
}

## Where each contractor stands at home, in its building's own frame: [x, z, facing in degrees from the building's
## own facing], before its building's glass.
const STANDS := {
	"genesis-pavilion": [0.0, -4.9, 0.0],
	"world-workshop": [4.0, -5.7, 0.0],
	# Inside the post, behind the sorting table, facing the room and the front glass (DECISIONS 129: he lives in it).
	"correspondence": [0.0, 1.6, 0.0],
	# At the desk, facing the front glass and whoever comes in, the board behind.
	"lab": [0.9, 0.9, 0.0],
}
## Where each strolls at home besides its Stand, in the same frame: [x, z, facing]. Builder's last is inside its hall,
## in the aisle, looking down it to the plinth at its far end (case_studies_life.md action 12: the hall at idle, its
## resident at home in it); a straight walk from the door, clear of the benches, since walkers keep to the baked
## navigation mesh, which knows the shell's floors but not the furniture added at runtime.
const BEATS := {
	"genesis-pavilion": [[-7.5, -1.5, 210.0], [-8.0, -5.0, -30.0], [7.5, -4.5, 30.0]],
	"world-workshop": [[-6.0, -6.6, 0.0], [8.5, -6.6, 30.0], [-11.0, -6.6, -20.0], [6.0, 1.3, -90.0]],
	# The Mailman's, all inside the post (scripts/nordic/interiors/post_routine.gd walks him between them round the
	# furniture): at the front glass, at the stamp desk by the west glass, before the Later bay of pigeonholes.
	"correspondence": [[0.4, -3.2, 0.0], [-2.3, -2.12, -90.0], [0.35, 2.62, 180.0]],
	# The Lab lead's, inside the lab: before the board, looking at it; before the screens on the -X wall; at the glass.
	"lab": [[-1.0, 2.3, 180.0], [-3.2, 0.4, -90.0], [2.6, -2.6, 0.0]],
}

## The future plots on the main island: clearings kept free for the pavilions of agents approved later. Until a plot
## is used it shows only a site marker (stakes, string lines and a site lamp: scripts/nordic/plots.gd). centre (x,
## z), size (x, z), turn (degrees). A contractor created through an approval stands on the first free one. A plot with
## `used_by` holds that building (the Project Lab on the north one, DECISIONS 148): it is not staked out and no created
## contractor stands on it.
const PLOTS := [
	{"centre": Vector2(-23.5, -38.5), "size": Vector2(10.0, 8.0), "turn": 4.0, "used_by": "lab"},
	{"centre": Vector2(-42.0, -46.5), "size": Vector2(9.0, 8.0), "turn": -14.0},
	{"centre": Vector2(-38.65, 17.95), "size": Vector2(11.4, 7.6), "turn": -12.7, "used_by": "claude_code"},
	{"centre": Vector2(-22.0, 32.5), "size": Vector2(10.0, 8.0), "turn": -6.0},
	# Room for the Mason's buildings (DECISIONS 187): on the crown north-west of the lodge, up a short path off the
	# north-west one.
	{"centre": Vector2(-41.5, -28.5), "size": Vector2(12.0, 10.0), "turn": -10.0},
]

## The plots still free for created contractors, by index into PLOTS.
static func free_plots() -> Array[int]:
	var free: Array[int] = []
	for index in PLOTS.size():
		if not (PLOTS[index] as Dictionary).has("used_by"):
			free.append(index)
	return free

# ---- the ways ---------------------------------------------------------------------------------------------------

## Footpaths on the main island, from the boardwalks to each plot: the rock graded under them as wide as a boardwalk
## (PATH_WIDTH), kept clear of trees, needles and grit underfoot (the terrain's path mask). Polylines (x, z), each
## starting on a boardwalk.
const PATHS := {
	"north": [Vector2(-14.5, -1.2), Vector2(-15.0, -10.0), Vector2(-17.0, -21.0), Vector2(-20.5, -30.0), Vector2(-22.0, -33.0)],
	"northwest": [Vector2(-20.5, -30.0), Vector2(-30.0, -36.5), Vector2(-36.5, -42.0)],
	"south": [Vector2(-31.0, 9.4), Vector2(-30.0, 16.0), Vector2(-25.5, 24.0), Vector2(-23.5, 27.5)],
	"southwest": [Vector2(-30.0, 16.0), Vector2(-33.32, 16.75)],
	"crown": [Vector2(-17.0, -21.0), Vector2(-27.0, -24.5), Vector2(-35.0, -27.0)],
}
## How the walk probe (tools/walk_probe.gd) goes from the lodge to each plot: off the lodge's deck by which stair
## ("side" or "front"), along which boardwalk as far as which of its nodes, then along the paths, each from which of
## its points (and to which, when the way leaves it part way).
const PLOT_WAYS := [
	["front", "east", 0, [["north", 0]]],
	["front", "east", 0, [["north", 0, 3], ["northwest", 0]]],
	["side", "west", 0, [["south", 0, 1], ["southwest", 0]]],
	["side", "west", 0, [["south", 0]]],
	["front", "east", 0, [["north", 0, 2], ["crown", 0]]],
]

## The boardwalks: plain, continuous and all alike (the owner's rule), each a polyline of deck points (x, deck height,
## z), laid with W2's boardwalk pieces (a landing at every turn and junction). On land a deck keeps about 0.35 m over
## the rock, which is cut and filled under it; over water it stands at DECK on posts. They start at the foot of the
## lodge's two deck stairs (its Marker_StairEast, on the lodge's south side, and Marker_StairFront), and end at the
## foot of the hall's steps (Marker_StairFoot), on the post's deck, on the draft islet's rock, and on the landing at
## the cliff's foot. The west boardwalk crosses the main island south of the lodge and the channel to a junction off
## the hall island's north end, from where it runs on to the landing and the hall boardwalk runs down the hall's front
## to its steps; the east one crosses to the junction islet, from where the post's and the draft islet's run out.
const BOARDWALKS := {
	"west": [Vector3(LODGE_AT.x + 4.5, LODGE_FLOOR - 0.94, LODGE_AT.z + 16.78), Vector3(-38.5, 3.2, 10.5),
		Vector3(-47.0, 2.3, 5.5), Vector3(-54.0, DECK, -0.5), Vector3(LANDING.end.x, LANDING_Y, -6.0)],
	# The hall's Marker_StairFoot is at (-59.53, 1.53, 22.66) (HALL_AT, facing 60); its last leg comes square to the steps.
	"hall": [Vector3(-54.0, DECK, -0.5), Vector3(-55.2, DECK, 20.16), Vector3(-59.53, 1.53, 22.66)],
	"east": [Vector3(LODGE_AT.x + 14.28, LODGE_FLOOR - 0.94, LODGE_AT.z + 6.0), Vector3(-10.0, 2.3, -0.4), Vector3(3.5, DECK, 0.5)],
	"post": [Vector3(3.5, DECK, 0.5), Vector3(8.5, DECK, -12.0), Vector3(12.5, DECK, -21.5),
		Vector3(POST_AT.x - 2.5, 1.56, POST_AT.z + 7.23)],
	"draft": [Vector3(3.5, DECK, 0.5), Vector3(14.0, DECK, 5.0), Vector3(23.5, 1.9, 12.0)],
	"council": COUNCIL_SITE["boardwalk"],
}
## Timber steps down off a deck onto the rock beside it, where someone walks between them (scripts/nordic/boardwalks.gd
## _deck_steps(), DECISIONS 132): [building, x of their middle and z of the deck's edge in the building's frame, which
## way they go down (+1 toward +Z of that frame, -1 toward -Z), their width]. The post's deck stands 0.41 m over the rock
## by its east wall, where the Mailman keeps his crates and creel; without steps the only way between them was round the
## deck's far end, and a walker going there turned back on itself at the edge.
const DECK_STEPS := [["correspondent_post", -4.85, -4.03, 1.0, 1.4]]

## A deck step's frame: its origin on the deck's edge at the deck's floor, -Z down the steps.
static func deck_step_frame(entry: Array) -> Transform3D:
	var building: String = entry[0]
	var floor_y := float((MODEL_FLOORS[building] as Array)[0][1])
	var at := model_point(building, Vector3(float(entry[1]), floor_y, float(entry[2])))
	var down := building_transform(building).basis * Vector3(0.0, 0.0, float(entry[3]))
	return Transform3D(Basis.looking_at(Vector3(down.x, 0.0, down.z).normalized(), Vector3.UP), at)

## Which marker each boardwalk's ends are laid to ([building, marker] or null), checked by boardwalks.gd at the bake.
const BOARDWALK_ENDS := {
	"west": [["lodge", "Marker_StairEast"], null],
	"hall": [null, ["builders_hall", "Marker_StairFoot"]],
	"east": [["lodge", "Marker_StairFront"], null],
	"post": [null, null],
	"draft": [null, null],
	"council": [null, ["council_hall", "Marker_StairFoot"]],
}

## The boardwalks' ends that land on bare rock (not on a building's steps, a deck or the landing): [route, 0 for its
## start or 1 for its end]. Each lands on a concrete abutment set in the rock, flush with the deck, the rock graded up
## to a step's height under its far edge (boardwalks.gd, terrain.gd).
const ABUTMENTS := [["draft", 1]]
## How far an abutment reaches out past the deck's end, and how far under it.
const ABUTMENT_OUT := 0.6
const ABUTMENT_UNDER := 0.3

## An abutment's frame: its origin where the deck ends, at the deck's height, its -Z out along the way.
static func abutment(entry: Array) -> Transform3D:
	var route: Array = BOARDWALKS[entry[0]]
	var tip: Vector3 = route[0] if int(entry[1]) == 0 else route[-1]
	var next: Vector3 = route[1] if int(entry[1]) == 0 else route[-2]
	var out := Vector3(tip.x - next.x, 0.0, tip.z - next.z).normalized()
	return Transform3D(Basis.looking_at(out, Vector3.UP), tip)

## Flight k's lane (k from 0, the lowest): the middle of its width (x). Its inner edge (the rock's) is half
## STAIR_WIDTH west of it, its open edge half east.
static func stair_lane(k: int) -> float:
	return STAIR_X - STAIR_STEP * k

## Where flight k's steps start and end along the face (z): the even flights climb north, the odd ones south.
static func flight_span(k: int) -> Vector2:
	var south := STAIR_FOOT if k == 0 else STAIR_SOUTH - STAIR_TURN
	var north := STAIR_NORTH + STAIR_TURN
	return Vector2(south, north) if k % 2 == 0 else Vector2(north, south)

## The rise over the run that every flight climbs at (about 34 degrees: a stair's ramp collider may be 37).
static func stair_pitch() -> float:
	var run := 0.0
	for k in STAIR_FLIGHTS:
		var span := flight_span(k)
		run += absf(span.y - span.x)
	return (LEDGE_Y - LANDING_Y) / run

## Where flight k starts and ends: the middle of its lane at the foot of its first riser and at the top of its last.
static func flight_ends(k: int) -> Array:
	var pitch := stair_pitch()
	var y := LANDING_Y
	for below in k:
		var run := flight_span(below)
		y += absf(run.y - run.x) * pitch
	var span := flight_span(k)
	var x := stair_lane(k)
	return [Vector3(x, y, span.x), Vector3(x, y + absf(span.y - span.x) * pitch, span.y)]

## The height of flight k's way (where its steps' nosings are, and level on its landings) at `z` along the face.
static func stair_height(k: int, z: float) -> float:
	var ends := flight_ends(k)
	var a: Vector3 = ends[0]
	var b: Vector3 = ends[1]
	return lerpf(a.y, b.y, clampf((z - a.z) / (b.z - a.z), 0.0, 1.0))

## The stair's landings, each {rect (x, z), y}: j = 0 the first flight's foot beside the landing, then each turn
## across the two lanes it joins, and last the top of the last flight, which runs on onto the ledge.
static func stair_landings() -> Array:
	var result := []
	for j in STAIR_FLIGHTS + 1:
		var low := maxi(j - 1, 0)
		var high := mini(j, STAIR_FLIGHTS - 1)
		var west := stair_lane(high) - STAIR_WIDTH * 0.5
		var east := stair_lane(low) + STAIR_WIDTH * 0.5
		var z0: float
		var z1: float
		var y: float
		if j == 0:
			# The foot: from the first riser to a little past the landing's south edge, at the landing's level.
			z0 = STAIR_FOOT
			z1 = LANDING.end.y + 0.5
			y = LANDING_Y
		elif j == STAIR_FLIGHTS:
			# The last flight climbs north (STAIR_FLIGHTS is odd): from its head on to the ledge's south edge.
			var top: Vector3 = flight_ends(j - 1)[1]
			z0 = LEDGE.end.y
			z1 = top.z
			y = top.y
		else:
			z0 = STAIR_NORTH if j % 2 == 1 else STAIR_SOUTH - STAIR_TURN
			z1 = z0 + STAIR_TURN
			y = (flight_ends(j)[0] as Vector3).y
		result.append({"rect": Rect2(west, z0, east - west, z1 - z0), "y": y})
	return result

## The stair's walking level at (x, z) (on a flight its steps' nosings, on a landing its floor), or -INF off it.
static func stair_floor(x: float, z: float) -> float:
	var p := Vector2(x, z)
	for landing: Dictionary in stair_landings():
		if (landing["rect"] as Rect2).grow(0.01).has_point(p):
			return landing["y"]
	for k in STAIR_FLIGHTS:
		var span := flight_span(k)
		if absf(x - stair_lane(k)) <= STAIR_WIDTH * 0.5 + 0.01 and z >= minf(span.x, span.y) and z <= maxf(span.x, span.y):
			return stair_height(k, z)
	return -INF

## What the stair stands on and in (x, z): trees, rocks and the like keep off it.
static func stair_area() -> Rect2:
	var west := stair_lane(STAIR_FLIGHTS - 1) - STAIR_WIDTH * 0.5
	var east := stair_lane(0) + STAIR_WIDTH * 0.5
	return Rect2(west, LEDGE.end.y, east - west, STAIR_SOUTH - LEDGE.end.y)

## The way up the stair, from the landing to the ledge: points on its walking line (the landing's corner, each
## flight's foot and head, across each turn), for the walk probe and for anything placed along it.
static func stair_way() -> Array:
	var way := [Vector3(LANDING.position.x + 1.5, LANDING_Y, STAIR_FOOT + 0.6)]
	for k in STAIR_FLIGHTS:
		var ends := flight_ends(k)
		var foot: Vector3 = ends[0]
		var head: Vector3 = ends[1]
		var into := signf(head.z - foot.z)
		way.append(foot - Vector3(0, 0, into * 0.5))
		way.append(head + Vector3(0, 0, into * 0.6))
	way.append(Vector3(stair_lane(STAIR_FLIGHTS - 1), LEDGE_Y, LEDGE.end.y - 1.0))
	return way

## A point given in a building's own frame, in the world.
static func model_point(building: String, local: Vector3) -> Vector3:
	return building_transform(building) * local

## The world's edges for the player's safety net and the navigation's bake: nothing walkable lies outside.
const REACH := Rect2(-118.0, -70.0, 190.0, 130.0)
## Below this the player has fallen into the sea and is brought back to the lodge.
const FALL_NET := -6.0
## How far the player wades into the sea before the water stops them (scripts/player.gd).
const WADE := 0.35

## The building's basis: its glass front (local -Z) turned to face `facing` degrees (0 north, 90 east).
static func facing_basis(facing: float) -> Basis:
	# Local -Z must point along (sin f, 0, -cos f): a turn about Y by -f.
	return Basis(Vector3.UP, deg_to_rad(-facing))

static func building_transform(building: String) -> Transform3D:
	var spec: Dictionary = BUILDINGS[building]
	return Transform3D(facing_basis(spec["facing"]), spec["at"])

## The direction a building's glass front faces.
static func front(facing: float) -> Vector3:
	return Vector3(sin(deg_to_rad(facing)), 0.0, -cos(deg_to_rad(facing)))

## A spot given in a home's own frame ([x, z, facing from the building's], STANDS and BEATS) in the world: its point
## on the ground plane (y 0: the caller finds the floor) and its facing in degrees (0 north, 90 east).
static func home_spot(building: String, spot: Array) -> Array:
	var spec: Dictionary = BUILDINGS[building]
	var at := model_point(building, Vector3(float(spot[0]), 0.0, float(spot[1])))
	return [Vector3(at.x, 0.0, at.z), float(spec["facing"]) + float(spot[2])]

## The building that is a place's home (by place id), or "".
static func home_building(place_id: String) -> String:
	for place: Dictionary in PLACES:
		if place["id"] == place_id:
			return place.get("building", "")
	return ""

## A plot's frame on the ground: its centre, turned with it (local x and z along its sides; y 0, the caller finds the
## ground).
static func plot_transform(index: int) -> Transform3D:
	var plot: Dictionary = PLOTS[index]
	var centre: Vector2 = plot["centre"]
	return Transform3D(Basis(Vector3.UP, -deg_to_rad(plot["turn"])), Vector3(centre.x, 0.0, centre.y))

# ---- anchors: where other work hangs things ------------------------------------------------------------------------

## Each MODEL_MARKERS marker's own turn in its model (degrees about Y; a marker faces its -Z: a stair's foot and a
## door outward, an entrance inward, the post's Marker_Jetty along the jetty).
const MARKER_YAWS := {
	"Marker_StairFront": 0.0, "Marker_StairEast": -90.0, "Marker_Door_front": 0.0, "Marker_Door_east": -90.0,
	"Marker_Door_courtyard": 90.0, "Marker_Courtyard": -90.0, "Marker_StairFoot": 0.0, "Marker_Entrance": 180.0,
	"Marker_Jetty": 90.0, "Marker_Terrace": 180.0, "Marker_Board": 0.0,
	"Marker_Screens": 0.0, "Marker_Desk": 0.0,
}

## Where things may be placed round each home and on each plot, in the world (metres; y the floor's level where the
## model gives one, else 0 and the caller finds the ground: Terrain.height_at, or nordic.gd's floor_height for decks).
## Props, signs and the like are placed from these rather than from numbers of their own, so they follow the layout
## when it moves. A point is a Transform3D; an area a Dictionary with `transform` (its centre, turned with it: local
## x and z along its sides) and `size` (x, z):
##   anchors()["homes"][building]["frame"]             the building's own frame (its origin; -Z out of its glass)
##   anchors()["homes"][building]["markers"][name]     each of its MODEL_MARKERS, turned as the model's marker (doors
##                                                     face out, entrances in, stair feet away from the building)
##   anchors()["homes"][building]["doors"]             the markers that are doors or entrances, by name
##   anchors()["homes"][building]["stairs"]            the markers where its steps meet the ground (the boardwalks
##                                                     start or end at the lodge's two and the hall's), by name
##   anchors()["homes"][building]["decks"]             its decks and terraces, as areas at their floor's height
##   anchors()["jetty"], ["boat"], ["mast"]            the grant pieces' frames (they show only with their grants)
##   anchors()["plots"][n]                             each future plot, as an area on the ground
##   anchors()["landing"], ["ledge"], ["draft"]        the cliff's landing and ledge and the draft islet's level rock,
##                                                     as areas at their height
##   anchors()["stair"]                                the way up the cliff's stair (stair_way()): its flights are
##                                                     STAIR_WIDTH wide, cut into the rock, with a rail on the open side
##   anchors()["boardwalks"][route]                    each boardwalk's deck points (BOARDWALKS); DECK_WIDTH wide
##   anchors()["paths"][route]                         each footpath's points on the ground (PATHS); PATH_WIDTH wide
## Keep props off the ways: nothing within DECK_WIDTH / 2 + 0.3 m of a boardwalk's or footpath's line, and off the
## plots (they stay clearings until they are used).
static func anchors() -> Dictionary:
	var homes := {}
	for building: String in BUILDINGS:
		var xform := building_transform(building)
		var markers := {}
		var doors := {}
		var stairs := {}
		for marker: String in MODEL_MARKERS.get(building, {}):
			var local: Vector3 = MODEL_MARKERS[building][marker]
			var turn := Basis(Vector3.UP, deg_to_rad(float(MARKER_YAWS.get(marker, 0.0))))
			var placed := Transform3D(xform.basis * turn, xform * local)
			markers[marker] = placed
			if "Door" in marker or "Entrance" in marker:
				doors[marker] = placed
			elif "Stair" in marker or "Courtyard" in marker:
				stairs[marker] = placed
		var decks := []
		for entry: Array in MODEL_FLOORS.get(building, []):
			var rect: Rect2 = entry[0]
			var centre := xform * Vector3(rect.get_center().x, float(entry[1]), rect.get_center().y)
			decks.append({"transform": Transform3D(xform.basis, centre), "size": rect.size})
		homes[building] = {"frame": xform, "markers": markers, "doors": doors, "stairs": stairs, "decks": decks}
	var plots := []
	for index in PLOTS.size():
		plots.append({"transform": plot_transform(index), "size": PLOTS[index]["size"]})
	var area := func(rect: Rect2, y: float) -> Dictionary:
		return {"transform": Transform3D(Basis.IDENTITY, Vector3(rect.get_center().x, y, rect.get_center().y)), "size": rect.size}
	return {"homes": homes, "plots": plots,
		"jetty": Transform3D(facing_basis(JETTY["facing"]), JETTY["at"]),
		"boat": Transform3D(facing_basis(BOAT["facing"]), BOAT["at"]),
		"mast": Transform3D(facing_basis(MAST["facing"]), MAST["at"]),
		"landing": area.call(LANDING, LANDING_Y), "ledge": area.call(LEDGE, LEDGE_Y),
		"draft": area.call(DRAFT["pad"], DRAFT["level"]), "stair": stair_way(), "boardwalks": BOARDWALKS, "paths": PATHS,
		"sky_display": sky_display_transform()}

## The sky display's frame: origin at its centre, +Z (the side its type reads from) toward SKY_DISPLAY's `toward`.
static func sky_display_transform() -> Transform3D:
	var at: Vector3 = SKY_DISPLAY["at"]
	return Transform3D(Basis.looking_at(at - (SKY_DISPLAY["toward"] as Vector3), Vector3.UP), at)
