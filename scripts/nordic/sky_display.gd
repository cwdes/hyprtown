extends Node3D
## The sky display (docs/BACKLOG.md, "The direction" and "Sky display"; DECISIONS 85, 87, 98, 116, 127): a fixed,
## distant projection high over the open sea east of the skerries, in pale blue light, glanceable from anywhere on the
## islands: the world as a computer's home screen, where what you only read lives far off and what you act on goes
## through the agents. Nothing on it is clickable: it has no collider, no area and no interaction, and the world never
## lists it among the things you can use.
##
##                                  OCTOBER 8
##      [envelope]               THU 11:45 PM
##   ──────┴──────────────────────────┴──────────────────────────┴──────
##     11 to read                  1 at work                   2 waiting
##   3 important · 8 can wait  agents · 1 needs you · 2 free   for you · 1 approval · 1 question
##     Mason · at work                                            drizzle
##     Fix the jetty lamps                                    the world's weather
##
## Hierarchy: the time largest (and the date over it), then three glanceable counts under the rule, then a quieter row.
## Every value comes from a record the world already receives, or says it doesn't know:
##   Time, Date      the user's local time (`clock`, read every half second)
##   Mail            the mail desk's important plus can-wait count (never promotions), from the counts exactly as
##                   scripts/sidecar_client.gd last heard them (sidecar/agora_sidecar/mail.py snapshot(): the inbox of
##                   the last `window_days` days), on the mail room's and the Mail tab's terms (mail_view()), worded as
##                   the Mail tab words it ("11 to read"), its categories underneath; the offline test model's made-up
##                   mailbox is captioned "sample"
##   Agents          the contractors in the charter, each by its latest run as the agents' nameplates word it: at work, needs
##                   you (its lead waits on you), free (scripts/nordic/agent_asks.gd state_word(), the nameplate's state word)
##   Waiting         approvals pending plus questions waiting for you, as the interface's Approvals button counts them
##   Builder         Builder's latest run and its state (runs.py snapshots), its title; a sample run says so
##   Weather         the world's own weather (scripts/nordic/weather.gd's stage), captioned as the world's, never a
##                   forecast
## Unknown is shown as unknown (a dim dash with why underneath). While the Agora server is unreachable, a value it had
## reported stays, greyed, captioned "as last known" with when the connection went; one never reported is a dash,
## "offline".
##
## Drawn crisp at every quality (shaders/nordic_sky_display.gdshader): the type from the hard-cornered typeface's
## multichannel distance field (scripts/typeface.gd), the lines with their distance across them, each resolved to the
## pixel in the shader rather than left to the anti-aliasing. It sits in the weather: the sky's own cloud veils it now
## and then by day (DECISIONS 87, 98), the cloud round it catches its light, and gloom and rain soften it a little
## (the shader's haze), never washing it out.
##
## Runtime, never baked: the world adds it under its Environment (so the light's shader table reaches its materials,
## scripts/nordic/light.gd LIGHTS) and binds it to the server connection and the weather:
##   var sky := NordicSkyDisplay.new()
##   environment.add_child(sky)
##   sky.setup(world)          # world: `sidecar` (scripts/sidecar_client.gd), `light`, `weather`; any may be missing
const Layout = preload("res://scripts/nordic/layout.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Typeface = preload("res://scripts/typeface.gd")
const Clouds = preload("res://scripts/nordic/clouds.gd")
const SHADER := "res://shaders/nordic_sky_display.gdshader"

## Sizes in metres at the display (about 600 m out): each text's cap height, the rows' heights from the centre, the
## columns' distance from the centre, the rule's half length, its ticks' half height and the lines' width. From the
## lodge's deck the time's capitals stand about 2 degrees tall, a count 1.4, a caption three quarters of one (the
## counts and the quieter row were raised on 2026-10-08 so they read from the deck and the jetty at 1440p: a count's
## capitals about 30 pixels tall there, a caption's 16); the whole is about 45 degrees wide and 12 tall.
const TIME_CAP := 22.0
const DATE_CAP := 8.0
const SIDE_CAP := 15.0
const CAPTION_CAP := 8.0
const ROW2_CAP := 11.0
const ROW2_CAPTION_CAP := 7.5
const DATE_ROW := 31.0
const TOP_ROW := 10.0
const RULE_Y := -6.0
const LOW_ROW := -19.0
const CAPTION_ROW := -36.0
const ROW2 := -61.0
const ROW2_CAPTION := -75.0
## The columns sit wider apart than before (150) so the captions' widest likely texts keep clear at their size.
const SIDE_X := 165.0
const RULE_HALF := 250.0
const TICK := 2.5
const STROKE := 1.0
## The envelope's size (width, height).
const ENVELOPE := Vector2(24.0, 16.0)
## The type: its weight, the size its distance field is made at (font pixels; the glyphs are laid out at the same
## size), the field's range in pixels, and the face's capital height as a share of its size.
const WEIGHT := 400
const FONT_SIZE := 64
const PX_RANGE := 16
const CAP_RATIO := 0.70
## Every character the display may write, rendered into the atlas up front: printable ASCII and these.
const EXTRA_CHARS := "—·…’"
## How bright a dim part (an unknown value) is, a caption, and the quieter second row, against 1.
const DIM := 0.5
const CAPTION := 0.75
const ROW2_LEVEL := 0.85
## The longest run title the Builder line writes (characters), shortened with an ellipsis past it.
const TITLE_CHARS := 30
## The clouds that drift across it in the day (DECISIONS 87; shaders/nordic_sky_display.gdshader veil()): the sky's own
## low cloud (scripts/nordic/clouds.gd), as the eye sees it through each point of the display. VEIL_PEAK is the most a
## cloud's heart takes of the display's light (0.7 is milky, still readable); the light's `veil_strength` scales it
## (none at dusk).
const VEIL_PEAK := 0.7
## The thin edges of the cloud leave it clear: it veils from this much cloud up.
const VEIL_FROM := 0.6
## Light in the cloud (case_studies_life.md action 18; DECISIONS 127): a wide card behind the display (CATCH_SIZE
## metres) on which the passing cloud, and in gloom the filled air, catch the display's light (shaders/
## nordic_sky_display.gdshader `mode` 3), by light: a glow in the overcast, a little more at dusk. Light added to the
## cloud: the display itself is as bright as before.
const CATCH_SIZE := Vector2(820.0, 350.0)
const CATCH_AT := Vector3(0.0, -22.0, -3.0)
const CATCH := {"overcast": 0.16, "dusk": 0.2}
## The air between (DECISIONS 127): the share by which the display's light is softened toward the mist's colour at
## 600 m, by light, before the weather's gloom and rain add theirs in the shader.
const HAZE := {"overcast": 0.08, "dusk": 0.04}
## Where the clouds' clock starts.
const CLOUD_START := 1260.0
const DAYS := ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
const MONTHS := ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER",
	"NOVEMBER", "DECEMBER"]
## The world's weather stages (scripts/nordic/weather.gd STAGES) as the display words them.
const WEATHER_WORDS := {"clear": "clear", "drizzle": "drizzle", "rain": "rain", "clearing": "clearing"}
## The contractor whose run the Builder line follows.
const BUILDER := "builder"

## The parts: name -> [centre (metres in the display's plane), cap height (0 for lines), brightness, halo].
const PARTS := {
	"Date": [Vector2(0.0, DATE_ROW), DATE_CAP, CAPTION, false],
	"Time": [Vector2(0.0, TOP_ROW), TIME_CAP, 1.0, true],
	"Envelope": [Vector2(-SIDE_X, TOP_ROW), 0.0, 1.0, true],
	"Rule": [Vector2.ZERO, 0.0, 1.0, false],
	"Mail": [Vector2(-SIDE_X, LOW_ROW), SIDE_CAP, 1.0, true],
	"MailCaption": [Vector2(-SIDE_X, CAPTION_ROW), CAPTION_CAP, CAPTION, false],
	"Agents": [Vector2(0.0, LOW_ROW), SIDE_CAP, 1.0, true],
	"AgentsCaption": [Vector2(0.0, CAPTION_ROW), CAPTION_CAP, CAPTION, false],
	"Waiting": [Vector2(SIDE_X, LOW_ROW), SIDE_CAP, 1.0, true],
	"WaitingCaption": [Vector2(SIDE_X, CAPTION_ROW), CAPTION_CAP, CAPTION, false],
	"Builder": [Vector2(-SIDE_X, ROW2), ROW2_CAP, ROW2_LEVEL, true],
	"BuilderCaption": [Vector2(-SIDE_X, ROW2_CAPTION), ROW2_CAPTION_CAP, CAPTION * ROW2_LEVEL, false],
	"Weather": [Vector2(SIDE_X, ROW2), ROW2_CAP, ROW2_LEVEL, true],
	"WeatherCaption": [Vector2(SIDE_X, ROW2_CAPTION), ROW2_CAPTION_CAP, CAPTION * ROW2_LEVEL, false],
}
## The items that come from the Agora server, each a value part and its caption: kept as last known while it is away.
const SERVER_ITEMS := {"Mail": "MailCaption", "Agents": "AgentsCaption", "Waiting": "WaitingCaption",
	"Builder": "BuilderCaption"}

## The local time as Time.get_datetime_dict_from_system() gives it; tests swap it.
var clock: Callable = func() -> Dictionary: return Time.get_datetime_dict_from_system()
## The world's weather (scripts/nordic/weather.gd: its `stage`), or null where there is none.
var weather: Node
## The type's, the lines' and the halos' materials: one shader, so the light reaches all three.
var type_material: ShaderMaterial
var line_material: ShaderMaterial
var glow_material: ShaderMaterial
## The cloud's catch of the display's light behind it, and its material.
var catch_material: ShaderMaterial
var catch_card: MeshInstance3D
## The parts, by name (PARTS).
var parts := {}
## What each text part says now.
var texts := {}
var sidecar: Node
## What each server item last showed while it was known (its view), and when the connection went ("" while it is
## up): what the display keeps, greyed, while the server is away.
var last_known := {}
var lost_at := ""
## The clouds' clock (seconds; the global shader uniform `nordic_cloud_time` the sky, the sea and the display read): it
## runs in every light; a render may hold it at a moment (hold_clouds()).
var cloud_time := 0.0
var clouds_held := false
## The camera whose eye the sky's cloud is drawn from (`nordic_eye`); without one, the viewport's own.
var eye_camera: Camera3D
## How much of the clouds the world's light allows now (the light's `veil_strength`: 1 in the overcast, 0 at dusk).
var veil_strength := 1.0
var _since := 0.0

## The type's distance-field face and its atlas, made once: {"font", "rid", "texture", "offsets" (per atlas page)}.
static var _type := {}

func _init() -> void:
	name = "SkyDisplay"

func _ready() -> void:
	if type_material == null:
		build()

## Builds the display at its place in the layout, with nothing known yet: the time and date, dim dashes.
func build() -> void:
	transform = Layout.sky_display_transform()
	var shader: Shader = load(SHADER)
	var type := type_face()
	type_material = material_for(shader, 0, 100)   # after the mist and every other transparent surface
	type_material.set_shader_parameter("atlas", type["texture"])
	type_material.set_shader_parameter("px_range", float(PX_RANGE))
	line_material = material_for(shader, 1, 100)
	line_material.set_shader_parameter("stroke", STROKE)
	glow_material = material_for(shader, 2, 99)    # under the type and the lines
	catch_material = material_for(shader, 3, 98)   # under the halos: the cloud round and behind the display
	catch_card = MeshInstance3D.new()
	catch_card.name = "CloudCatch"
	var card := QuadMesh.new()
	card.size = CATCH_SIZE
	catch_card.mesh = card
	catch_card.position = CATCH_AT
	catch_card.material_override = catch_material
	catch_card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	catch_card.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(catch_card)
	for part: String in PARTS:
		var spec: Array = PARTS[part]
		parts[part] = holder_for(part, spec[0], spec[1], spec[3])
	set_cloud_time(CLOUD_START)
	set_lines("Envelope", envelope_lines())
	set_lines("Rule", rule_lines())
	show_time()
	refresh()

func material_for(shader: Shader, mode: int, priority: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = priority
	material.set_shader_parameter("mode", mode)
	material.set_shader_parameter("across", transform.basis.x.normalized())
	material.set_shader_parameter("span", RULE_HALF * 2.0)
	material.set_shader_parameter("cloud_map", Clouds.texture())
	material.set_shader_parameter("veil_peak", VEIL_PEAK)
	material.set_shader_parameter("veil_from", VEIL_FROM)
	return material

## Sets the clouds' clock (a render picks its moment with it).
func set_cloud_time(seconds: float) -> void:
	cloud_time = seconds
	RenderingServer.global_shader_parameter_set("nordic_cloud_time", cloud_time)

## Holds the clouds at clock `seconds` (a render's moment): the clock stops, the eye still follows the camera.
func hold_clouds(seconds: float) -> void:
	clouds_held = true
	set_cloud_time(seconds)

## Where the sky's cloud is seen from: the camera drawing the world.
func update_eye() -> void:
	if not is_inside_tree():
		return
	var camera := eye_camera if is_instance_valid(eye_camera) else get_viewport().get_camera_3d()
	if camera:
		RenderingServer.global_shader_parameter_set("nordic_eye", camera.global_position)

## How much the cloud veils the display at `at` (metres right of and above its centre) at clock `seconds`, seen from
## the islands' middle it faces (Layout.SKY_DISPLAY's `toward`, at deck height): 0 clear, up to VEIL_PEAK in a cloud's
## heart. The shader's veil() from a fixed eye; scaled by the light's `veil_strength` (1 in the overcast, 0 at dusk) by
## the caller.
static func veil_at(at: Vector2, seconds: float) -> float:
	var eye: Vector3 = Layout.SKY_DISPLAY["toward"]
	var point := Layout.sky_display_transform() * Vector3(at.x, at.y, 0.0)
	return smoothstep(VEIL_FROM, 1.0, Clouds.along_ray(eye, point - eye, seconds)) * VEIL_PEAK

## Binds to the world: the server connection's records, the world's light and its weather.
func setup(world: Node) -> void:
	if type_material == null:
		build()
	var light = world.get("light")
	set_light(str(light) if light != null else NordicLight.DEFAULT_LIGHT)
	var world_weather = world.get("weather")
	if world_weather is Node:
		weather = world_weather
	var connection = world.get("sidecar")
	if connection != null:
		bind(connection)
	else:
		refresh()

## Listens to the records as the Agora server reports them (scripts/sidecar_client.gd): the mail desk, the charter,
## the runs, the approvals and the questions, and the connection itself.
func bind(connection: Node) -> void:
	sidecar = connection
	sidecar.mail_changed.connect(func(_mail: Dictionary): refresh())
	sidecar.state_changed.connect(func(_state: String, _detail: String): refresh())
	sidecar.charter_changed.connect(func(_charter: Dictionary): refresh())
	sidecar.run_changed.connect(func(_run: Dictionary): refresh())
	sidecar.approvals_changed.connect(func(_approvals: Dictionary): refresh())
	sidecar.questions_changed.connect(func(_questions: Dictionary): refresh())
	refresh()

## Kept for callers of the first version: everything is redrawn together.
func refresh_mail() -> void:
	refresh()

## Redraws every value from the records as last received.
func refresh() -> void:
	if parts.is_empty():
		return
	var connected: bool = sidecar != null and sidecar.is_ready()
	if connected:
		lost_at = ""
	elif lost_at == "" and not last_known.is_empty():
		lost_at = short_time(clock.call())
	var mail: Dictionary = sidecar.mail if sidecar else {}
	show_mail(mail, connected)
	present("Agents", agents_view(sidecar.charter if sidecar else {}, sidecar.runs if sidecar else {}, connected,
		sidecar.board if sidecar else {}), connected)
	present("Waiting", waiting_view(sidecar.approvals if sidecar else {}, sidecar.questions if sidecar else {}, connected), connected)
	present("Builder", builder_view(latest_run(sidecar.runs if sidecar else {}, BUILDER), connected), connected)
	show_weather()

## Takes a light's uniforms (scripts/nordic/light.gd LIGHTS[light]["shaders"]); NordicLight.set_light reaches the
## materials by itself afterwards, since the display hangs under the Environment.
func set_light(light: String) -> void:
	var values: Dictionary = NordicLight.light_values(light)["shaders"].get(SHADER, {})
	var named := NordicLight.light_name(light)
	for material in [type_material, line_material, glow_material, catch_material]:
		for key in values:
			material.set_shader_parameter(key, values[key])
		material.set_shader_parameter("haze", float(HAZE.get(named, HAZE["overcast"])))
	veil_strength = float(values.get("veil_strength", 1.0))
	catch_material.set_shader_parameter("catch_strength", float(CATCH.get(named, CATCH["overcast"])))

func _process(delta: float) -> void:
	if not clouds_held:
		set_cloud_time(cloud_time + delta)
	update_eye()
	_since += delta
	if _since >= 0.5:
		_since = 0.0
		show_time()
		show_weather()

# ---- what it shows ---------------------------------------------------------------------------------------------------

## The day and the time, local, as "TUE 11:45 PM".
static func time_text(now: Dictionary) -> String:
	return "%s %s" % [DAYS[int(now.get("weekday", 0)) % 7], short_time(now)]

## The time alone, "11:45 PM".
static func short_time(now: Dictionary) -> String:
	var hour := int(now.get("hour", 0))
	var twelve := hour % 12
	return "%d:%02d %s" % [12 if twelve == 0 else twelve, int(now.get("minute", 0)), "PM" if hour >= 12 else "AM"]

## The date, local, as "OCTOBER 8".
static func date_text(now: Dictionary) -> String:
	return "%s %d" % [MONTHS[clampi(int(now.get("month", 1)) - 1, 0, 11)], int(now.get("day", 1))]

## The mail desk's report as the display shows it: {count: relevant mail, or -1 when it isn't known, caption}.
## The same terms as the mail room (scripts/nordic/interiors/correspondent_post.gd) and the Mail tab: counts only for
## an inbox that has been read, on a desk that is on and set up, while the server is connected; never a guess.
static func mail_view(mail: Dictionary, connected: bool) -> Dictionary:
	if not connected:
		return {"count": -1, "caption": "offline"}
	var status: Dictionary = mail.get("status", {})
	var state := str(status.get("state", ""))
	var counts: Dictionary = mail.get("counts", {})
	match state:
		"":
			return {"count": -1, "caption": ""}
		"off":
			return {"count": -1, "caption": "mail off"}
		"not_set_up", "no_password":
			return {"count": -1, "caption": "not set up"}
	if counts.is_empty() or str(status.get("checked_at", "")) == "":
		return {"count": -1, "caption": "not read yet"}
	var count := maxi(0, int(counts.get("important", 0))) + maxi(0, int(counts.get("later", 0)))
	var caption := "sample" if bool(status.get("sample", false)) else ("last check failed" if state == "failed" else "")
	return {"count": count, "caption": caption}

## The mail as an item: {known, text, caption}: "11 to read" over its categories as the Mail tab names them
## ("3 important · 8 can wait"), after "sample" or "last check failed" where that applies.
static func mail_item(mail: Dictionary, connected: bool) -> Dictionary:
	var view := mail_view(mail, connected)
	var count: int = view["count"]
	if count < 0:
		return {"known": false, "text": "—", "caption": view["caption"]}
	var counts: Dictionary = mail.get("counts", {})
	var detail := "%d important · %d can wait" % [maxi(0, int(counts.get("important", 0))), maxi(0, int(counts.get("later", 0)))]
	var caption: String = detail if view["caption"] == "" else "%s · %s" % [view["caption"], detail]
	return {"known": true, "text": to_read(count), "caption": caption}

## The count as the Mail tab says it: "5 to read".
static func to_read(count: int) -> String:
	return "%d to read" % count

## A contractor's most recent run among `runs` (id -> snapshot), finished or not (scripts/sidecar_client.gd
## latest_run()).
static func latest_run(runs: Dictionary, contractor_id: String) -> Dictionary:
	var latest := {}
	for run: Dictionary in runs.values():
		if str(run.get("contractor_id", "")) == contractor_id and str(run.get("started_at", "")) > str(latest.get("started_at", "")):
			latest = run
	return latest

## One word for what a contractor does now, from its latest run, as its nameplate says it
## (scripts/nordic/agent_asks.gd state_word(), the nameplate's state word): "at work", "needs you" or "free"; `item`
## (its board work, sidecar board.py `work`) makes it "at work" while it works on or supervises a live item.
static func run_word(run: Dictionary, item: Dictionary = {}) -> String:
	if str(run.get("status", "")) == "running":
		return "needs you" if str(run.get("lead_state", "")) == "needs_you" else "at work"
	return "at work" if str(item.get("state", "")) in ["working", "supervising"] else "free"

## The agents as an item: {known, text, caption}: "1 at work" over "agents · 1 needs you · 2 free", counting the
## charter's contractors by their latest runs; unknown until the charter has arrived, while the server is connected.
static func agents_view(charter: Dictionary, runs: Dictionary, connected: bool, board: Dictionary = {}) -> Dictionary:
	if not connected:
		return {"known": false, "text": "—", "caption": "agents · offline"}
	var contractors: Array = charter.get("contractors", [])
	if contractors.is_empty():
		return {"known": false, "text": "—", "caption": "agents"}
	var tally := {"at work": 0, "needs you": 0, "free": 0}
	var sample := false
	for record in contractors:
		var id := str(record.get("id", "")) if record is Dictionary else str(record)
		var run := latest_run(runs, id)
		var work = board.get("work", {})
		var item = work.get(id, {}) if work is Dictionary else {}
		var word := run_word(run, item if item is Dictionary else {})
		tally[word] += 1
		sample = sample or (word != "free" and str(run.get("source", "")) == "sample")
	var caption := PackedStringArray(["sample", "agents"] if sample else ["agents"])
	if tally["needs you"] > 0:
		caption.append("%d needs you" % tally["needs you"])
	caption.append("%d free" % tally["free"])
	return {"known": true, "text": "%d at work" % tally["at work"], "caption": " · ".join(caption)}

## What waits for you as an item: {known, text, caption}: approvals pending and questions waiting, as the
## interface's Approvals button counts them ("2 waiting" over "for you · 1 approval · 1 question").
static func waiting_view(approvals: Dictionary, questions: Dictionary, connected: bool) -> Dictionary:
	if not connected:
		return {"known": false, "text": "—", "caption": "for you · offline"}
	var pending := maxi(0, int(approvals.get("pending", 0)))
	var asked := maxi(0, int(questions.get("waiting", 0)))
	var caption := PackedStringArray(["for you"])
	if pending > 0:
		caption.append("%d %s" % [pending, "approval" if pending == 1 else "approvals"])
	if asked > 0:
		caption.append("%d %s" % [asked, "question" if asked == 1 else "questions"])
	return {"known": true, "text": "%d waiting" % (pending + asked), "caption": " · ".join(caption)}

## Builder's latest run as an item: {known, text, caption}: "Builder · at work" over its title while it runs, "Builder
## · free" over how the last one ended; a sample run is captioned as one.
static func builder_view(run: Dictionary, connected: bool) -> Dictionary:
	if not connected:
		return {"known": false, "text": "Mason · —", "caption": "offline"}
	if run.is_empty():
		return {"known": true, "text": "Mason · free", "caption": "no work yet"}
	var title := shorten(str(run.get("title", "")).trim_prefix("Sample: "), TITLE_CHARS)
	var sample := str(run.get("source", "")) == "sample"
	var status := str(run.get("status", ""))
	var caption := title
	if status != "running":
		var ended: String = {"completed": "finished", "failed": "failed", "cancelled": "cancelled",
			"interrupted": "interrupted"}.get(status, status)
		caption = "%s: %s" % [ended, title] if title != "" else ended
	if sample:
		caption = "sample · " + caption
	return {"known": true, "text": "Mason · " + run_word(run), "caption": shorten(caption, TITLE_CHARS + 10)}

## `text` cut to `most` characters with an ellipsis.
static func shorten(text: String, most: int) -> String:
	text = text.strip_edges()
	return text if text.length() <= most else text.left(most - 1).strip_edges() + "…"

## The world's weather as the display writes it: {text, caption} ("drizzle", "the world's weather"), or empty texts
## where the world has no weather. It is the world's own (scripts/nordic/weather.gd), never a forecast.
static func weather_view(stage: String) -> Dictionary:
	if not WEATHER_WORDS.has(stage):
		return {"text": "", "caption": ""}
	return {"text": WEATHER_WORDS[stage], "caption": "the world's weather"}

func show_time() -> void:
	var now: Dictionary = clock.call()
	set_text("Time", time_text(now))
	set_text("Date", date_text(now))

## A server item: known, it is lit; unknown while the server is away, the value last known greyed with when the
## connection went; otherwise a dim dash with why.
func present(item: String, view: Dictionary, connected: bool) -> void:
	var caption_part: String = SERVER_ITEMS[item]
	var base: float = PARTS[item][2]
	if view["known"]:
		last_known[item] = view
		set_text(item, view["text"])
		set_text(caption_part, view["caption"])
		set_level(item, base)
		set_level(caption_part, PARTS[caption_part][2])
		return
	if not connected and last_known.has(item):
		var seen: Dictionary = last_known[item]
		set_text(item, seen["text"])
		set_text(caption_part, "as last known · " + lost_at if lost_at != "" else "as last known")
		set_level(item, base * DIM, 1.0)
		set_level(caption_part, PARTS[caption_part][2] * DIM, 1.0)
		return
	set_text(item, view["text"])
	set_text(caption_part, view["caption"])
	set_level(item, base * DIM)
	set_level(caption_part, PARTS[caption_part][2])

func show_mail(mail: Dictionary, connected: bool) -> void:
	present("Mail", mail_item(mail, connected), connected)
	set_level("Envelope", level("Mail"), stale("Mail"))

func show_weather() -> void:
	var view := weather_view(str(weather.get("stage")) if is_instance_valid(weather) else "")
	set_text("Weather", view["text"])
	set_text("WeatherCaption", view["caption"])

## What a text part says now (for tests): any text part of PARTS.
func text(part: String) -> String:
	return texts.get(part, "")

## How bright a part is now: 1 live, less when dim.
func level(part: String) -> float:
	return float((parts[part] as MeshInstance3D).get_instance_shader_parameter("level"))

## How greyed a part is now: 0 live, 1 a value kept as last known while the server is away.
func stale(part: String) -> float:
	var value = (parts[part] as MeshInstance3D).get_instance_shader_parameter("grey")
	return float(value) if value != null else 0.0

# ---- building ----------------------------------------------------------------------------------------------------------

## A part: an empty holder at `centre` in the display's plane (its mesh set by set_text or set_lines), with a halo
## card behind it where `halo` asks (the larger parts; a caption's would only blur its neighbours). `cap` is its
## type's capital height (0 for lines).
func holder_for(part: String, centre: Vector2, cap: float, halo_card := true) -> MeshInstance3D:
	var holder := MeshInstance3D.new()
	holder.name = part
	holder.position = Vector3(centre.x, centre.y, 0.0)
	holder.material_override = type_material if cap > 0.0 else line_material
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	holder.set_meta("cap", cap)
	add_child(holder)
	if halo_card:
		var halo := MeshInstance3D.new()
		halo.name = "Halo"
		var card := QuadMesh.new()
		card.size = Vector2.ONE
		halo.mesh = card
		halo.material_override = glow_material
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		halo.visible = false
		holder.add_child(halo)
	shine(holder, float(PARTS[part][2]) if PARTS.has(part) else 1.0)
	return holder

## Writes a text part: a quad per glyph, centred on the part, laid out by the text server.
func set_text(part: String, value: String) -> void:
	if texts.get(part, null) == value:
		return
	texts[part] = value
	var holder := parts[part] as MeshInstance3D
	var cap: float = holder.get_meta("cap")
	var made := glyph_mesh(value, cap)
	holder.mesh = made["mesh"]
	holder.visible = value != ""
	fit_halo(holder, made["bounds"])

## Draws a line part: `lines` as [from, to] in metres, a third `true` where a line's ends fade out.
func set_lines(part: String, lines: Array) -> void:
	var holder := parts[part] as MeshInstance3D
	holder.mesh = line_mesh(lines)
	var bounds := Rect2()
	for entry: Array in lines:
		bounds = Rect2(entry[0], Vector2.ZERO).expand(entry[1]) if bounds.size == Vector2.ZERO else bounds.expand(entry[0]).expand(entry[1])
	fit_halo(holder, bounds)

## How bright a part is (1 live, less dim), its halo with it.
## `grey` 1 greys it (a value kept as last known while the server is away).
func set_level(part: String, value: float, grey := 0.0) -> void:
	shine(parts[part], value, grey)

static func shine(holder: MeshInstance3D, value: float, grey := 0.0) -> void:
	holder.set_instance_shader_parameter("level", value)
	holder.set_instance_shader_parameter("grey", grey)
	var halo := holder.get_node_or_null("Halo") as MeshInstance3D
	if halo:
		halo.set_instance_shader_parameter("level", value)
		halo.set_instance_shader_parameter("grey", grey)

## Fits a part's halo card round `bounds` (in the part's plane) with a margin of about its height.
func fit_halo(holder: MeshInstance3D, bounds: Rect2) -> void:
	var halo := holder.get_node_or_null("Halo") as MeshInstance3D
	if halo == null:
		return
	halo.visible = bounds.size != Vector2.ZERO
	var margin := maxf(bounds.size.y, 4.0) * (0.7 if holder.name == "Envelope" else 1.3)
	halo.position = Vector3(bounds.get_center().x, bounds.get_center().y, -0.5)
	halo.scale = Vector3(bounds.size.x + margin * 2.0, bounds.size.y + margin * 2.0, 1.0)

## The type's face with its distance field on (no ligatures: each letter its own glyph), and the glyphs the display
## writes rendered into one atlas texture (the text server's pages stacked), made once and shared; a glyph not in it
## yet is rendered and the atlas repacked when a text first needs it (glyph_mesh).
static func type_face() -> Dictionary:
	if not _type.is_empty():
		return _type
	var ts := TextServerManager.get_primary_interface()
	var font := Typeface.file(WEIGHT).duplicate() as FontFile
	font.multichannel_signed_distance_field = true
	font.msdf_pixel_range = PX_RANGE
	font.msdf_size = FONT_SIZE
	font.opentype_feature_overrides = {ts.name_to_tag("liga"): 0, ts.name_to_tag("clig"): 0, ts.name_to_tag("dlig"): 0}
	var rid: RID = font.get_rids()[0]
	var size := Vector2i(FONT_SIZE, 0)
	ts.font_render_range(rid, size, 32, 127)
	for character in EXTRA_CHARS:
		ts.font_render_range(rid, size, character.unicode_at(0), character.unicode_at(0) + 1)
	var offsets: Array[int] = []
	_type = {"font": font, "rid": rid, "texture": ImageTexture.new(), "offsets": offsets, "size": Vector2.ONE,
		"known": {}}
	_pack()
	return _type

## Stacks the text server's atlas pages for the face into the one texture (the same ImageTexture, so every material
## holding it sees the new glyphs).
static func _pack() -> void:
	var ts := TextServerManager.get_primary_interface()
	var rid: RID = _type["rid"]
	var size := Vector2i(FONT_SIZE, 0)
	var pages: Array[Image] = []
	var width := 1
	var height := 0
	var offsets: Array[int] = []
	for page in ts.font_get_texture_count(rid, size):
		var image := ts.font_get_texture_image(rid, size, page)
		image.convert(Image.FORMAT_RGBA8)
		pages.append(image)
		offsets.append(height)
		width = maxi(width, image.get_width())
		height += image.get_height()
	var atlas := Image.create_empty(width, maxi(height, 1), false, Image.FORMAT_RGBA8)
	for page in pages.size():
		atlas.blit_rect(pages[page], Rect2i(Vector2i.ZERO, pages[page].get_size()), Vector2i(0, offsets[page]))
	(_type["texture"] as ImageTexture).set_image(atlas)
	_type["offsets"] = offsets
	_type["size"] = Vector2(width, maxi(height, 1))

## `value` laid out at capitals `cap` metres tall, centred on the origin (the capitals' middle at y 0): {mesh (an
## ArrayMesh of a quad per glyph, UVs into the atlas, or null for no text), bounds (the line's box, Rect2)}.
static func glyph_mesh(value: String, cap: float) -> Dictionary:
	if value == "":
		return {"mesh": null, "bounds": Rect2()}
	var type := type_face()
	var ts := TextServerManager.get_primary_interface()
	var rid: RID = type["rid"]
	var size := Vector2i(FONT_SIZE, 0)
	var line := TextLine.new()
	line.add_string(value, type["font"], FONT_SIZE)
	# Any glyph the atlas doesn't have yet (a character outside the set made up front): render it, then repack.
	var known: Dictionary = type["known"]
	var fresh := false
	for glyph: Dictionary in ts.shaped_text_get_glyphs(line.get_rid()):
		if glyph["font_rid"] == rid and not known.has(glyph["index"]):
			known[glyph["index"]] = true
			if ts.font_get_glyph_texture_idx(rid, size, glyph["index"]) < 0:
				ts.font_render_glyph(rid, size, glyph["index"])
				fresh = true
	if fresh:
		_pack()
	var atlas_size: Vector2 = type["size"]
	var offsets: Array[int] = type["offsets"]
	var scale := cap / (CAP_RATIO * FONT_SIZE)
	var width := line.get_size().x
	var pen := -width * 0.5
	var baseline := -cap * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var drawn := 0
	for glyph: Dictionary in ts.shaped_text_get_glyphs(line.get_rid()):
		for repeat in int(glyph.get("repeat", 1)):
			var index: int = glyph["index"]
			var page := ts.font_get_glyph_texture_idx(rid, size, index) if glyph["font_rid"] == rid else -1
			if page >= 0 and page < offsets.size():
				var uv := ts.font_get_glyph_uv_rect(rid, size, index)
				var offset := ts.font_get_glyph_offset(rid, size, index) + (glyph["offset"] as Vector2)
				var extent := ts.font_get_glyph_size(rid, size, index)
				var x0 := (pen + offset.x) * scale
				var x1 := x0 + extent.x * scale
				var top := baseline - offset.y * scale
				var bottom := top - extent.y * scale
				var u0 := uv.position.x / atlas_size.x
				var u1 := (uv.position.x + uv.size.x) / atlas_size.x
				var v0 := (uv.position.y + offsets[page]) / atlas_size.y
				var v1 := (uv.position.y + uv.size.y + offsets[page]) / atlas_size.y
				var corners := [[Vector2(x0, top), Vector2(u0, v0)], [Vector2(x1, top), Vector2(u1, v0)],
					[Vector2(x1, bottom), Vector2(u1, v1)], [Vector2(x0, bottom), Vector2(u0, v1)]]
				for corner in [0, 1, 2, 0, 2, 3]:
					var at: Vector2 = corners[corner][0]
					st.set_uv(corners[corner][1])
					st.add_vertex(Vector3(at.x, at.y, 0.0))
				drawn += 1
			pen += float(glyph["advance"])
	var bounds := Rect2(-width * 0.5 * scale, -cap * 0.5, width * scale, cap)
	return {"mesh": st.commit() if drawn > 0 else null, "bounds": bounds}

## Lines as flat quads in the display's plane, wider than the line so the shader can resolve its edges: UV.y is the
## distance across the line in metres, the vertex colour's alpha fades a line's ends where it asks to.
static func line_mesh(lines: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var reach := STROKE * 0.5 + 2.5
	for entry: Array in lines:
		var from: Vector2 = entry[0]
		var to: Vector2 = entry[1]
		var along := (to - from).normalized()
		var side := Vector2(-along.y, along.x)
		var a := from - along * STROKE * 0.5
		var b := to + along * STROKE * 0.5
		if not (entry.size() > 2 and entry[2]):
			quad(st, a, b, side, reach, 1.0, 1.0)
			continue
		# Faded out over the outer fifth at each end.
		quad(st, a, a.lerp(b, 0.2), side, reach, 0.0, 1.0)
		quad(st, a.lerp(b, 0.2), a.lerp(b, 0.8), side, reach, 1.0, 1.0)
		quad(st, a.lerp(b, 0.8), b, side, reach, 1.0, 0.0)
	return st.commit()

static func quad(st: SurfaceTool, a: Vector2, b: Vector2, side: Vector2, reach: float, alpha_a: float, alpha_b: float) -> void:
	var corners := [[a - side * reach, alpha_a, -reach], [b - side * reach, alpha_b, -reach],
		[b + side * reach, alpha_b, reach], [a + side * reach, alpha_a, reach]]
	for index in [0, 1, 2, 0, 2, 3]:
		var corner: Array = corners[index]
		st.set_color(Color(1, 1, 1, corner[1]))
		st.set_uv(Vector2(0.0, corner[2]))
		var at: Vector2 = corner[0]
		st.add_vertex(Vector3(at.x, at.y, 0.0))

## The envelope: its outline and the flap's V, centred on the origin.
static func envelope_lines() -> Array:
	var h := ENVELOPE * 0.5
	var flap := Vector2(0.0, h.y - ENVELOPE.y * 0.58)
	return [[Vector2(-h.x, -h.y), Vector2(h.x, -h.y)], [Vector2(h.x, -h.y), Vector2(h.x, h.y)],
		[Vector2(h.x, h.y), Vector2(-h.x, h.y)], [Vector2(-h.x, h.y), Vector2(-h.x, -h.y)],
		[Vector2(-h.x, h.y), flap], [flap, Vector2(h.x, h.y)]]

## The rule under the time, fading out at its ends, with a short tick over each column.
static func rule_lines() -> Array:
	return [[Vector2(-RULE_HALF, RULE_Y), Vector2(RULE_HALF, RULE_Y), true],
		[Vector2(-SIDE_X, RULE_Y - TICK), Vector2(-SIDE_X, RULE_Y + TICK)],
		[Vector2(0.0, RULE_Y - TICK), Vector2(0.0, RULE_Y + TICK)],
		[Vector2(SIDE_X, RULE_Y - TICK), Vector2(SIDE_X, RULE_Y + TICK)]]
