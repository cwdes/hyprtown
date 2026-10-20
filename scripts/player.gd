extends CharacterBody3D
signal interact_requested
## The screen key (C by default, Settings.screen_key()): use the screen in view (scripts/browser/screen_use.gd).
signal screen_requested
signal destination_requested(index: int)
signal panel_close_requested
## Esc, W A S D or Space while seated (scripts/seating/seating.gd holds the body): get up.
signal get_up_requested
## Walking keys held for STUCK_SECONDS without getting anywhere (usability fix 11): `nudged` says whether the body was
## eased a step aside to free it. The world says what to do (scripts/world.gd on_stuck()).
signal stuck(nudged: bool)

const SPEED := 5.0
const RUN_SPEED := 8.5
const GRAVITY := 18.0
## Space jumps, from the ground only: about JUMP_HEIGHT metres (the feet clear a low rock or a step, never a rail, which
## stands 1.05 m), up and down in about half a second. Just after walking off an edge (COYOTE seconds) still counts as
## on the ground, and a press just before landing (BUFFER seconds) jumps on landing. In the air the way you were going
## carries on, steered by WASD at AIR_STEER metres per second per second (on the ground the keys set it outright).
const JUMP_HEIGHT := 0.55
const COYOTE := 0.12
const BUFFER := 0.12
const AIR_STEER := 14.0
## The eye: its height over the feet, and how quickly (per second) it follows the body up and down, so a landing, a
## step down or rough rock underfoot eases the view rather than jolting it (never more than EYE_LAG metres behind).
const EYE := 1.7
const EYE_FOLLOW := 18.0
const EYE_LAG := 0.2
## Weight underfoot (DECISIONS 114): the body takes EASE_IN seconds to reach its pace from a standstill and EASE_OUT to
## stop (the keys ask for a pace, the body gets there), so starts and stops read as a body, not a switch. The view is
## never smoothed (the mouse turns it at once); only the body is.
const EASE_IN := 0.2
const EASE_OUT := 0.15
## The optional camera motion ("?" sheet, 0..1, off by default and with Reduce Motion): each footstep dips the eye BOB
## metres at full (a landing LANDING_BOB), down and back over BOB_TIME seconds, vertical only, locked to the steps.
const BOB := 0.012
const LANDING_BOB := 0.03
const BOB_TIME := 0.32
## A travel is a quick fade from dark (FADE seconds), not a jump cut.
const FADE := 0.22
const TRAVEL_DARK := Color(0.02, 0.025, 0.03)
## Unsticking (usability fix 11): held keys that move the body less than STUCK_PACE of what they ask for, for
## STUCK_SECONDS, count as stuck (a trunk in the ferns, a cleft between boulders, the water's edge); the body is then
## eased NUDGE metres aside, over NUDGE_TIME, the free way nearest to where you were going (never into the sea).
const STUCK_SECONDS := 1.5
const STUCK_PACE := 0.15
const NUDGE := 0.8
const NUDGE_TIME := 0.3
const Settings = preload("res://scripts/ui/settings.gd")
## Bodies that notice you read where your eye is (scripts/characters/notice.gd).
const Notice = preload("res://scripts/characters/notice.gd")
## A net round the walkable ground (x, z; scripts/nordic/layout.gd's REACH).
const Layout = preload("res://scripts/nordic/layout.gd")
const BOUNDS := Layout.REACH
const HOME := Vector3.ZERO
const LOOK_SENSITIVITY := 0.0025
## The world sets these from its bake (scripts/world.gd): the net round the walkable ground, the height below which the
## player has fallen off the world, and where that brings them back to, facing `home_look`.
var bounds: Rect2 = BOUNDS
var fall_net: float = Layout.FALL_NET
var home := HOME
var home_look := HOME + Vector3(0, 1.7, -20)
## Open water's surface (the sea), or NAN where there is none (a test's stage). The player wades at most `wade`
## metres deep: a step that would take them deeper is not taken (nor one off a boardwalk's edge over the water), so the
## sea itself stops them, with no wall anywhere. Along the water's edge they slide rather than stop.
var sea_level := NAN
var wade := 0.35
var panel_open := false
var camera: Camera3D
var window_has_focus := true
## Seconds since the feet were last on the ground, and since Space was last pressed for a jump (INF: not waiting).
var since_floor := 0.0
var since_jump_press := INF
## Whether the body has left the ground by jumping (no second jump until it lands).
var jumped := false
## The eye's height as drawn (it follows the body, EYE_FOLLOW), NAN until placed.
var _eye_y := NAN
## Where the feet last stood on ground no deeper in the sea than `wade` (_keep_out_of_the_deep), or nowhere yet.
var _last_dry := Vector3.INF
## While seated (scripts/seating/seating.gd): the body is held (no walking, no jumping), the eye is at `eye_hold` (the
## seated body's eyes) rather than over the feet, and looking round turns at most `look_range` radians either way
## from `look_centre` (the way the seat faces; NAN: no limit). Esc, W A S D and Space ask to get up.
var held := false
var eye_hold: Variant = null
var look_centre := NAN
var look_range := PI
## The pace the body has now (flat, m/s and direction), easing toward what the keys ask for.
var walk := Vector3.ZERO
## The last footstep's dip: seconds since it (INF: none), and how deep (metres).
var _bob_since := INF
var _bob_depth := 0.0
var _fade: ColorRect
## Seconds the keys have asked to walk without getting anywhere, and the nudge under way (its direction and time left).
var stuck_for := 0.0
var _nudge := Vector3.ZERO
var _nudge_left := 0.0

func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = Settings.field_of_view()
	camera.current = true
	# The eye is placed every frame from the body (_process): mouse look turns it at once, every frame, while the body
	# moves at the physics rate and is drawn interpolated between its ticks. Turning a body drawn interpolated only
	# reaches the screen through the interpolation, unevenly within each tick (smooth but late, then caught up): a
	# judder in every turn of the view on a screen faster than the physics.
	camera.top_level = true
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	_place_eye(0.0)
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.7
	collider.shape = shape
	collider.position.y = 0.85
	add_child(collider)
	# Keeps the feet on a ramp going down. Stepping off a floor onto the top of a steep stair takes
	# up to 18 cm in a frame at a run, and each frame on it 11 cm; with the default 10 cm the player left the
	# stair at the top and fell most of the way down.
	floor_snap_length = 0.3
	# The same speed up a ramp as on the flat. By default the controller slows on the way up, and against the
	# guard on a stair's inner edge, where the steepest stairs are 37 degrees, it stopped there for a second.
	floor_constant_speed = true

func _input(event: InputEvent) -> void:
	# Escape and RMB release are global: GUI focus must never trap the pointer. Escape closes the panel
	# (a chat keeps its draft) from anywhere, even a text field.
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_SPACE and wants_jump(event):
			request_jump()
			# Before the interface sees it: a button clicked earlier keeps the focus, and Space would press it again.
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE:
			# Except while an input method is composing (Japanese, Chinese...): there Esc cancels the composition.
			var focused := get_viewport().gui_get_focus_owner()
			if (focused is TextEdit and (focused as TextEdit).has_ime_text()) or (focused is LineEdit and (focused as LineEdit).has_ime_text()):
				return
			if held and not panel_open:
				# Seated with nothing open: Esc gets up (with a panel open it closes the panel, as ever).
				get_up_requested.emit()
				get_viewport().set_input_as_handled()
				return
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			panel_close_requested.emit()
			get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## Single-key shortcuts reach here only when no control took the key, and act only when no text field has
## the keyboard (WCAG 2.1.4); with a modifier held they are left for the system.
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and not keyboard_is_busy() and not (key.ctrl_pressed or key.meta_pressed or key.alt_pressed):
		# Physical keys, like WASD: the same positions on every keyboard layout.
		if key.physical_keycode >= KEY_1 and key.physical_keycode <= KEY_9:
			# Travel works over an open panel too, as clicking a place does; the panel closes, drafts stay.
			destination_requested.emit(key.physical_keycode - KEY_1)
			get_viewport().set_input_as_handled()
		elif key.physical_keycode == KEY_E and not panel_open:
			interact_requested.emit()
			get_viewport().set_input_as_handled()
		elif key.physical_keycode == Settings.screen_key() and not panel_open:
			screen_requested.emit()
			get_viewport().set_input_as_handled()
		elif held and not panel_open and key.physical_keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE]:
			# Walking (or jumping) off a seat: get up first.
			get_up_requested.emit()
			get_viewport().set_input_as_handled()
	if panel_open:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			var focused := get_viewport().gui_get_focus_owner()
			if focused:
				focused.release_focus()
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * LOOK_SENSITIVITY)
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * LOOK_SENSITIVITY, -1.1, 1.0)
		limit_look()

## Keeps the view within `look_range` of `look_centre` (seated: a natural turn of the head and shoulders).
func limit_look() -> void:
	if is_nan(look_centre):
		return
	var turned := wrapf(rotation.y - look_centre, -PI, PI)
	rotation.y = look_centre + clampf(turned, -look_range, look_range)

## Space jumps (from the ground, _physics_process) when the world has the keyboard: no panel open (there Space is the
## panel's, as WASD don't walk), nothing typing (a chat, a field, the browser's page: keyboard_is_busy()), no Ctrl,
## Alt or Cmd held (Shift is running), and the body walking under its own physics (not sailing, not moved by a tool).
func wants_jump(key: InputEventKey) -> bool:
	return key.pressed and not key.echo and not panel_open and not keyboard_is_busy() and is_physics_processing() \
		and not (key.ctrl_pressed or key.meta_pressed or key.alt_pressed)

## The keyboard is typing: a text field has focus (a reader counts, being a TextEdit), a control that takes
## every key has it (the Browser's page), or the window has none. A focused button or list does not count; it
## takes only Enter, Space and the arrow keys, so a button clicked with the mouse never stops you walking.
func keyboard_is_busy() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return not window_has_focus or focused is TextEdit or focused is LineEdit or (focused != null and focused.has_meta("takes_keys"))

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		window_has_focus = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		velocity.x = 0.0
		velocity.z = 0.0
		walk = Vector3.ZERO
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		window_has_focus = true

func _process(delta: float) -> void:
	_bob_since += delta
	_place_eye(delta)

## The eye over the body as drawn this frame (interpolated between physics ticks), turned by the body's yaw and the
## camera's own pitch (camera.rotation.x, which mouse look and anything restoring a view sets) as they are now.
func _place_eye(delta: float) -> void:
	if camera == null:
		return
	if eye_hold is Vector3:
		# Seated: the eye is the seated body's (scripts/seating/seating.gd), turned as ever.
		camera.global_transform = Transform3D(Basis.from_euler(Vector3(camera.rotation.x, global_rotation.y, 0.0)), eye_hold)
		_eye_y = NAN
		_tell_notice()
		return
	var feet := get_global_transform_interpolated().origin if is_inside_tree() else position
	var target := feet.y + EYE
	if is_nan(_eye_y) or delta <= 0.0 or absf(target - _eye_y) > 1.5:
		# Placed, teleported or carried: there at once.
		_eye_y = target
	else:
		_eye_y = clampf(lerpf(_eye_y, target, 1.0 - exp(-EYE_FOLLOW * delta)), target - EYE_LAG, target + EYE_LAG)
	var pitch := camera.rotation.x
	camera.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, global_rotation.y, 0.0)), Vector3(feet.x, _eye_y - bob(), feet.z))
	_tell_notice()

## Where your eye is and where it looks, for the bodies that turn their heads to you.
func _tell_notice() -> void:
	if is_inside_tree():
		Notice.eye = camera.global_position
		Notice.eye_look = -camera.global_basis.z

func _physics_process(delta: float) -> void:
	var direction := Vector3.ZERO
	if not panel_open and not keyboard_is_busy():
		var axis := Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
		direction = (basis * Vector3(axis.x, 0, axis.y)).normalized()
	else:
		# A panel opened or a field took the keyboard while Space waited: no jump later.
		since_jump_press = INF
	var speed := RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else SPEED
	if _nudge_left > 0.0:
		# Being eased aside, free of what held you: the keys wait a moment.
		_nudge_left -= delta
		walk = _nudge * (NUDGE / NUDGE_TIME)
		move(delta, _nudge, NUDGE / NUDGE_TIME)
		if _nudge_left <= 0.0:
			walk = Vector3.ZERO
		return
	ease_walk(delta, direction * speed)
	var before := global_position
	move(delta, walk.normalized(), walk.length())
	watch_stuck(delta, direction, before)
	# How long you have stood still (a body you stop in front of nods to you).
	Notice.eye_still = Notice.eye_still + delta if Vector2(velocity.x, velocity.z).length() < 0.2 else 0.0

## The body's pace eased toward `wanted` (flat m/s): EASE_IN from a standstill to a walk, EASE_OUT back (a run takes as
## long, so the push is the same share of the pace), turning as it goes.
func ease_walk(delta: float, wanted: Vector3) -> void:
	var slowing := wanted.length() < walk.length() - 0.01
	var pace := maxf(maxf(wanted.length(), walk.length()), SPEED)
	walk = walk.move_toward(wanted, pace / (EASE_OUT if slowing else EASE_IN) * delta)

## Counts the time the keys ask to walk (`direction`, flat) and the body gets almost nowhere (from `before`); past
## STUCK_SECONDS it tries to ease the body free (unstick()) and says so (`stuck`).
func watch_stuck(delta: float, direction: Vector3, before: Vector3) -> void:
	var moved := Vector2(global_position.x - before.x, global_position.z - before.z).length()
	if direction == Vector3.ZERO or held or moved >= STUCK_PACE * SPEED * delta:
		stuck_for = 0.0
		return
	stuck_for += delta
	if stuck_for >= STUCK_SECONDS:
		stuck_for = 0.0
		stuck.emit(unstick(direction))

## Eases the body NUDGE metres the free way nearest `direction` (to either side, then back), where the capsule fits
## and the ground isn't deeper in the sea than wading. Returns whether a way was found.
func unstick(direction: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var lifted := global_transform.translated(Vector3(0.0, 0.3, 0.0))
	for degrees in [55.0, -55.0, 90.0, -90.0, 125.0, -125.0, 180.0]:
		var way := direction.rotated(Vector3.UP, deg_to_rad(degrees)).normalized()
		if test_move(lifted, way * NUDGE):
			continue
		var under := _floor_below(way * NUDGE)
		if under == -INF or (not is_nan(sea_level) and under < sea_level - wade):
			continue
		_nudge = way
		_nudge_left = NUDGE_TIME
		return true
	return false

## A footstep (scripts/nordic/footsteps.gd): with camera motion on, the eye dips a little with it (`weight` 1 a step,
## more for a landing).
func footstep(weight: float) -> void:
	var amount := Settings.camera_motion()
	if amount <= 0.0:
		return
	_bob_since = 0.0
	_bob_depth = (LANDING_BOB if weight > 1.2 else BOB * weight) * amount

## How far the eye is dipped now by the last footstep (metres; 0 with camera motion off).
func bob() -> float:
	if _bob_since >= BOB_TIME or _bob_depth <= 0.0:
		return 0.0
	return _bob_depth * sin(PI * _bob_since / BOB_TIME)

## The view comes up from dark over FADE seconds (a travel: world.gd's teleport() and travel()), or `seconds`.
func fade_in(seconds: float = FADE) -> void:
	if not is_inside_tree():
		return
	_fade_layer()
	if _fade_tween:
		_fade_tween.kill()
	if not _fade.visible:
		# (Not after a fade_out(): from the travel's dark.)
		_fade.color = TRAVEL_DARK
	_fade.modulate.a = 1.0
	_fade.visible = true
	_fade_tween = create_tween()
	_fade_tween.tween_property(_fade, "modulate:a", 0.0, seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_fade_tween.tween_callback(func(): _fade.visible = false)

## The view goes dark over `seconds`, in `colour` (falling into the sea: scripts/behaviors/sea_respawn.gd, the deep
## water's green-black); fade_in() brings it back, from that colour.
func fade_out(seconds: float, colour: Color = TRAVEL_DARK) -> void:
	if not is_inside_tree():
		return
	_fade_layer()
	if _fade_tween:
		_fade_tween.kill()
	_fade.color = colour
	if not _fade.visible:
		_fade.modulate.a = 0.0
	_fade.visible = true
	_fade_tween = create_tween()
	_fade_tween.tween_property(_fade, "modulate:a", 1.0, seconds).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

var _fade_tween: Tween

func _fade_layer() -> void:
	if _fade == null:
		# Under the interface (its layers are 1 and up): the bar and the toasts stay, the world fades.
		var layer := CanvasLayer.new()
		layer.name = "TravelFade"
		layer.layer = -1
		add_child(layer)
		_fade = ColorRect.new()
		_fade.color = TRAVEL_DARK
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(_fade)

## One physics tick of walking `direction` (flat, length 1 or 0) at `speed`, with a jump if one was asked for
## (request_jump()) and the feet are on the ground: what _physics_process does with the keys, and tools/jump_probe.gd
## with directions of its own.
func move(delta: float, direction: Vector3, speed: float) -> void:
	if is_on_floor():
		since_floor = 0.0
		jumped = false
	else:
		since_floor += delta
	since_jump_press += delta
	if since_floor <= COYOTE and not jumped:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		# In the air: the way you were going carries on, and the keys steer it.
		var flat := Vector2(velocity.x, velocity.z)
		if direction != Vector3.ZERO:
			flat = flat.move_toward(Vector2(direction.x, direction.z) * speed, AIR_STEER * delta)
		velocity.x = flat.x
		velocity.z = flat.y
	velocity.y -= GRAVITY * delta
	if since_jump_press <= BUFFER and since_floor <= COYOTE and not jumped:
		velocity.y = jump_speed()
		jumped = true
		since_jump_press = INF
		since_floor = COYOTE + delta
	velocity = wade_limit(velocity, delta)
	var before := global_position
	move_and_slide()
	_keep_out_of_the_deep(before)
	# The balustrade and walls keep walkers on the terrace; this is only a net for tunnelling or a bad
	# teleport. There is no platforming: falling off the world returns you to the arrival point.
	position.x = clampf(position.x, bounds.position.x, bounds.end.x)
	position.z = clampf(position.z, bounds.position.y, bounds.end.y)
	if position.y < fall_net:
		teleport_to(home, home_look)

## `want` with its step along the ground taken out where it would lead into the sea deeper than `wade`: a ray down
## from a little ahead finds what is there (rock, deck, or the sea floor). A step toward higher ground is always taken,
## so someone already in the water can always walk out. Unchanged where there is no sea.
func wade_limit(want: Vector3, delta: float) -> Vector3:
	if is_nan(sea_level):
		return want
	var flat := Vector3(want.x, 0.0, want.z)
	if flat.length() < 0.01 or not is_inside_tree():
		return want
	var here := _floor_below(Vector3.ZERO)
	if _allowed(flat, delta, here):
		return want
	for part: Vector3 in [Vector3(want.x, 0.0, 0.0), Vector3(0.0, 0.0, want.z)]:
		if part.length() > 0.01 and _allowed(part, delta, here):
			return Vector3(part.x, want.y, part.z)
	return Vector3(0.0, want.y, 0.0)

## A step is taken if what is under it is not deeper in the sea than `wade` and, near the water, no more than a metre
## below where the player stands (no stepping off a boardwalk into the shallows to slide down the rock under them);
## or if it is higher than here, so the way out of the water is always open.
func _allowed(flat: Vector3, delta: float, here: float) -> bool:
	var below := _floor_below(flat.normalized() * 0.42 + flat * delta)
	if below > here + 0.05:
		return true
	if below < sea_level - wade:
		return false
	return below >= sea_level + 0.5 or below >= here - 1.0

## wade_limit() looks a step ahead along the way the body means to go, but a body in the air, or sliding down steep
## rock, can also be carried sideways by what it slides along: if this tick took it over water deeper than `wade` from
## anywhere shallower, it goes back to where it was across the ground (and falls or stands there). And should the
## physics ever let it through the rock of a steep shore (a body landing hard in a cleft between a boulder and the
## slope can be squeezed through), so its feet are well under the wading depth, it is back where it last stood.
func _keep_out_of_the_deep(before: Vector3) -> void:
	if is_nan(sea_level) or not is_inside_tree():
		return
	if global_position.y < sea_level - wade - 0.3 and _last_dry.is_finite():
		global_position = _last_dry
		velocity = Vector3.ZERO
		return
	var moved := Vector3(global_position.x - before.x, 0.0, global_position.z - before.z)
	var under := _floor_below(Vector3.ZERO)
	if under >= sea_level - wade:
		if is_on_floor():
			_last_dry = global_position
		return
	if moved.length() < 0.0001 or _floor_below(-moved) < sea_level - wade:
		return
	global_position = Vector3(before.x, global_position.y, before.z)
	velocity.x = 0.0
	velocity.z = 0.0

## The height of whatever is under the point `offset` away (horizontally), or -INF over nothing.
func _floor_below(offset: Vector3) -> float:
	var at := global_position + offset
	var query := PhysicsRayQueryParameters3D.create(at + Vector3(0.0, 1.2, 0.0), at - Vector3(0.0, 6.0, 0.0))
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else -INF

## Jump at the next tick on the ground (within BUFFER seconds; never in the air past COYOTE).
func request_jump() -> void:
	since_jump_press = 0.0

## The upward speed that lifts the feet JUMP_HEIGHT metres under GRAVITY.
static func jump_speed() -> float:
	return sqrt(2.0 * GRAVITY * JUMP_HEIGHT)

func teleport_to(at: Vector3, target: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	walk = Vector3.ZERO
	stuck_for = 0.0
	_nudge_left = 0.0
	since_jump_press = INF
	# Put down, not walked off an edge: no jump until the feet are on the ground there.
	since_floor = COYOTE + 1.0
	jumped = false
	look_at(Vector3(target.x, at.y, target.z))
	if camera:
		camera.rotation.x = 0
	# A teleport is a cut, not a very fast walk.
	reset_physics_interpolation()
	_eye_y = NAN
	_last_dry = Vector3.INF
	_place_eye(0.0)
