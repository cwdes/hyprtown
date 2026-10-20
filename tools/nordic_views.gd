extends RefCounted
## The Nordic world's named judging views, for tools/shot.gd (`--group=`, `--cam=view:<name>`) and
## tools/review_nordic.sh. Every view is placed from the layout (scripts/nordic/layout.gd: `anchors()`, the ways, the
## islands, the falls), from the models' own markers and from what the scene holds (the contractors at their Stands,
## the flora's placements, the lamps, the concrete of the shells), never from world coordinates of its
## own, so the views follow the layout when it moves. Floors are found by a ray down onto the scene's colliders, and
## the eye-level views stand EYE over them.
##
##   NordicViews.names("route")                         # a group's views, in order ("all": every group)
##   var staged := NordicViews.stage(name, environment) # stand-ins a view needs (the lineup), to free after
##   var view := NordicViews.resolve(name, environment, [player.get_rid()])
##   # {"transform": Transform3D, "fov": 60.0, "ortho": 0.0 (else the orthographic height), "haze": true (false: a plan
##   #  drawn without the air between), "light": "" (else the light the view is judged in), "floor": true (an
##   #  eye-level view found its floor), "camera": the baked Camera3D for the six baked views, "shift": 0.0 (else a
##   #  level camera's lens shifted up by that share of the frame's height, verticals kept parallel)}
##
## Groups (GROUPS): views (the six baked judging cameras, Environment/Viewpoints), ref (one per reference image in
## docs/reference/nordic/round2/, framed like it; REFERENCES names the image), route (eye level along the ways,
## looking along them), interior, detail (close-ups at 1 to 3 m), cast (each Nordic character at 3 m at home, front
## and three-quarter, and the lineup), sky (the sky display, scripts/nordic/sky_display.gd, at eye level from the
## lodge's deck, the jetty's end and the cliff house's terrace, the farthest place from it), vista (the hero views: the
## places everyone passes, composed). The lineup is stand-ins posed for the picture (stage()).
const Layout = preload("res://scripts/nordic/layout.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Characters = preload("res://tools/previews/nordic_characters.gd")
const Flora = preload("res://scripts/nordic/flora.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Places = preload("res://scripts/nordic/places.gd")

## Eye height of the eye-level views (metres over the floor).
const Wind = preload("res://scripts/nordic/wind.gd")
const EYE := 1.65
const GROUPS := ["views", "ref", "vista", "route", "interior", "detail", "cast", "plates", "sky", "home", "life", "trees",
	"ground", "room", "grass", "charts", "ccb"]
## name: the groups it belongs to. In the order a group renders.
const VIEWS := {
	"Arrival": ["views"], "Overview": ["views"], "Hall": ["views"], "Jetty": ["views"], "Falls": ["views"], "Plan": ["views"],
	"ref_01_plan": ["ref"], "ref_02_overview": ["ref"], "ref_03_lodge_deck": ["ref"], "ref_04_hall_exterior": ["ref"],
	"ref_05_hall_interior": ["ref"], "ref_06_jetty": ["ref"], "ref_07_mail_room": ["ref"], "ref_08_glass_room_site": ["ref"],
	"ref_10_cast": ["ref", "cast"],
	# The hero views (art_direction.md action 6): composed frames at the places everyone passes, each with a dark
	# foreground, its subject on a third and no tangents, from a level camera with a shifted lens where it looks at
	# buildings (the view's "shift"). ref_03, ref_04 and ref_06 are hero views too (the lodge's deck, the hall's
	# boardwalk, the way in to the post) and are composed the same way.
	"vista_arrival": ["vista"], "vista_deck_corner": ["vista"], "vista_junction": ["vista"], "vista_hall": ["vista"],
	"vista_landing": ["vista"], "vista_jetty_end": ["vista"],
	"route_lodge_post": ["route"], "route_post_draft": ["route"], "route_lodge_hall": ["route"],
	"route_hall_landing": ["route"], "route_stair_foot": ["route"], "route_stair_mid": ["route"],
	"route_terrace_out": ["route"], "route_lodge_plot_north": ["route"], "route_lodge_plot_south": ["route"],
	"route_jetty_post": ["route"],
	"interior_lodge_window": ["interior"], "interior_lodge_fire": ["interior"], "interior_hall_door": ["interior"],
	"interior_hall_plinth": ["interior"], "interior_hall_screen": ["interior"], "interior_hall_table": ["interior"],
	"interior_hall_lean": ["interior"], "interior_hall_map": ["interior"], "interior_hall_threshold": ["interior"], "interior_hall_over": ["interior"], "interior_hall_rim": ["interior"],
	"interior_hall_boards": ["interior"], "interior_hall_samples": ["interior"], "interior_mail_holes": ["interior"], "interior_mail_table": ["interior"],
	"interior_cliff_map": ["interior"], "interior_cliff_shelves": ["interior"],
	# The Project Lab (DECISIONS 148): from the path at its deck, the pin board from the door and close, the screens.
	"lab_front": ["interior"], "interior_lab_board": ["interior"], "interior_lab_board_close": ["interior"],
	"interior_lab_screens": ["interior"],
	# The Workshop: from the path where it turns to the
	# gable (its judged front), and the owner's views at the owner's field of view (80): approaching on the way from the
	# lodge, at the door, the hall from just inside the door, the desk's chair looking down the hall over the screen and
	# framing the screen (as C does from the chair), from the dais back down the benches, the board inside the door, and
	# its west end from the hall boardwalk across the shore, its north flank from the west boardwalk walking past it.
	"ccb_path": ["interior", "ccb"], "ccb_hall": ["interior", "ccb"], "ccb_approach": ["ccb"], "ccb_door": ["ccb"],
	"ccb_seated": ["ccb"], "ccb_seated_screen": ["ccb"], "ccb_back": ["ccb"], "ccb_board": ["ccb"],
	"ccb_west": ["ccb"], "ccb_flank": ["ccb"],
	# The chart screen (DECISIONS 204): the Lab's chart from the door, from where you would read it, close and outside.
	"chart_lab_door": ["charts"], "chart_lab_visitor": ["charts"], "chart_lab_close": ["charts"], "chart_lab_outside": ["charts"],
	# The council hall (DECISIONS 191): from the boardwalk coming in, the round table from the door, the alcove by the
	# glass and the exedra, the reading room, the bench on the stoa.
	"council_front": ["interior"], "interior_council_table": ["interior"], "interior_council_alcove": ["interior"],
	"interior_council_exedra": ["interior"], "interior_council_reading": ["interior"], "council_stoa_bench": ["interior"],
	# Its gallery and studies (DECISIONS 195): along the drum's back from the west wing, the hearth's lounge, each
	# study from the walk, Nietzsche's desk, and the hall from the water behind it.
	"interior_council_gallery": ["interior"], "interior_council_hearth": ["interior"], "interior_council_athens": ["interior"],
	"interior_council_grant": ["interior"], "interior_council_rockefeller": ["interior"], "interior_council_contrarian": ["interior"],
	"interior_council_toolmaker": ["interior"], "interior_council_deployer": ["interior"], "interior_council_nietzsche": ["interior"],
	"council_back": ["interior"],
	# One view per room (art_direction.md action 7, Juvet's rule: each room its own piece of landscape): from behind
	# the seat that faces the glass, out through it, to what that room looks at.
	"interior_lodge_view": ["interior", "room"], "interior_hall_view": ["interior", "room"],
	"interior_post_view": ["interior", "room"], "interior_cliff_view": ["interior", "room"],
	"detail_concrete": ["detail"], "detail_deck": ["detail"], "detail_shore": ["detail"], "detail_plunge_pool": ["detail"],
	"detail_heather": ["detail"], "detail_pine": ["detail"], "detail_window": ["detail"], "detail_lamp": ["detail"],
	"detail_deck_glow": ["detail"],
	"cast_genesis_front": ["cast"], "cast_genesis_three_quarter": ["cast"],
	"cast_builder_front": ["cast"], "cast_builder_three_quarter": ["cast"],
	"cast_correspondent_front": ["cast"], "cast_correspondent_three_quarter": ["cast"],
	# The nameplates over the cast, from eye level at 3, 8, 25 and 40 m (plate()).
	"plate_genesis_3m": ["plates"], "plate_genesis_25m": ["plates"], "plate_builder_3m": ["plates"], "plate_builder_25m": ["plates"],
	"plate_correspondent_3m": ["plates"], "plate_correspondent_8m": ["plates"], "plate_correspondent_25m": ["plates"],
	"plate_correspondent_40m": ["plates"], "plate_correspondent_2m": ["plates"], "plate_correspondent_5m": ["plates"],
	"plate_correspondent_15m": ["plates"], "plate_correspondent_30m": ["plates"],
	"sky_lodge_deck": ["sky"], "sky_jetty": ["sky"], "sky_cliff_terrace": ["sky"],
	# The owner's home base, the lodge's private wing (DECISIONS 103): from the west boardwalk and from its courtyard, and
	# its two rooms toward their screens.
	"home_exterior": ["home"], "home_courtyard": ["home"], "interior_home_living": ["home", "interior"],
	"interior_home_office": ["home", "interior"], "home_desk": ["home"], "home_shelf": ["home"],
	"home_seated": ["home"], "home_screen_use": ["home"], "home_bust": ["home"], "home_amphorae": ["home"],
	"home_sofa": ["home"], "home_console": ["home"], "home_living_back": ["home"], "home_shelves": ["home"],
	"home_shelf_close": ["home"], "home_reading": ["home"],
	# The land at 1:1 (DECISIONS 110): a big boulder at arm's length and from a few paces, bare skerry granite at one's
	# feet, the forest floor and a footpath's gravel beside the north path, the fjord's wall and the scree at its foot
	# from the landing, a shore cluster from across a channel.
	"ground_boulder_near": ["ground"], "ground_boulder_mid": ["ground"], "ground_granite": ["ground"],
	"ground_granite_far": ["ground"], "ground_forest": ["ground"], "ground_path": ["ground"], "ground_cliff": ["ground"],
	"ground_scree": ["ground"], "ground_shore_mid": ["ground"],
	# The life layer's close views (DECISIONS 107; tools/review_motion.sh films them): the boat at its mooring from the
	# jetty, the lodge's hearth and the home wing's linear fire.
	"life_boat": ["life"], "life_hearth": ["life"], "life_home_fire": ["life"],
	# The forest at the four distances it is judged at (DECISIONS 109): a pine's trunk and foot from 2.5 m, a crown from
	# 15 m, a stand from about 60 m, and the forest floor under a stand.
	"trees_trunk": ["trees"], "trees_crown": ["trees"], "trees_stand": ["trees"], "trees_floor": ["trees"],
	# Life 2 (DECISIONS 114): walking up to Builder and to the Mailman (film_view.gd --walk), each turning its head to you.
	"life_notice": ["life"], "life_notice_post": ["life"],
	# The eiders' raft in the lee of the eastern skerries, from the read-only islet's shore (DECISIONS 114).
	"life_eiders": ["life"],
	# Life 3 (case_studies_life.md actions 11, 20): the mug on the hall's first bench, the post's desk lamp, the post's
	# boardwalk where a walk's prints lie (film_view.gd --force=traces lays a sample's), a skerry's seaward rock where
	# the swell throws spray.
	"life_mug": ["life"], "life_desk_lamp": ["life"], "life_prints": ["life"], "life_spray": ["life"],
	# The Mailman at work in the post (DECISIONS 129): the sorting table, its pile and the bays he files into; the stamp
	# desk by the west glass (film_view.gd --server --mail-setup plays a real sort there).
	"life_mailman_work": ["life"], "life_mailman_stamp": ["life"], "life_mailman_glass": ["life"],
	# Agents at their work from their records (2026-10-08, docs/images/nordic/working/): Builder at its console by the
	# model, Genesis at its map table.
	"working_builder": ["life"], "working_genesis": ["life"],
	# DECISIONS 167: the Analyst's phases in the lab, its home's signs from outside, two homes busy and idle side by side.
	"working_lab": ["life"], "village_lab_door": ["life"], "village_busy": ["life"],
	# The ground cover at 1:1 (the grass-depth round): a grass tussock, a heath cushion, bilberry on the forest floor and
	# a juniper from 1.5 to 3 m, standing; the open heath and the shore's grass from 8 to 12 m.
	"grass_tussock": ["grass"], "grass_heath": ["grass"], "grass_bilberry": ["grass"], "grass_juniper": ["grass"],
	"grass_heath_mid": ["grass"], "grass_shore_mid": ["grass"],
}
## The reference each ref view is framed after (docs/reference/nordic/round2/).
const REFERENCES := {
	"ref_01_plan": "01_site_plan.jpg", "ref_02_overview": "02_overview.jpg", "ref_03_lodge_deck": "03_lodge_deck.jpg",
	"ref_04_hall_exterior": "04_builders_hall_exterior.jpg", "ref_05_hall_interior": "05_builders_hall_interior.jpg",
	"ref_06_jetty": "06_correspondent_jetty.jpg", "ref_07_mail_room": "07_mail_room.jpg",
	"ref_08_glass_room_site": "08_read_only_glass_room.jpg", "ref_10_cast": "10_characters_A_ceramic.jpg",
}
## The views judged in a light of their own (tools/shot.gd takes them once, in it).
const LIGHTS := {"detail_lamp": "dusk"}
## Who each cast view shows: [place id or "" , contractor id] (the founding three at their Stands), or a stand-in.
const CAST := {"genesis": ["genesis-pavilion", "genesis"], "builder": ["world-workshop", "builder"],
	"correspondent": ["correspondence", "correspondent"]}
## The lineup's order, left to right, as 10_characters_A_ceramic.jpg, and how far apart they stand.
const LINEUP := ["genesis", "builder", "correspondent", "townsfolk"]
const LINEUP_SPACING := 1.15
## A cast view's distance and the three-quarter view's turn from the front (degrees).
const CAST_DISTANCE := 3.0
const THREE_QUARTER := 40.0
## Interiors, in each building's own frame (origin on its floor, -Z out of its glass): [eye, target, fov]. The marker
## or interior part a view looks at is read from the scene where it has one (marker()).
const INTERIOR_VIEWS := {
	# 05: down the aisle from the entrance end toward the plinth, the glass on the right (Preview.VIEWS).
	"ref_05_hall_interior": ["builders_hall", Vector3(13.2, 1.62, 0.15), Vector3(-11.0, 1.05, -0.55), 58.0],
	# 07: the wall of pigeonholes over the sorting table (Preview.VIEWS).
	"ref_07_mail_room": ["correspondent_post", Vector3(2.0, 1.5, -2.6), Vector3(-1.3, 2.0, 3.6), 66.0],
	"interior_lodge_window": ["lodge", Vector3(8.4, 1.55, -6.9), Vector3(4.5, 1.4, 0.1), 60.0],
	"interior_lodge_fire": ["lodge", Vector3(1.2, 1.6, -6.2), Vector3(-8.9, 0.9, -0.85), 62.0],
	# The Mason's hall, the Well (DECISIONS 193): in at the door along the bar; the threshold into the well room; from
	# the far end back toward the bar; the well from its door side, leaned over from the Mason's side, and from the
	# gantry above; the loft's boards, the samples.
	"interior_hall_door": ["builders_hall", Vector3(13.3, 1.65, -4.3), Vector3(6.0, 1.15, 0.6), 66.0],
	"interior_hall_threshold": ["builders_hall", Vector3(7.6, 1.65, -3.3), Vector3(-3.0, 0.95, 1.0), 70.0],
	"interior_hall_plinth": ["builders_hall", Vector3(-13.0, 1.65, -3.6), Vector3(10.0, 1.3, 0.6), 66.0],
	"interior_hall_table": ["builders_hall", Vector3(2.6, 1.75, -3.6), Vector3(-2.0, 0.9, 1.0), 56.0],
	"interior_hall_lean": ["builders_hall", Vector3(-1.6, 1.78, -3.4), Vector3(-1.8, 0.7, 1.0), 68.0],
	"interior_hall_map": ["builders_hall", Vector3(-1.6, 5.05, 0.12), Vector3(-2.3, 0.8, -1.3), 72.0],
	"interior_hall_over": ["builders_hall", Vector3(3.6, 1.65, -3.5), Vector3(-3.0, 0.9, 1.3), 62.0],
	"interior_hall_rim": ["builders_hall", Vector3(-0.6, 1.55, 5.3), Vector3(-1.0, 0.9, 4.2), 50.0],
	"interior_hall_boards": ["builders_hall", Vector3(-8.4, 5.3, 4.3), Vector3(-8.4, 4.6, 6.4), 64.0],
	"interior_hall_samples": ["builders_hall", Vector3(-8.7, 1.55, -0.9), Vector3(-11.35, 0.6, 1.9), 60.0],
	# The agent screen on the bar's end wall by the door (DECISIONS 123), from beside its stool.
	"interior_hall_screen": ["builders_hall", Vector3(11.4, 1.65, 0.2), Vector3(14.7, 1.4, 1.5), 64.0],
	"interior_mail_holes": ["correspondent_post", Vector3(0.0, 1.65, -2.2), Vector3(0.0, 2.9, 3.4), 64.0],
	"interior_mail_table": ["correspondent_post", Vector3(2.3, 1.7, -1.9), Vector3(0.0, 0.9, 0.35), 62.0],
	"interior_cliff_map": ["genesis_cliff_house", Vector3(2.0, 1.65, -2.6), Vector3(2.9, 0.76, 1.13), 64.0],
	"interior_cliff_shelves": ["genesis_cliff_house", Vector3(-0.6, 1.6, -2.5), Vector3(-1.9, 1.5, 3.0), 66.0],
	# From the open, level ground south-west of its deck (the slope east of the path rises 3 m over the old eye).
	"lab_front": ["lab", Vector3(-4.4, 1.7, -10.6), Vector3(0.8, 1.7, 0.0), 62.0],
	"interior_lab_board": ["lab", Vector3(0.9, 1.65, -3.0), Vector3(-0.4, 1.55, 3.2), 68.0],
	"interior_lab_board_close": ["lab", Vector3(-1.0, 1.55, 1.05), Vector3(-1.3, 1.6, 3.2), 58.0],
	"interior_lab_screens": ["lab", Vector3(2.6, 1.6, -0.3), Vector3(-4.2, 1.5, -0.75), 62.0],
	# The Workshop: the spur's ground falls from the deck (-0.04) to -0.97 where it leaves the south path,
	# the west boardwalk's deck is 1.04 under the floor at the lodge's side stair and the hall boardwalk's 2.5; the dais
	# is 0.45 over the floor, the chair's eye 1.233 over the dais.
	"ccb_path": ["claude_code", Vector3(0.3, 0.68, -9.6), Vector3(0.0, 1.6, 0.0), 62.0],
	"ccb_approach": ["claude_code", Vector3(-5.74, 0.61, -11.58), Vector3(0.0, 1.5, -1.0), 80.0],
	"ccb_door": ["claude_code", Vector3(0.2, 1.61, -4.6), Vector3(0.0, 1.3, 4.0), 80.0],
	"ccb_hall": ["claude_code", Vector3(0.3, 1.65, -3.5), Vector3(0.0, 1.35, 5.0), 80.0],
	"ccb_seated": ["claude_code", Vector3(0.0, 1.683, 4.419), Vector3(0.0, 1.5, -3.9), 80.0],
	"ccb_seated_screen": ["claude_code", Vector3(0.0, 1.683, 4.419), Vector3(0.0, 1.439, 3.870), 38.0],
	"ccb_back": ["claude_code", Vector3(1.4, 2.1, 4.8), Vector3(-0.3, 1.1, -3.9), 80.0],
	"ccb_board": ["claude_code", Vector3(0.5, 1.62, -2.2), Vector3(-3.3, 1.5, -3.05), 80.0],
	"ccb_west": ["claude_code", Vector3(-4.05, -0.85, 16.07), Vector3(0.0, 1.8, 0.0), 62.0],
	"ccb_flank": ["claude_code", Vector3(-6.28, 0.66, -8.0), Vector3(-4.5, 1.2, 2.0), 80.0],
	"chart_lab_door": ["lab", Vector3(-1.2, 1.65, -3.1), Vector3(0.6, 1.6, 3.2), 72.0],
	"chart_lab_visitor": ["lab", Vector3(0.5, 1.2, -0.62), Vector3(1.6, 1.7, 3.2), 64.0],
	"chart_lab_close": ["lab", Vector3(1.7, 1.6, 1.2), Vector3(2.15, 1.75, 3.2), 60.0],
	"chart_lab_outside": ["lab", Vector3(3.0, 1.7, -7.0), Vector3(0.6, 1.5, 2.0), 62.0],
	# The council hall: the boardwalk's deck is 0.65 m under its floor, the stoa 0.03.
	"council_front": ["council_hall", Vector3(0.6, 1.0, -21.6), Vector3(0.0, 2.6, 0.0), 60.0],
	"interior_council_table": ["council_hall", Vector3(0.0, 1.65, -4.6), Vector3(0.0, 0.9, 1.5), 70.0],
	"interior_council_alcove": ["council_hall", Vector3(6.3, 1.6, -0.6), Vector3(8.0, 0.7, -4.2), 70.0],
	"interior_council_exedra": ["council_hall", Vector3(5.8, 1.6, 0.6), Vector3(8.2, 0.5, 4.3), 68.0],
	"interior_council_reading": ["council_hall", Vector3(-6.0, 1.65, 3.4), Vector3(-9.2, 0.7, -3.9), 70.0],
	"council_stoa_bench": ["council_hall", Vector3(4.5, 1.6, -7.8), Vector3(11.5, 0.6, -7.4), 68.0],
	"interior_council_gallery": ["council_hall", Vector3(-8.6, 1.65, 6.6), Vector3(4.0, 1.2, 9.5), 72.0],
	"interior_council_hearth": ["council_hall", Vector3(-1.2, 1.6, 7.0), Vector3(0.3, 0.9, 12.4), 70.0],
	"interior_council_athens": ["council_hall", Vector3(-3.6, 1.6, 7.2), Vector3(-3.9, 0.7, 12.0), 70.0],
	"interior_council_grant": ["council_hall", Vector3(3.3, 1.6, 7.4), Vector3(3.9, 0.8, 12.2), 70.0],
	"interior_council_rockefeller": ["council_hall", Vector3(10.9, 1.6, 6.9), Vector3(11.4, 0.9, 12.6), 70.0],
	"interior_council_contrarian": ["council_hall", Vector3(-10.9, 1.6, 6.9), Vector3(-11.6, 0.9, 12.3), 70.0],
	"interior_council_toolmaker": ["council_hall", Vector3(-7.2, 1.6, 7.4), Vector3(-7.6, 0.8, 12.4), 70.0],
	"interior_council_deployer": ["council_hall", Vector3(7.0, 1.6, 7.4), Vector3(7.6, 0.9, 12.4), 70.0],
	"interior_council_nietzsche": ["council_hall", Vector3(-9.6, 1.6, 2.6), Vector3(-12.4, 0.9, 3.9), 68.0],
	"council_back": ["council_hall", Vector3(20.0, 2.2, 24.0), Vector3(0.0, 2.8, 4.0), 55.0],
	# The rooms' own views (art_direction.md action 7): the lodge's lounge chair by the glass to the skerries and the
	# post; the hall's chair by the model to the channel and the main island; the post's sorting desk and stool to the
	# jetty and the open sea; Genesis's reading chairs to the fjord.
	"interior_lodge_view": ["lodge", Vector3(-5.6, 1.6, -4.2), Vector3(-2.9, 1.15, -12.0), 62.0],
	"interior_hall_view": ["builders_hall", Vector3(-7.6, 1.6, -3.2), Vector3(-11.4, 1.1, -10.0), 62.0],
	"interior_post_view": ["correspondent_post", Vector3(-0.4, 1.6, -1.2), Vector3(-6.0, 1.15, -3.3), 64.0],
	"interior_cliff_view": ["genesis_cliff_house", Vector3(-1.5, 1.6, 1.7), Vector3(-3.4, 1.1, -6.0), 64.0],
	# The home base: from behind the sofa's end toward the TV and the fire; from the office's door toward the desk and
	# the wall screen (the screens' markers in the shell).
	"interior_home_living": ["lodge", Vector3(7.9, 1.6, 0.85), Vector3(4.7, 1.15, 5.0), 64.0],
	"interior_home_office": ["lodge", Vector3(9.1, 1.6, 6.0), Vector3(1.5, 1.2, 7.45), 66.0],
	# The home decor (2026-10-08): the desk from the chair (the seated eye), the office built-ins at arm's length.
	"home_desk": ["lodge", Vector3(4.78, 1.12, 7.45), Vector3(3.55, 0.76, 7.45), 62.0],
	"home_shelf": ["lodge", Vector3(4.6, 1.45, 7.05), Vector3(4.6, 1.25, 5.7), 48.0],
	# From the desk chair's seated eye (the seat's, 1.2 m up) to the screen: the plain seated view, and with C the view
	# narrowed until the glass fills 86% of the window (WorldScreen.seated_fov()). Nothing may stand in either.
	"home_seated": ["lodge", Vector3(4.8, 1.2, 7.45), Vector3(1.5, 1.45, 7.45), 70.0],
	"home_screen_use": ["lodge", Vector3(4.8, 1.2, 7.45), Vector3(1.5, 1.45, 7.45), 24.5],
	# The living room's antiquities: the marble bust (the scan) on its plinth by the glass, the amphorae between the cabinets.
	"home_bust": ["lodge", Vector3(7.0, 1.55, 2.4), Vector3(9.7, 1.15, 4.7), 52.0],
	"home_amphorae": ["lodge", Vector3(4.8, 2.3, 3.0), Vector3(4.8, 0.55, 0.6), 50.0],
	# The rest of the home, room by room (2026-10-10): the TV from the sofa's seated eye, the console's end by the TV (the bronze horse) close,
	# the living room's inner wall (the cabinets) from the TV, the office's built-ins whole and one bay at arm's length,
	# the reading corner by the west glass.
	"home_sofa": ["lodge", Vector3(4.7, 1.12, 1.85), Vector3(4.7, 1.25, 5.0), 70.0],
	"home_console": ["lodge", Vector3(3.55, 1.15, 3.55), Vector3(2.9, 0.6, 4.8), 52.0],
	"home_living_back": ["lodge", Vector3(4.9, 1.6, 4.4), Vector3(4.9, 1.0, 0.4), 72.0],
	"home_shelves": ["lodge", Vector3(5.6, 1.6, 9.3), Vector3(5.0, 1.3, 5.6), 74.0],
	"home_shelf_close": ["lodge", Vector3(3.3, 1.45, 6.75), Vector3(3.3, 1.2, 5.7), 46.0],
	"home_reading": ["lodge", Vector3(6.3, 1.6, 6.4), Vector3(9.4, 0.9, 8.7), 64.0],
	# The fires, close: the hearth from in front of its bench, the linear fire from beside the armchair.
	"life_hearth": ["lodge", Vector3(-8.9, 1.3, -3.4), Vector3(-8.9, 0.8, -0.85), 58.0],
	"life_home_fire": ["lodge", Vector3(6.9, 1.35, 3.9), Vector3(7.45, 0.75, 5.15), 58.0],
	# Life 3's traces: the mug on the plan chest by the door (scripts/nordic/traces.gd MUG_AT), the lamp on the post's
	# sorting desk by the west glass.
	"life_mug": ["builders_hall", Vector3(13.9, 1.3, 5.5), Vector3(13.4, 1.0, 6.3), 44.0],
	"life_desk_lamp": ["correspondent_post", Vector3(-0.4, 1.6, -0.7), Vector3(-3.0, 0.95, -2.15), 58.0],
	"life_mailman_work": ["correspondent_post", Vector3(0.9, 1.8, -2.9), Vector3(0.3, 1.15, 2.0), 62.0],
	"life_mailman_stamp": ["correspondent_post", Vector3(-0.5, 1.6, -0.3), Vector3(-3.0, 0.95, -2.1), 56.0],
	"life_mailman_glass": ["correspondent_post", Vector3(1.2, 1.7, -6.9), Vector3(-0.2, 1.2, 1.2), 58.0],
	"working_builder": ["builders_hall", Vector3(8.6, 1.7, 3.9), Vector3(5.4, 0.95, 1.4), 62.0],
	"working_genesis": ["genesis_cliff_house", Vector3(4.5, 1.9, -1.45), Vector3(2.75, 0.9, 0.6), 66.0],
	"working_lab": ["lab", Vector3(3.95, 2.3, -3.15), Vector3(-1.2, 1.0, 1.3), 62.0],
	"village_lab_door": ["lab", Vector3(1.6, 1.6, -8.4), Vector3(-0.6, 1.2, -4.0), 52.0],
	"village_busy": ["lab", Vector3(-20.0, 20.0, -32.0), Vector3(-20.0, 0.0, -3.0), 62.0],
}
## Where an interior view's target is a marker of the model (or its interior), by name: [view, marker].
const INTERIOR_MARKERS := {"interior_lodge_window": "WindowScreen", "interior_lodge_fire": "Marker_Fire",
	"interior_home_living": "Marker_Screen_living",
	"interior_home_office": "Marker_Screen_office"}

static var _space: PhysicsDirectSpaceState3D
static var _exclude: Array[RID] = []
static var _found := true

## The views of a group ("all": every group, each view once), in order.
static func names(group: String) -> PackedStringArray:
	var result := PackedStringArray()
	for name: String in VIEWS:
		if group == "all" or (VIEWS[name] as Array).has(group):
			result.append(name)
	if group == "buildings":
		# The Arrival too (the world's slowest view, where a new building's cost shows first: checks.py's budget).
		result = PackedStringArray(["Arrival"]) + building_views()
	return result

static func has(name: String) -> bool:
	return VIEWS.has(name) or _generic(name) != []

# ---- every building and plot, by name (DECISIONS 187) -----------------------------------------------------------
# For any building in the layout and any plot, without a view written for it: what the Mason's new buildings are seen
# and timed from (its look, its before-and-after pictures, the frame budget check). `plot_<n>` stands on the way in to
# Layout.PLOTS[n], looking at it (the same spot before and after a building goes up on it); `building_<label>` is the
# building's place camera (scripts/nordic/places.gd: whole, with what is round it, clear of rock, walls and trees);
# `inside_<label>` its main room's judged view, or from just inside its door, down the room, for one without (the Mason's).

## The generic views of the world as it is: each plot's, then each building's outside and inside view.
static func building_views() -> PackedStringArray:
	var result := PackedStringArray()
	for index in Layout.PLOTS.size():
		result.append("plot_%d" % index)
	for label: String in Layout.BUILDINGS:
		if label != "lodge":
			result.append_array(["building_" + label, "inside_" + label])
	return result

## [kind, label or plot index] for a generic view's name, or [] when it isn't one.
static func _generic(name: String) -> Array:
	if name.begins_with("plot_") and name.trim_prefix("plot_").is_valid_int():
		var index := name.trim_prefix("plot_").to_int()
		return ["plot", index] if index >= 0 and index < Layout.PLOTS.size() else []
	for kind in ["building_", "inside_"]:
		if name.begins_with(kind) and Layout.BUILDINGS.has(name.trim_prefix(kind)):
			return [kind.trim_suffix("_"), name.trim_prefix(kind)]
	return []

## A place camera (scripts/nordic/places.gd) as a view, its floor counted in the view's; {} for none.
static func _placed(seen: Dictionary) -> Dictionary:
	if not seen.is_empty():
		_found = _found and bool(seen.get("floor", true))
	return seen

static func _generic_view(spec: Array, environment: Node3D) -> Dictionary:
	# Outside, the places' own camera (scripts/nordic/places.gd, DECISIONS 245 and 249): at eye level on walkable floor,
	# clear of rock, walls and the trees' crowns. A plot from its way in (the same spot before and after a building goes
	# up on it); a building whole with what is round it, from its front's side and never from its own deck, a building
	# in the wood by its judged front and one on a plot (the Mason's) from its plot's way in.
	if spec[0] == "plot":
		return _placed(Places.plot_camera(spec[1], environment, _exclude))
	var label: String = spec[1]
	var name := Places.building_name(label)
	# A founding building from inside: its judged view of its main room (a doorway is a wall or the stoa for some).
	var judged := Places.view_of(name, "inside" if spec[0] == "inside" else "")
	if judged != "":
		return _resolve(judged, environment)
	if spec[0] == "building":
		return _placed(Places.camera(name, "", 0.0, environment, _exclude))
	var holder := environment.get_node_or_null("Buildings/" + label.to_pascal_case()) as Node3D
	var frame: Transform3D = holder.global_transform if holder else Layout.building_transform(label)
	var size: Vector3 = Layout.BUILDINGS[label]["size"]
	# Inside: just in at the door (the model's Marker_Entrance when it has one), looking to the back of the room.
	var door := Vector3(0.0, 0.0, -size.z * 0.5)
	if holder:
		var found = marker(holder, "Marker_Entrance")
		if found != null:
			door = Vector3(found.x, 0.0, -size.z * 0.5)
	return look(frame * (door + Vector3(0.0, EYE, 0.9)), frame * Vector3(door.x * 0.3, 1.4, size.z * 0.5), 70.0)

# ---- stand-ins --------------------------------------------------------------------------------------------------

## The stand-ins a view needs, added to the scene (free them after the picture): the cast lined up on the lodge's deck
## for the lineup. They are posed bodies for judging the models: nothing reports them.
static func stage(name: String, environment: Node3D) -> Array[Node]:
	var added: Array[Node] = []
	if name == "ref_10_cast":
		var line := lineup_frame()
		for index in LINEUP.size():
			# Left to right as the camera sees them (its right is the frame's -X), each facing it (the frame's -Z, out
			# of the glass).
			var at := line * Vector3(((LINEUP.size() - 1) * 0.5 - index) * LINEUP_SPACING, 0.0, 0.0)
			added.append(stand_in(environment, LINEUP[index], Transform3D(line.basis * Basis(Vector3.UP, PI), at)))
	elif AT_BEAT.has(name):
		var spec: Array = AT_BEAT[name]
		var keeper := at_beat(environment, spec[0], spec[1], spec[2])
		if keeper != null:
			added.append(keeper)
	return added

## Views that show a resident at one of its beats rather than its Stand (art_direction.md action 13: a figure in the
## foreground down Builder's aisle): [place, body, beat index]. The resident itself is moved there for the picture
## and back when the view's staging is freed; it is one of the places it strolls to, idling.
const AT_BEAT := {"ref_05_hall_interior": ["world-workshop", "builder", 3], "interior_hall_door": ["world-workshop", "builder", 3]}

## Moves the resident `body` of `place` to its beat `index` for a picture; returns a node whose freeing puts it back
## (null when the place, the body or the beat is missing).
static func at_beat(environment: Node3D, place: String, body: String, index: int) -> Node:
	var home := environment.get_node_or_null("Places/" + place) as Node3D
	if home == null:
		home = environment.get_parent().get_node_or_null("Places/" + place) as Node3D if environment.get_parent() else null
	var resident := home.get_node_or_null(body) as Node3D if home else null
	var beat := home.get_node_or_null("Beats/Spot%d" % index) as Node3D if home else null
	if resident == null or beat == null:
		return null
	var was := resident.global_transform
	var at := beat.global_transform
	# On the floor under the beat (a walker stands on the navigation mesh; a beat's marker on the rock's height).
	var ray := PhysicsRayQueryParameters3D.create(at.origin + Vector3.UP * 2.5, at.origin + Vector3.DOWN * 3.0)
	var hit := environment.get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		at.origin.y = hit["position"].y
	resident.global_transform = at
	var keeper := Node.new()
	keeper.name = "AtBeat_" + body
	keeper.tree_exiting.connect(func():
		if is_instance_valid(resident):
			resident.global_transform = was)
	environment.add_child(keeper)
	return keeper

## A Nordic body for a picture (scripts/contractor.gd with the Nordic set), posed in its idle, no nameplate.
static func stand_in(environment: Node3D, who: String, xform: Transform3D) -> Node3D:
	var entry: Dictionary = Characters.WHO[who]
	var body := Contractor.new()
	body.show_nameplate = false
	body.build(entry["record"], Color(entry["accent"]))
	body.name = "StandIn_" + who
	environment.add_child(body)
	body.global_transform = xform
	body.pose("idle", 0.8)
	return body

## The lineup's frame on the lodge's front deck: its origin where the middle figure stands, on the deck's floor, toward
## its south end (clear of the deck's furniture, scripts/nordic/outdoor_props.gd) and nearer the edge than the glass;
## the deck's own axes (x along the front, -z out of the glass, where the camera stands).
static func lineup_frame() -> Transform3D:
	var deck: Dictionary = Layout.anchors()["homes"]["lodge"]["decks"][0]
	var xform: Transform3D = deck["transform"]
	var size: Vector2 = deck["size"]
	return xform.translated_local(Vector3(size.x * 0.365, 0.0, -size.y * 0.16))

# ---- resolving a view -------------------------------------------------------------------------------------------

## The camera for a view, in the scene as it is now (see the header). `exclude`: colliders the floor rays pass through
## (the player's capsule). An unknown name gives {}.
static func resolve(name: String, environment: Node3D, exclude: Array[RID] = []) -> Dictionary:
	if not has(name):
		return {}
	_space = environment.get_world_3d().direct_space_state
	_exclude = exclude
	_found = true
	var generic := _generic(name)
	var view := _generic_view(generic, environment) if generic != [] else _resolve(name, environment)
	if view.is_empty():
		return {}
	view.merge({"haze": true, "light": LIGHTS.get(name, ""), "ortho": 0.0}, false)
	view["floor"] = _found
	return view

static func _resolve(name: String, environment: Node3D) -> Dictionary:
	var a := Layout.anchors()
	var homes: Dictionary = a["homes"]
	if (VIEWS[name] as Array).has("views"):
		var baked := environment.get_node_or_null("Viewpoints/" + name) as Camera3D
		if baked == null:
			return {}
		return {"transform": baked.global_transform, "fov": baked.fov, "camera": baked,
			"ortho": baked.size if baked.projection == Camera3D.PROJECTION_ORTHOGONAL else 0.0}
	if INTERIOR_VIEWS.has(name):
		return interior(name, environment)
	if name.begins_with("cast_"):
		return cast(name, environment)
	if name.begins_with("plate_"):
		return plate(name, environment)
	match name:
		"ref_01_plan":
			return plan()
		"ref_02_overview":
			# 02: from high over the sea south-south-east of the main island, the fjord and its cliff running away
			# north on the left, the skerries on the right, the horizon just in frame.
			return orbit(centre_of_homes(), 158.0, 21.0, 140.0, 52.0)
		"ref_03_lodge_deck":
			# 03: on the lodge's deck by its glass, looking north-east along the front, out over the boardwalks and
			# skerries to the post.
			var lodge: Transform3D = homes["lodge"]["frame"]
			var eye := stand(lodge * Vector3(9.0, 0.0, -9.2))
			var facing: float = Layout.BUILDINGS["lodge"]["facing"]
			return look(eye, eye + bearing(facing - 58.0) * 40.0 + Vector3(0, -4.0, 0), 56.0)
		"home_exterior":
			# The home base from the west boardwalk where it rounds the house: the private wing's south glass, its
			# roof reaching out west over the office, the main wing beyond.
			var lodge: Transform3D = homes["lodge"]["frame"]
			var eye := stand(nearest_on(way("west"), lodge * Vector3(13.5, 0.0, 12.5)))
			return look(eye, lodge * Vector3(5.0, 1.3, 6.5), 64.0)
		"home_courtyard":
			# From the courtyard's open west end between the wings, looking in: the office's fin and glass on the right,
			# the back wing's glass on the left, the living room glowing through its courtyard glass.
			var lodge: Transform3D = homes["lodge"]["frame"]
			var at := lodge * Vector3(-0.6, 0.0, 12.5)
			var eye := stand(Vector3(at.x, NAN, at.z))
			return look(eye, lodge * Vector3(-0.2, 0.6, 1.5), 68.0)
		"ref_04_hall_exterior":
			# 04: from the hall's boardwalk on its way to the steps, the boardwalk running on from the lower left: a
			# three-quarter view down the glass front (not frontal, art_direction.md action 3), the falls behind the
			# veil of mist over the roof (mist.gd HALL_VEIL), the cliff house high on the right.
			var hall: Transform3D = homes["builders_hall"]["frame"]
			var eye := stand(along(way("hall"), 11.0))
			return level(eye, hall.origin + Vector3(-1.0, 0.0, -2.0), 60.0, 0.16)
		"ref_06_jetty":
			# 06: coming in to the post along its boardwalk, the post at the left edge as a frame (not the camera in its
			# glass corner), the jetty's lamps running out east to the boat on the right third.
			var post_way := way("post")
			var eye := stand(along(post_way, length(post_way) - 13.0))
			var jetty: Transform3D = a["jetty"]
			return level(eye, jetty.origin + bearing(Layout.JETTY["facing"]) * 6.0, 58.0, 0.05)
		"ref_08_glass_room_site":
			# 08: the bare read-only skerry (nothing is built until a read-only agent exists): low on its rock, looking
			# back west over the water to the lodge, the hall and the falls.
			var islet := island("readonly")
			var centre := Vector3(islet["centre"].x, NAN, islet["centre"].y)
			var hall: Vector3 = homes["builders_hall"]["frame"].origin
			var eye := stand(centre + bearing(140.0) * float(islet["radii"].x) * 0.5, EYE)
			var toward := _flat(hall - eye).normalized().rotated(Vector3.UP, deg_to_rad(-14.0))
			return look(eye, eye + toward * 40.0 + Vector3(0, -2.5, 0), 62.0)
		"vista_arrival":
			# Arriving on the lodge's deck: the deck a low foreground, the lanterns of the east boardwalk leading out
			# over the water to the post on the right third, the skerries and the open sea.
			var eye := arrival(environment)
			return level(eye, Vector3(4.0, NAN, -27.0), 62.0, 0.13)
		"vista_deck_corner":
			# The lodge's deck at its south-east corner, where the deck turns: the lit room's glass corner on the right,
			# across the water Builder's hall and the falls.
			var eye := stand(arrival(environment) + Vector3(1.5, -EYE, 4.5))
			return level(eye, homes["builders_hall"]["frame"].origin + Vector3(0.0, 0.0, -14.0), 56.0, 0.1)
		"vista_junction":
			# The east boardwalk's junction, where the ways to the post and the draft islet part: looking back west over
			# the water at the lodge glowing on its island, the cliff, the falls and the cliff house above it.
			var junction: Vector3 = way("east")[2]
			var eye := stand(junction + Vector3(4.0, 0.0, 2.5))
			return level(eye, homes["lodge"]["frame"].origin + Vector3(-25.0, 0.0, -2.0), 54.0, 0.14)
		"vista_hall":
			# Builder's hall from its boardwalk as it comes to the steps (04): a three-quarter view down the glass front,
			# the falls fading into the veil of mist behind the roof, the cliff house high on the right.
			var hall: Transform3D = homes["builders_hall"]["frame"]
			var eye := stand(along(way("hall"), 17.0))
			return level(eye, hall.origin + Vector3(-3.0, 0.0, -4.0), 60.0, 0.17)
		"vista_landing":
			# Crossing the channel to the landing on the west boardwalk: the cliff, the stair cut into it and the cliff
			# house's lit window high on the face, the landing's rail at the bottom for the scale.
			var west := way("west")
			var eye := stand(along(west, length(west) - 16.0))
			return level(eye, homes["genesis_cliff_house"]["frame"].origin, 60.0, 0.3)
		"vista_jetty_end":
			# The jetty's end by the boat, looking back west: the post, the boardwalk to the lodge and the cliff beyond.
			var jetty: Transform3D = a["jetty"]
			var eye := stand(jetty.origin + bearing(Layout.JETTY["facing"]) * 5.0)
			return level(eye, homes["lodge"]["frame"].origin, 56.0, 0.08)
		"route_lodge_post":
			return walk(join(way("east"), way("post")), 4.0, 26.0)
		"route_post_draft":
			return walk(join(reverse(way("post")), way("draft")), 3.0, 26.0)
		"route_lodge_hall":
			return walk(join(way("west").slice(0, 4), way("hall")), 3.0, 26.0)
		"route_hall_landing":
			var back := reverse(way("hall"))
			var west := way("west")
			var on := PackedVector3Array(back)
			on.append(west[west.size() - 1])
			return walk(on, length(back) + 3.0, 24.0)
		"route_stair_foot":
			# On the landing a little off the foot of the stair, looking up its first flight as it climbs along the
			# face, cut into it (Layout.stair_way()).
			var way: Array = Layout.stair_way()
			var foot: Vector3 = way[1]
			var eye := stand(foot + Vector3(5.5, 0.0, -1.5))
			return look(eye, way[2] + Vector3(0, 1.5, 0), 70.0)
		"route_stair_mid":
			# At the first turn, the head of the first flight, looking on up the second as it climbs back along the face.
			var way: Array = Layout.stair_way()
			var eye := stand(way[2])
			return look(eye, way[4] + Vector3(0, 1.5, 0), 74.0)
		"route_terrace_out":
			# On the cliff house's terrace, toward its north end by the rail (Genesis stands before the glass), looking
			# out over the islands to the lodge.
			var house: Transform3D = homes["genesis_cliff_house"]["frame"]
			var eye := stand(house * Vector3(-3.2, 0.0, -5.4))
			return look(eye, homes["lodge"]["frame"].origin + Vector3(0, 6.0, 0), 66.0)
		"route_lodge_plot_north":
			return walk(path("north"), 3.0, 24.0)
		"route_lodge_plot_south":
			return walk(path("south"), 2.0, 20.0)
		"route_jetty_post":
			# From the jetty's end by the boat, back along it to the post.
			var jetty: Transform3D = a["jetty"]
			var eye := stand(jetty.origin + bearing(Layout.JETTY["facing"]) * 4.0)
			var door: Transform3D = homes["correspondent_post"]["markers"]["Marker_Entrance"]
			return look(eye, door.origin + Vector3(0, 1.4, 0), 66.0)
		"sky_lodge_deck":
			# From the lodge's deck by its glass (where 03 stands), turned toward the sky display over the skerries.
			var lodge: Transform3D = homes["lodge"]["frame"]
			return sky(stand(lodge * Vector3(9.0, 0.0, -9.2)), 66.0)
		"sky_jetty":
			# From the jetty's end by the boat, out to sea under the display.
			var jetty: Transform3D = a["jetty"]
			return sky(stand(jetty.origin + bearing(Layout.JETTY["facing"]) * 4.0), 66.0)
		"sky_cliff_terrace":
			# From the cliff house's terrace, the farthest place from it, over the islands.
			var house: Transform3D = homes["genesis_cliff_house"]["frame"]
			return sky(stand(house * Vector3(-3.2, 0.0, -5.4)), 66.0)
		"detail_concrete":
			return concrete(environment)
		"detail_deck":
			# Beside a boardwalk over open water: the deck's edge, its boards and a post into the sea.
			var route := way("post")
			var at := along(route, length(route) * 0.4)
			var side := sideways(route, length(route) * 0.4)
			var eye := at + side * 2.6 + Vector3(0, 0.4, 0)
			return look(eye, at + side * Layout.DECK_WIDTH * 0.5 + Vector3(0, -0.7, 0), 62.0)
		"detail_shore":
			return shore()
		"detail_plunge_pool":
			# The foot of the falls, where it pours into its pool, from a few metres out.
			var foot: Vector3 = Layout.FALLS_FOOT
			var out: Vector3 = (homes["builders_hall"]["frame"].origin - foot) * Vector3(1, 0, 1)
			var eye := foot + out.normalized() * 6.0 + Vector3(0, 2.0, 0)
			return look(eye, foot + Vector3(0, 1.4, 0), 66.0)
		"detail_heather":
			return plant(environment, "heather", 1.2, 0.9, 58.0)
		"grass_tussock":
			return ground_cover(environment, GRASSES, GRASSES, 1.6, 1.0, 55.0, 0.15, 2.0)
		"grass_heath":
			return ground_cover(environment, ["heather"], HEATH + GRASSES + ["lingonberry"], 2.2, EYE, 55.0)
		"grass_bilberry":
			return ground_cover(environment, ["bilberry"], ["bilberry", "fern", "lingonberry"], 2.0, EYE, 55.0)
		"grass_juniper":
			return ground_cover(environment, ["juniper"], ["juniper", "heather"] + GRASSES, 3.0, EYE, 55.0, 0.6)
		"grass_heath_mid":
			return ground_cover(environment, HEATH, HEATH + GRASSES + ["juniper"], 10.0, EYE, 50.0, 0.1, 7.0)
		"grass_shore_mid":
			return ground_cover(environment, GRASSES, GRASSES + HEATH, 8.0, EYE, 50.0, 0.1, 5.0)
		"ground_boulder_near":
			return boulder(environment, 3.0, 5.0, 50.0)
		"ground_boulder_mid":
			return boulder(environment, 9.0, 14.0, 50.0)
		"ground_granite":
			# The bare read-only skerry at one's feet: ice-worn granite, lichen, its joints.
			var islet := island("readonly")
			var centre := Vector3(islet["centre"].x, NAN, islet["centre"].y)
			var eye := stand(centre + bearing(200.0) * 3.0)
			var ahead := eye + bearing(20.0) * 3.2
			return look(eye, Vector3(ahead.x, eye.y - 1.65, ahead.z), 60.0)
		"ground_granite_far":
			# The same skerry's back from the lodge's east boardwalk: whalebacks at 15 to 30 m.
			var islet := island("readonly")
			var centre := Vector3(islet["centre"].x, NAN, islet["centre"].y)
			var eye := stand(nearest_on(way("east"), centre))
			return look(eye, stand(centre, 0.0), 50.0)
		"ground_forest":
			# The forest floor under a pine or spruce beside the north path: its needles, twigs and cones, from the path.
			var route := path("north")
			var best := Vector3.INF
			var eye := Vector3.ZERO
			for along_at in [6.0, 9.0, 12.0, 15.0, 18.0]:
				var on := stand(along(route, along_at))
				for variant in ["pine_old_a", "pine_old_b", "spruce_tall_a", "spruce_tall_b", "spruce_mid", "pine_broad"]:
					for trunk: Vector3 in instances(environment, variant):
						var d := _flat(trunk - on).length()
						if d > 3.0 and d < 7.0 and d < _flat(best - on).length():
							best = trunk
							eye = on
			if best == Vector3.INF:
				_found = false
				return look(stand(along(route, 9.0)), stand(along(route, 12.0), 0.0), 60.0)
			var toward := _flat(eye - best).normalized()
			return look(eye, stand(best + toward * 1.4, 0.0), 60.0)
		"ground_path":
			# The north path's gravel, a few paces ahead.
			var route := path("north")
			var eye := stand(along(route, 6.0))
			var target := stand(along(route, 9.5), 0.0)
			return look(eye, target, 60.0)
		"ground_cliff":
			# The fjord's wall from the landing's west edge, a few metres off its face.
			var at := Vector3(Layout.LANDING.position.x + 1.5, NAN, Layout.LANDING.get_center().y - 4.0)
			var eye := stand(at)
			var wall := Vector3(Fjord.foot(at.z), eye.y + 1.5, at.z)
			return look(eye, wall, 62.0)
		"ground_scree":
			# The biggest scree cone at the wall's foot within reach of the landing (Fjord's features), from its toe.
			var best := [Layout.LANDING.position.y - 9.0, 1.0, 0.0]
			for cone: Array in Fjord.features()["cones"]:
				if absf(float(cone[0]) - Layout.LANDING.get_center().y) < 90.0 and float(cone[2]) > float(best[2]):
					best = cone
			var z: float = best[0]
			var foot := Fjord.column(z).face_x(Fjord.scree(z))
			var toe := foot + Fjord.scree(z) / 0.78
			var eye := stand(Vector3(toe + 4.0, NAN, z + 3.0))
			return look(eye, stand(Vector3(toe - 1.5, NAN, z), 0.2), 64.0)
		"ground_shore_mid":
			# A shore cluster across a channel: the hall's island from the west boardwalk.
			var route := way("hall")
			var on := along(route, length(route) * 0.45)
			var hall: Vector3 = Layout.anchors()["homes"]["builders_hall"]["frame"].origin * Vector3(1, 0, 1)
			var toward := _flat(hall - on).normalized()
			var eye := stand(on)
			return look(eye, eye + toward * 12.0 + Vector3(0, -1.9, 0), 58.0)
		"detail_pine":
			return tree(environment)
		"trees_trunk":
			return trunk(environment)
		"trees_crown":
			return crown(environment)
		"trees_stand":
			return stand_view(environment)
		"trees_floor":
			return forest_floor(environment)
		"detail_window":
			# The lodge's glass from its deck, the living room behind it.
			var lodge: Transform3D = homes["lodge"]["frame"]
			var eye := lodge * Vector3(1.6, 1.55, -9.7)
			return look(eye, lodge * Vector3(-1.2, 1.25, -6.2), 58.0)
		"detail_lamp":
			return lamp(environment)
		"life_prints":
			# Down the post's boardwalk's first leg, the boards ahead.
			var route := way("post")
			var eye := stand(along(route, 1.0))
			return look(eye, along(route, 9.0) + Vector3(0, -0.4, 0), 60.0)
		"life_spray":
			# The easternmost skerry's seaward rock, where the swell comes in from the open sea.
			var rocks: Array = load("res://scripts/nordic/spray.gd").shore_points()
			var rock: Vector3 = rocks[0]
			for candidate: Vector3 in rocks:
				if candidate.x > rock.x:
					rock = candidate
			var toward := Vector3(Wind.SWELL_FROM.x, 0.0, Wind.SWELL_FROM.y).normalized()
			var side := toward.cross(Vector3.UP)
			# From off the water along the shore (a placed eye, as the boat's view), the rock's seaward edge side on.
			var eye := rock + side * 16.0 + toward * 3.0 + Vector3(0, 2.2, 0)
			return look(eye, rock + Vector3(0, 1.2, 0), 50.0)
		"life_eiders":
			var raft: Vector3 = load("res://scripts/nordic/sea_life.gd").EIDER_SPOTS[0]
			var eye := stand(Vector3(27.5, NAN, -10.5))
			return look(eye, raft + Vector3(0, 0.3, 0), 34.0)
		"life_notice":
			return walk_up(environment.get_node_or_null("Places/world-workshop/builder") as Node3D)
		"life_notice_post":
			return walk_up(environment.get_node_or_null("Places/correspondence/correspondent") as Node3D)
		"life_boat":
			# The boat alongside the jetty and its lines, from a little off the water by it (the jetty is grant
			# architecture, so the eye is placed, not stood on it).
			var jetty: Transform3D = Transform3D(Layout.facing_basis(Layout.JETTY["facing"]), Layout.JETTY["at"])
			return look(jetty * Vector3(7.5, 1.4, 1.0), jetty * Vector3(2.4, -0.4, -6.0), 52.0)
		"detail_deck_glow":
			# The owner's grain report (DECISIONS 113): on the lodge's deck behind the lounge set, looking down at the wet
			# boards toward the glass, where the rooms' light falls out onto them.
			var lodge: Transform3D = homes["lodge"]["frame"]
			return look(lodge * Vector3(-4.9, 1.6, -13.4), lodge * Vector3(-5.6, -0.3, -10.6), 66.0)
		"ref_10_cast":
			# The cast lined up on the lodge's deck (stage()), front on, the lodge's glass behind them: from a little
			# off the deck's edge, at the deck's height.
			var frame := lineup_frame()
			return look(frame * Vector3(0.0, 1.15, -5.8), frame * Vector3(0.0, 1.05, 0.0), 40.0)
	return {}

# ---- kinds of view ------------------------------------------------------------------------------------------------

## About `distance` metres in front of `body` (or as near its front as is open), at eye level, looking at its head: where
## tools/film_view.gd --walk starts walking up to it.
static func walk_up(body: Node3D, distance: float = 6.5) -> Dictionary:
	if body == null:
		return {}
	var head := body.global_position + Vector3(0, 1.5, 0)
	var ahead := body.global_basis.z
	ahead = Vector3(ahead.x, 0.0, ahead.z).normalized()
	for reach: float in [distance, distance * 0.75, distance * 0.6]:
		for turn: float in [0.0, 25.0, -25.0, 50.0, -50.0, 75.0, -75.0, 100.0, -100.0, 135.0, -135.0, 180.0]:
			var way := ahead.rotated(Vector3.UP, deg_to_rad(turn))
			var eye := stand(body.global_position + way * reach + Vector3(0, 0.5, 0))
			# On the floor it stands on (the same room or deck), with nothing between.
			if _found and absf(eye.y - EYE - body.global_position.y) < 0.3 and _ray(head, eye).is_empty() \
					and _ray(eye, eye - way * 1.0).is_empty():
				return look(eye, head, 60.0)
			_found = true
	_found = false
	return look(stand(body.global_position + ahead * distance + Vector3(0, 0.5, 0)), head, 60.0)

## Looking from `eye` toward the sky display, a little above the horizon, so the display stands in the frame's upper
## part over the water and the islands.
static func sky(eye: Vector3, fov: float) -> Dictionary:
	var display: Vector3 = Layout.anchors()["sky_display"].origin
	var out := _flat(display - eye)
	return look(eye, eye + out.normalized() * 100.0 + Vector3(0, 100.0 * tan(deg_to_rad(5.0)), 0), fov)

## A level camera at `eye` turned toward `target` (its height ignored), its lens shifted up by `shift` of the frame's
## height (tools/shot.gd draws it with a shifted frustum), as an architectural photographer keeps verticals parallel.
static func level(eye: Vector3, target: Vector3, fov: float, shift: float) -> Dictionary:
	var view := look(eye, Vector3(target.x, eye.y, target.z), fov)
	view["shift"] = shift
	return view

## The player's eye arriving (the baked Arrival view's place, on the lodge's deck).
static func arrival(environment: Node3D) -> Vector3:
	var baked := environment.get_node_or_null("Viewpoints/Arrival") as Node3D
	if baked != null:
		return baked.global_position
	var at: Vector2 = Layout.PLACES[0]["arrival"]
	return stand(Vector3(at.x, NAN, at.y))

static func look(eye: Vector3, target: Vector3, fov: float, up := Vector3.UP) -> Dictionary:
	return {"transform": Transform3D(Basis.looking_at(target - eye, up), eye), "fov": fov}

## A camera `distance` metres from `target` (horizontally), from the bearing given (degrees: 0 north, 90 east), looking
## down at it by `pitch` degrees.
static func orbit(target: Vector3, from_bearing: float, pitch: float, distance: float, fov: float) -> Dictionary:
	var eye := target + bearing(from_bearing) * distance + Vector3(0, distance * tan(deg_to_rad(pitch)), 0)
	return look(eye, target, fov)

## Straight down, north up, orthographic, framing every place, the plots, the ledge, the landing and the grant pieces
## with a margin, without the air between (01).
static func plan() -> Dictionary:
	var a := Layout.anchors()
	var points: Array[Vector3] = [a["jetty"].origin, a["boat"].origin, a["mast"].origin]
	for home: Dictionary in a["homes"].values():
		points.append((home["frame"] as Transform3D).origin)
	for area: Dictionary in [a["landing"], a["ledge"], a["draft"]] + a["plots"]:
		var size: Vector2 = area["size"]
		for corner in [Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, 0.5)]:
			points.append((area["transform"] as Transform3D) * (corner * Vector3(size.x, 0, size.y)))
	var box := Rect2(Vector2(points[0].x, points[0].z), Vector2.ZERO)
	for point in points:
		box = box.expand(Vector2(point.x, point.z))
	box = box.grow(14.0)
	var centre := box.get_center()
	var view := look(Vector3(centre.x, 220.0, centre.y), Vector3(centre.x, 0.0, centre.y), 40.0, Vector3.FORWARD)
	view["ortho"] = maxf(box.size.y, box.size.x * 9.0 / 16.0)
	view["haze"] = false
	return view

## The middle of the homes and the draft islet, at sea level.
static func centre_of_homes() -> Vector3:
	var sum := Vector3.ZERO
	var homes: Dictionary = Layout.anchors()["homes"]
	for home: Dictionary in homes.values():
		sum += (home["frame"] as Transform3D).origin
	sum += Layout.anchors()["draft"]["transform"].origin
	sum /= homes.size() + 1
	return Vector3(sum.x, 0.0, sum.z)

## Eye level along a way: standing `at` metres along it, looking at the point `ahead` metres further on.
static func walk(points: PackedVector3Array, at: float, ahead: float, fov := 70.0) -> Dictionary:
	var eye := stand(along(points, at))
	var target := stand(along(points, at + ahead)) + Vector3(0, -0.3, 0)
	return look(eye, target, fov)

static func interior(name: String, environment: Node3D) -> Dictionary:
	var spec: Array = INTERIOR_VIEWS[name]
	var building: String = spec[0]
	var holder := environment.get_node_or_null("Buildings/" + building.to_pascal_case()) as Node3D
	var frame: Transform3D = holder.global_transform if holder else Layout.anchors()["homes"][building]["frame"]
	var target: Vector3 = spec[2]
	if INTERIOR_MARKERS.has(name) and holder:
		var found = marker(holder, INTERIOR_MARKERS[name])
		if found != null:
			target = Vector3(found.x, target.y if name != "interior_lodge_window" else found.y, found.z)
	return look(frame * (spec[1] as Vector3), frame * target, spec[3])

## A marker (or a mesh's middle) of a building's model or interior, by name, in the building's frame; null if none.
static func marker(holder: Node3D, marker_name: String) -> Variant:
	var node := holder.find_child(marker_name, true, false) as Node3D
	if node == null:
		return null
	var at := node.global_position
	if node is MeshInstance3D:
		at = node.global_transform * (node as MeshInstance3D).get_aabb().get_center()
	return holder.global_transform.affine_inverse() * at

## A character at CAST_DISTANCE, front on or three-quarter, at its face's height.
static func cast(name: String, environment: Node3D) -> Dictionary:
	var who := name.trim_prefix("cast_").trim_suffix("_front").trim_suffix("_three_quarter")
	var body: Node3D
	if CAST.has(who):
		body = environment.get_node_or_null("Places/%s/%s" % CAST[who])
	var xform := body.global_transform if body else Transform3D.IDENTITY
	var height: float = body.get("height") if body and body.get("height") else 1.7
	var front := (xform.basis.z * Vector3(1, 0, 1)).normalized()
	if name.ends_with("_three_quarter"):
		front = front.rotated(Vector3.UP, deg_to_rad(THREE_QUARTER))
	var middle := xform.origin + Vector3(0, height * 0.58, 0)
	var fov := rad_to_deg(2.0 * atan(maxf(height, 1.2) * 0.62 / CAST_DISTANCE))
	return look(middle + front * CAST_DISTANCE, middle, fov)

## A character's nameplate seen from eye level, `distance` metres out in front of it (a 75 degree view, as the game's).
static func plate(name: String, environment: Node3D) -> Dictionary:
	var parts := name.trim_prefix("plate_").split("_")
	var distance := float(parts[1].trim_suffix("m"))
	var shown := cast("cast_%s_front" % parts[0], environment)
	var xform: Transform3D = shown["transform"]
	var middle := xform.origin - xform.basis.z * CAST_DISTANCE  # The cast view looks at its middle.
	var front := Vector3(xform.basis.z.x, 0.0, xform.basis.z.z).normalized()
	var base := middle - Vector3(0, 1.0, 0)  # About where its feet stand.
	return look(base + front * distance + Vector3(0, EYE, 0), base + Vector3(0, 1.9, 0), 75.0)

## The largest outward face of board-formed concrete on a home's shell (the lodge's first, where you arrive), from a
## couple of metres out at eye level.
static func concrete(environment: Node3D) -> Dictionary:
	var best := {}
	for building in ["lodge", "builders_hall", "correspondent_post", "genesis_cliff_house"]:
		var holder := environment.get_node_or_null("Buildings/%s/Model" % building.to_pascal_case()) as Node3D
		if holder == null:
			continue
		var middle := (holder.get_parent() as Node3D).global_position
		for shell: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
			for surface in shell.mesh.get_surface_count():
				var material := shell.get_active_material(surface)
				if material == null or not material.resource_name.contains("concrete") or material.resource_name.contains("floor"):
					continue
				for face: Dictionary in _faces(shell, surface, middle):
					if face["area"] > float(best.get("area", 0.0)) and _wall_clear(face):
						best = face
		if float(best.get("area", 0.0)) >= 6.0:
			break
	if best.is_empty():
		var lodge: Transform3D = Layout.anchors()["homes"]["lodge"]["frame"]
		return look(lodge * Vector3(0, 1.6, -11.0), lodge * Vector3(0, 1.4, -8.0), 60.0)
	var normal: Vector3 = best["normal"]
	var at: Vector3 = best["centre"]
	var eye := at + normal * 2.0 + normal.cross(Vector3.UP) * 0.8
	return look(eye, at, 58.0)

## A shell surface's vertical faces looking away from its building, merged by plane: {centre (at eye height over the
## plane's foot), normal, area}.
static func _faces(shell: MeshInstance3D, surface: int, middle: Vector3) -> Array:
	var arrays := shell.mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var count := indices.size() if indices.size() > 0 else vertices.size()
	var planes := {}
	var xform := shell.global_transform
	for t in range(0, count - 2, 3):
		var p := [xform * vertices[indices[t] if indices.size() else t], xform * vertices[indices[t + 1] if indices.size() else t + 1],
			xform * vertices[indices[t + 2] if indices.size() else t + 2]]
		var cross: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
		var area := cross.length() * 0.5
		if area < 0.05:
			continue
		var normal := -cross.normalized()  # Godot's front faces wind clockwise
		var centre: Vector3 = (p[0] + p[1] + p[2]) / 3.0
		if absf(normal.y) > 0.15:
			continue
		if normal.dot((centre - middle) * Vector3(1, 0, 1)) < 0.0:
			normal = -normal
		var key := "%d,%d,%d" % [roundi(normal.x * 20.0), roundi(normal.z * 20.0), roundi(normal.dot(centre) * 4.0)]
		var plane: Dictionary = planes.get(key, {"normal": normal, "area": 0.0, "sum": Vector3.ZERO, "low": INF})
		plane["area"] += area
		plane["sum"] += centre * area
		plane["low"] = minf(plane["low"], minf(p[0].y, minf(p[1].y, p[2].y)))
		planes[key] = plane
	var faces := []
	for plane: Dictionary in planes.values():
		var centre: Vector3 = plane["sum"] / plane["area"]
		faces.append({"normal": plane["normal"], "area": plane["area"], "centre": Vector3(centre.x, maxf(plane["low"], 0.0) + 1.5, centre.z)})
	return faces

## Whether a wall can be seen from where its view stands: ground under the eye, and the wall the first thing in the way.
static func _wall_clear(face: Dictionary) -> bool:
	var at: Vector3 = face["centre"]
	var normal: Vector3 = face["normal"]
	var eye := at + normal * 2.0
	var ground := floor_at(eye, 1.0, 4.0)
	if is_nan(ground) or eye.y - ground > 2.6:
		return false
	var hit := _ray(eye, at - normal * 0.2)
	return not hit.is_empty() and (hit["position"] as Vector3).distance_to(at) < 0.8

## The shore of the hall's island beside its boardwalk (the first rock found going from the boardwalk toward the
## island), seen from the deck's edge, crouching.
static func shore() -> Dictionary:
	var route := way("hall")
	var on := along(route, length(route) * 0.45)
	var start := on * Vector3(1, 0, 1)
	var hall: Vector3 = Layout.anchors()["homes"]["builders_hall"]["frame"].origin * Vector3(1, 0, 1)
	var toward := (hall - start).normalized()
	var at := start + toward * (Layout.DECK_WIDTH * 0.5 + 0.4)
	for step in 80:
		var ground := floor_at(Vector3(at.x, 12.0, at.z), 0.0, 20.0)
		if not is_nan(ground) and ground > 0.05:
			at.y = ground
			break
		at += toward * 0.25
	var eye := stand(on + toward * (Layout.DECK_WIDTH * 0.5 - 0.3), 1.0)
	return look(eye, Vector3(at.x, maxf(at.y, 0.0) + 0.1, at.z) + toward * 0.8, 62.0)

## The biggest loose rock with a collider that stands `near` to `far` metres from a boardwalk (Rocks/Colliders: hulls in
## world space; the boardwalks keep the flora off them, so nothing stands between), seen from the boardwalk's nearest
## point at eye height.
static func boulder(environment: Node3D, near: float, far: float, fov: float) -> Dictionary:
	# Only a rock seen clear from the boardwalk: the first thing on the line to it is the rock itself. From the nearest
	# point of the boardwalk first; then from a few steps either way along it (another rock or a rise in the ground can
	# stand between a boulder and that one point); then a little nearer or farther than asked.
	for trial: Array in [[near, far, [0.0]], [near, far, [-3.0, 3.0, -6.0, 6.0]], [near * 0.75, far * 1.4, [0.0, -3.0, 3.0]]]:
		for candidate: Array in boulders(environment, trial[0], trial[1]):
			for step: float in trial[2]:
				var at := stepped(PackedVector3Array(candidate[4]), candidate[2], step)
				if step != 0.0 and is_nan(floor_at(at, 1.2, 6.0)):
					continue  # off the deck there (over the water past a turn)
				var eye := stand(at)
				var target: Vector3 = candidate[1]
				var hit := _ray(eye, target)
				if not hit.is_empty() and hit["collider"] == candidate[3]:
					return look(eye, target + Vector3(0, -0.1, 0), fov)
	_found = false
	return look(Vector3(0, 5, 0), Vector3(0, 0, 10), fov)

## The boulders between `near` and `far` metres from a boardwalk, biggest first: [size, centre, the nearest point of
## the boardwalk, its collider, the boardwalk's points].
static func boulders(environment: Node3D, near: float, far: float) -> Array:
	var candidates: Array = []
	var colliders := environment.get_node_or_null("Rocks/Colliders")
	var routes: Array = (Layout.anchors()["boardwalks"] as Dictionary).values()
	if colliders != null:
		for body in colliders.get_children():
			var shape := body.get_child(0) as CollisionShape3D
			if shape == null or not (shape.shape is ConvexPolygonShape3D):
				continue
			var points := (shape.shape as ConvexPolygonShape3D).points
			var box := AABB(points[0], Vector3.ZERO)
			for p in points:
				box = box.expand(p)
			var centre := box.get_center()
			if box.end.y < 0.8 or box.size.y > 2.4:
				continue
			for route: Array in routes:
				var on := nearest_on(PackedVector3Array(route), centre)
				var d := _flat(on - centre).length()
				if d >= near and d <= far:
					candidates.append([box.size.length(), centre + Vector3(0, box.size.y * 0.3, 0), on, body, route])
	candidates.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	return candidates

## A plant of a kind from the flora's placements, where it grows thickest near the lodge, from `distance` metres off
## and `height` up.
static func plant(environment: Node3D, variant: String, distance: float, height: float, fov: float) -> Dictionary:
	var spots := instances(environment, variant)
	var near: Vector3 = Layout.anchors()["homes"]["lodge"]["frame"].origin
	var best := Vector3.INF
	var most := -1
	for spot in spots:
		if spot.distance_to(near) > 32.0:
			continue
		var crowd := 0
		for other in spots:
			if other.distance_squared_to(spot) < 2.25:
				crowd += 1
		if crowd > most:
			most = crowd
			best = spot
	if not best.is_finite():
		best = stand(near, 0.0)
	var out := ((near - best) * Vector3(1, 0, 1)).normalized()
	var eye := best + out * distance + Vector3(0, height, 0)
	var ground := floor_at(eye, 2.0, 4.0)
	if not is_nan(ground):
		eye.y = maxf(eye.y, ground + 0.5)
	return look(eye, best + Vector3(0, 0.15, 0), fov)

## The ground cover's families as flora.gd picks them (a "grass" pick grows as any of the grasses and herbs, a
## "crowberry" pick now and then as a dwarf birch: Flora._kind_of()), so the views stand in the same places whichever
## species a pick grows as.
const GRASSES := ["grass", "hairgrass", "sedge", "yarrow", "fireweed"]
const HEATH := ["heather", "crowberry", "dwarfbirch"]

## Ground cover at 1:1 (the "grass" group): the plant of `subjects` near the lodge with the most of `crowd` within
## `reach` metres round it, seen from `distance` metres away with the eye `height` over the ground, looking at a point
## `aim` metres over it, from the side its open ground lies (no tree within two metres of the eye).
static func ground_cover(environment: Node3D, subjects: Array, crowd: Array, distance: float, height: float, fov: float,
		aim: float = 0.15, reach: float = 1.5) -> Dictionary:
	var near: Vector3 = Layout.anchors()["homes"]["lodge"]["frame"].origin
	var others: Array[Vector3] = []
	for variant: String in crowd:
		others.append_array(instances(environment, variant))
	# Every tree with its crown's reach: the eye and the line to the subject stay clear of them.
	var trees: Array = []
	for variant: String in Flora.TREES:
		for trunk in instances(environment, variant):
			# A tall tree's crown is over the eye: only its trunk is in the way. A low one's whole crown is.
			var tall := variant.begins_with("pine_old") or variant in ["pine_broad", "birch_a", "snag"]
			trees.append([trunk, 1.0 if tall else float(Flora.TREES[variant]["crown"]) * 1.1 + 0.3])
	var candidates: Array = []
	for variant: String in subjects:
		for spot in instances(environment, variant):
			if _flat(spot - near).length() > 45.0:
				continue
			var count := 0
			for other in others:
				if _flat(other - spot).length_squared() < reach * reach:
					count += 1
			candidates.append([-count, _flat(spot - near).length(), spot])
	candidates.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for candidate: Array in candidates.slice(0, 150):
		var spot: Vector3 = candidate[2]
		for k in 12:
			var out := _flat(near - spot).normalized().rotated(Vector3.UP, TAU * k / 12.0)
			var at := spot + out * distance
			var ground := floor_at(Vector3(at.x, 60.0, at.z), 0.0, 90.0)
			# On the open ground (not a deck, a roof or a floor), not far above or below the subject.
			if Flora.blocked(at.x, at.z, 0.0, 1.0, false, false):
				continue
			if is_nan(ground) or ground < 0.9 or absf(ground - Terrain.height_at(at.x, at.z)) > 0.15 \
					or absf(ground - spot.y) > distance * 0.35 + 0.4:
				continue
			var clear := true
			for tree: Array in trees:
				var trunk: Vector3 = tree[0]
				for f in [0.0, 0.35, 0.7]:
					if _flat(trunk - at.lerp(spot, f)).length() < float(tree[1]):
						clear = false
				if not clear:
					break
			var eye := Vector3(at.x, ground + height, at.z)
			# Nothing solid (a wall, a boulder, a rise of rock) between the eye and the subject.
			if clear and _ray(eye, spot + Vector3(0, aim + 0.1, 0)).is_empty():
				return look(eye, spot + Vector3(0, aim, 0), fov)
	_found = false
	return look(stand(near + Vector3(4, 0, 4)), near, fov)

## The old pine nearest the lodge's arrival: its trunk from 3 m, looking up into its crown.
static func tree(environment: Node3D) -> Dictionary:
	var near := Vector3(Layout.PLACES[0]["arrival"].x, 0.0, Layout.PLACES[0]["arrival"].y)
	var best := Vector3.INF
	var nearest := INF
	for variant in ["pine_old_a", "pine_old_b"]:
		for spot in instances(environment, variant):
			var distance := _flat(spot - near).length()
			if distance < nearest:
				nearest = distance
				best = spot
	if not best.is_finite():
		return look(stand(near), near + Vector3(0, 6, -10), 70.0)
	var out := ((near - best) * Vector3(1, 0, 1)).normalized()
	var eye := stand(best + out * 3.0)
	return look(eye, best + Vector3(0, 4.0, 0), 72.0)

## The old or broad pine nearest the lodge's arrival (within 45 m) with a clear side, its trunk and foot from 3.2 m at
## eye level: the bark, the roots and how the trunk meets the ground.
static func trunk(environment: Node3D) -> Dictionary:
	# Seen from the first side (of eight, from the arrival's) where the eye stands on land, clear of every other tree.
	var trees: Array[Vector3] = []
	for variant: String in Flora.TREES:
		trees.append_array(instances(environment, variant))
	var candidates: Array = []
	for variant: String in ["pine_old_a", "pine_old_b", "pine_broad"]:
		for spot in instances(environment, variant):
			var d := _flat(spot - _arrival()).length()
			if d <= 45.0:
				candidates.append([d, spot])
	candidates.sort_custom(func(a, b): return a[0] < b[0])
	for candidate: Array in candidates:
		var best: Vector3 = candidate[1]
		var toward := ((_arrival() - best) * Vector3(1, 0, 1)).normalized()
		for k in 8:
			var out := toward.rotated(Vector3.UP, TAU * k / 8.0)
			var at := best + out * 3.2
			var ground := floor_at(Vector3(at.x, 60.0, at.z), 0.0, 90.0)
			if is_nan(ground) or ground < 1.0:
				continue
			var clear := true
			for other in trees:
				if other != best and _flat(other - at).length_squared() < 9.0:
					clear = false
					break
			if clear:
				return look(Vector3(at.x, ground + EYE, at.z), best + Vector3(0, 0.75, 0), 58.0)
	return look(stand(Vector3(_arrival().x, NAN, _arrival().z)), _arrival() + Vector3(0, 1, -10), 60.0)

## A whole crown from 15 m at eye level: the broad pine nearest the lodge with open ground toward the lodge.
static func crown(environment: Node3D) -> Dictionary:
	var best := _nearest_tree(environment, ["pine_broad", "pine_old_a", "pine_old_b"], _arrival(), 14.0)
	if not best.is_finite():
		return look(stand(_arrival()), _arrival() + Vector3(0, 6, -15), 60.0)
	var out := ((_arrival() - best) * Vector3(1, 0, 1)).normalized()
	var eye := stand(best + out * 15.0)
	return look(eye, best + Vector3(0, 6.5, 0), 55.0)

## A stand of the island forest about 60 m off, from the arrival: the trees thickest at that distance in its view.
static func stand_view(environment: Node3D) -> Dictionary:
	var eye := stand(Vector3(_arrival().x, NAN, _arrival().z))
	var spots: Array[Vector3] = []
	for variant: String in ["pine_old_a", "pine_old_b", "pine_broad", "spruce_tall_a", "spruce_tall_b", "spruce_mid", "pine_young", "birch_a"]:
		spots.append_array(instances(environment, variant))
	var best := Vector3.INF
	var most := -1
	for spot in spots:
		var d := _flat(spot - eye).length()
		if d < 50.0 or d > 72.0:
			continue
		var crowd := 0
		for other in spots:
			if _flat(other - spot).length_squared() < 225.0:
				crowd += 1
		if crowd > most:
			most = crowd
			best = spot
	if not best.is_finite():
		return look(eye, eye + Vector3(0, 0, -60), 50.0)
	return look(eye, best + Vector3(0, 5.0, 0), 50.0)

## The forest floor inside a stand, from eye level looking down at it: the tree within 40 m of the arrival with the most
## trees round it, from 4 m off on its first clear side on land, looking at the ground half way to it.
static func forest_floor(environment: Node3D) -> Dictionary:
	var trees: Array[Vector3] = []
	for variant: String in Flora.TREES:
		trees.append_array(instances(environment, variant))
	var candidates: Array = []
	for spot in trees:
		if _flat(spot - _arrival()).length() > 40.0:
			continue
		var crowd := 0
		for other in trees:
			if _flat(other - spot).length_squared() < 49.0:
				crowd += 1
		candidates.append([-crowd, _flat(spot - _arrival()).length(), spot])
	candidates.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for candidate: Array in candidates:
		var centre: Vector3 = candidate[2]
		for k in 8:
			var out := Vector3(1, 0, 0).rotated(Vector3.UP, TAU * k / 8.0)
			var at := centre + out * 4.0
			var ground := floor_at(Vector3(at.x, 60.0, at.z), 0.0, 90.0)
			if is_nan(ground) or ground < 1.0:
				continue
			var clear := true
			for other in trees:
				if _flat(other - at).length_squared() < 4.0:
					clear = false
					break
			if clear:
				var target := centre + out * 2.0
				var below := floor_at(Vector3(target.x, 60.0, target.z), 0.0, 90.0)
				return look(Vector3(at.x, ground + EYE, at.z), Vector3(target.x, (ground if is_nan(below) else below) + 0.2, target.z), 64.0)
	return plant(environment, "fern", 3.2, 1.65, 62.0)

static func _arrival() -> Vector3:
	return Vector3(Layout.PLACES[0]["arrival"].x, 0.0, Layout.PLACES[0]["arrival"].y)

## The nearest tree of `variants` to `near` that has floor `away` metres from it toward `near`, NAN-free; INF if none.
static func _nearest_tree(environment: Node3D, variants: Array, near: Vector3, away: float) -> Vector3:
	var best := Vector3.INF
	var nearest := INF
	for variant: String in variants:
		for spot in instances(environment, variant):
			var distance := _flat(spot - near).length()
			if distance >= nearest or distance < away + 2.0:
				continue
			if away > 0.0:
				var out := ((near - spot) * Vector3(1, 0, 1)).normalized()
				var probe := spot + out * away
				if is_nan(floor_at(Vector3(probe.x, 60.0, probe.z), 0.0, 90.0)) or floor_at(Vector3(probe.x, 60.0, probe.z), 0.0, 90.0) < 0.8:
					continue
			nearest = distance
			best = spot
	return best

## A boardwalk lantern half way along the east boardwalk, from a pace off, as the lamps light at dusk.
static func lamp(environment: Node3D) -> Dictionary:
	var route := way("east")
	var middle := along(route, length(route) * 0.5)
	var best: Node3D
	for light: Node3D in environment.get_node("Boardwalks").find_children("LampLight*", "Light3D", true, false):
		if best == null or light.global_position.distance_to(middle) < best.global_position.distance_to(middle):
			best = light
	if best == null:
		return look(stand(middle), along(route, length(route)), 60.0)
	var at := best.global_position
	var line := nearest_on(route, at)
	var toward := ((line - at) * Vector3(1, 0, 1)).normalized()
	var eye := at + toward * 1.3 + toward.cross(Vector3.UP) * 0.6 + Vector3(0, 0.45, 0)
	return look(eye, at + Vector3(0, -0.15, 0), 58.0)

# ---- the layout's ways and places ---------------------------------------------------------------------------------

## A boardwalk's deck points.
static func way(route: String) -> PackedVector3Array:
	return PackedVector3Array(Layout.anchors()["boardwalks"][route])

## A footpath's points on the ground (their height is found under them: NAN until then).
static func path(route: String) -> PackedVector3Array:
	var points := PackedVector3Array()
	for point: Vector2 in Layout.anchors()["paths"][route]:
		points.append(Vector3(point.x, NAN, point.y))
	return points

## Two ways end to end (the second from its point `from`); the shared point once.
static func join(first: PackedVector3Array, second: PackedVector3Array, from: int = 0) -> PackedVector3Array:
	var result := PackedVector3Array(first)
	for index in range(from, second.size()):
		if result[result.size() - 1].distance_to(second[index]) > 0.01:
			result.append(second[index])
	return result

static func reverse(points: PackedVector3Array) -> PackedVector3Array:
	var result := PackedVector3Array(points)
	result.reverse()
	return result

static func length(points: PackedVector3Array) -> float:
	var total := 0.0
	for index in range(1, points.size()):
		total += _flat(points[index] - points[index - 1]).length()
	return total

## The point `distance` metres along a way (its height between its points' heights; NAN on a footpath).
static func along(points: PackedVector3Array, distance: float) -> Vector3:
	var left := maxf(distance, 0.0)
	for index in range(1, points.size()):
		var leg := _flat(points[index] - points[index - 1]).length()
		if left <= leg or index == points.size() - 1:
			return points[index - 1].lerp(points[index], clampf(left / maxf(leg, 0.001), 0.0, 1.0))
		left -= leg
	return points[points.size() - 1]

## The way's sideways direction (to its right, flat) at `distance` along it.
static func sideways(points: PackedVector3Array, distance: float) -> Vector3:
	var ahead := _flat(along(points, distance + 0.5) - along(points, distance - 0.5)).normalized()
	return ahead.cross(Vector3.UP)

## The point of a way nearest `point` (flat), at the way's height there.
static func nearest_on(points: PackedVector3Array, point: Vector3) -> Vector3:
	var best := points[0]
	for index in range(1, points.size()):
		var a := points[index - 1]
		var b := points[index]
		var ab := _flat(b - a)
		var t := clampf(_flat(point - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var on := a.lerp(b, t)
		if _flat(on - point).length() < _flat(best - point).length():
			best = on
	return best

## The point `step` metres along a polyline from `on`, a point on it (the segment's own direction, flat).
static func stepped(points: PackedVector3Array, on: Vector3, step: float) -> Vector3:
	if is_zero_approx(step):
		return on
	var best := 0
	var nearest := INF
	for index in range(1, points.size()):
		var a := points[index - 1]
		var b := points[index]
		var ab := _flat(b - a)
		var t := clampf(_flat(on - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var d := _flat(a.lerp(b, t) - on).length()
		if d < nearest:
			nearest = d
			best = index
	var direction := _flat(points[best] - points[best - 1]).normalized()
	return on + direction * step

## An island of Layout.ISLANDS by id, with its first (main) hump's crest as `centre` (x, z) and its half length and
## half width as `radii`.
static func island(id: String) -> Dictionary:
	for spec: Dictionary in Layout.ISLANDS:
		if spec["id"] == id:
			var hump: Array = spec["humps"][0]
			var result := spec.duplicate()
			result["centre"] = Vector2(hump[0], hump[1])
			result["radii"] = Vector2(hump[2], hump[3])
			return result
	return {}

## The direction of a bearing (degrees: 0 north, 90 east), flat.
static func bearing(degrees: float) -> Vector3:
	return Layout.front(degrees)

## Every placement of a flora variant (scripts/nordic/flora.gd's `instances`: a MultiMesh's 16 floats each), as points.
static func instances(environment: Node3D, variant: String) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var flora := environment.get_node_or_null("Flora")
	if flora == null or not flora.has_meta("instances"):
		return result
	var data: PackedFloat32Array = (flora.get_meta("instances") as Dictionary).get(variant, PackedFloat32Array())
	for index in range(0, data.size() - 15, 16):
		result.append(Vector3(data[index + 3], data[index + 7], data[index + 11]))
	return result

# ---- floors ---------------------------------------------------------------------------------------------------------

## A point `eye` metres over the floor under `at` (found by a ray from a little over `at`, or from high up where its
## height is unknown). Where no floor is found, `at`'s own height (0 if unknown) stands in, and the view says so.
static func stand(at: Vector3, eye: float = EYE) -> Vector3:
	var ground := floor_at(Vector3(at.x, 60.0, at.z), 0.0, 90.0) if is_nan(at.y) else floor_at(at, 1.2, 6.0)
	if is_nan(ground):
		_found = false
		ground = 0.0 if is_nan(at.y) else at.y
	return Vector3(at.x, ground + eye, at.z)

## The height of the first collider under `at`, searching from `above` over it to `below` under it; NAN if none.
static func floor_at(at: Vector3, above: float, below: float) -> float:
	var hit := _ray(at + Vector3.UP * above, at + Vector3.DOWN * below)
	return (hit["position"] as Vector3).y if not hit.is_empty() else NAN

static func _ray(from: Vector3, to: Vector3) -> Dictionary:
	if _space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = _exclude
	return _space.intersect_ray(query)

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
