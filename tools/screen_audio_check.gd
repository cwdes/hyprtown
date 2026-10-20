extends SceneTree
## Where a browser screen's sound comes from (scripts/browser/world_screen.gd's speakers): the lodge screen plays a
## steady tone (tests/fixtures/browser/tone.html: 440 Hz left channel, 660 Hz right), and the player stands at places
## in front of it, facing it, while what the game mixes is captured on the master bus. Prints, for each place, the level
## of each output channel (dB), and in each the page's left tone (440 Hz) against its right one (660 Hz): louder close
## by, quieter further off, and the page's left channel louder in your left ear (its speaker is at the screen's left).
## Headless is fine (the mix runs on the dummy driver).
##   AGORA_BROWSER_FLAGS=--autoplay-policy=no-user-gesture-required godot --headless --path . --script tools/screen_audio_check.gd
## Needs tools/build_browser.sh. Prints "AUDIO <place> ..." lines and "AUDIO DONE".
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const WorldScreen = preload("res://scripts/browser/world_screen.gd")

## Places in the screen's frame (x: its right, z: out into the room), metres.
const PLACES := [["centre 1.5 m", Vector2(0.0, 1.5)], ["centre 3 m", Vector2(0.0, 3.0)], ["centre 6 m", Vector2(0.0, 6.0)],
	["centre 12 m", Vector2(0.0, 12.0)], ["centre 24 m", Vector2(0.0, 24.0)], ["left 2 m", Vector2(-1.6, 2.0)],
	["right 2 m", Vector2(1.6, 2.0)]]

var server_pid := -1

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	if not BrowserEngine.built():
		print("AUDIO the browser isn't built (tools/build_browser.sh)")
		quit(1)
		return
	OS.set_environment("AGORA_HOME", OS.get_environment("HOME").path_join(".cache/agora-browser/check-home"))
	var port := 20000 + randi() % 2000
	server_pid = OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
		ProjectSettings.globalize_path("res://tests/fixtures/browser")])
	await create_timer(0.8).timeout
	WorldScreen.run_headless = true
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var screen = scene.browser_screens.screens[0]
	screen.home_url = "http://127.0.0.1:%d/tone.html" % port
	if not screen.wake():
		print("AUDIO the screen didn't wake: ", BrowserEngine.status())
		finish(1)
		return
	var view = screen.current()
	view.navigate(screen.home_url)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	AudioServer.add_bus_effect(0, capture)
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline and not view.is_playing_audio():
		await process_frame
	await create_timer(1.0).timeout
	print("AUDIO playing: %s, %s" % [view.is_playing_audio(), JSON.stringify(view.get_stats())])
	for place: Array in PLACES:
		var at: Vector2 = place[1]
		var feet: Vector3 = screen.global_transform * Vector3(at.x, -screen.floor_below, at.y)
		scene.player.teleport_to(feet + Vector3(0, 0.05, 0), screen.global_position)
		await create_timer(0.6).timeout
		capture.clear_buffer()
		await create_timer(0.5).timeout
		var frames := capture.get_buffer(capture.get_frames_available())
		var left := 0.0
		var right := 0.0
		for f in frames:
			left += f.x * f.x
			right += f.y * f.y
		var n := maxf(frames.size(), 1)
		var l := linear_to_db(sqrt(left / n))
		var r := linear_to_db(sqrt(right / n))
		# Each ear's balance of the page's two channels: + means its left channel's tone is the louder there.
		var ear_l := tone(frames, 0, 440.0) - tone(frames, 0, 660.0)
		var ear_r := tone(frames, 1, 440.0) - tone(frames, 1, 660.0)
		print("AUDIO %-12s left ear %6.1f dB (page left %+5.1f dB)   right ear %6.1f dB (page left %+5.1f dB)" % [place[0], l, ear_l, r, ear_r])
	print("AUDIO stats after: %s" % JSON.stringify(view.get_stats()))
	finish(0)

## The level (dB) of one frequency in one channel (Goertzel).
func tone(frames: PackedVector2Array, channel: int, hz: float) -> float:
	var w := TAU * hz / AudioServer.get_mix_rate()
	var c := 2.0 * cos(w)
	var s1 := 0.0
	var s2 := 0.0
	for f in frames:
		var x: float = f.x if channel == 0 else f.y
		var s0 := x + c * s1 - s2
		s2 = s1
		s1 = s0
	var power := s1 * s1 + s2 * s2 - c * s1 * s2
	return linear_to_db(sqrt(maxf(power, 1e-12)) / maxf(frames.size(), 1))

func finish(code: int) -> void:
	WorldScreen.run_headless = false
	BrowserEngine.stop()
	if server_pid > 0:
		OS.kill(server_pid)
	print("AUDIO DONE")
	quit(code)
