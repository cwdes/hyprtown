extends SceneTree
## The world keeps hearing the Agora server (scripts/sidecar_client.gd):
## - after a merged change loads in place (scripts/updates.gd), the connection the new world took over is greeted again
##   on a fresh one: the council's record comes back to its page (on 2026-10-13 it never did, and the Council page said
##   "Waiting for the council's record…" for good), and what the server says afterwards arrives;
## - a server that stops answering is noticed (the heartbeat), said to be offline and connected to again;
## - a connection the world stopped polling isn't called ready.
## Needs a --fake server (tools/run_tests.sh --e2e starts one):
##   AGORA_PORT=<its port> AGORA_HOME=<its home> godot --headless --path . --script tests/connection_reload_test.gd
const Wait = preload("res://tests/wait.gd")
const Updates = preload("res://scripts/updates.gd")
const SidecarClient = preload("res://scripts/sidecar_client.gd")

var errors := 0

func _initialize() -> void:
	create_timer(180.0).timeout.connect(func():
		assert(false, "the connection test timed out")
		Wait.done(self, ""))
	run.call_deferred()

func run() -> void:
	assert(OS.get_environment("AGORA_PORT") not in ["", "1", "8765"], "set AGORA_PORT to a --fake server's port")
	await after_a_load()
	await a_silent_server()
	Wait.done(self, "PASS: after a change loads in place the world is greeted again (the council's record is back) and hears what the server says next; a server that stops answering reads as offline and is connected to again; an unpolled connection isn't ready")

func after_a_load() -> void:
	change_scene_to_file("res://scenes/nordic.tscn")
	assert(await Wait.until(self, func(): return current_scene != null and current_scene.get("updates") != null, 60.0), "the world opens")
	var first: Node3D = current_scene
	var first_id := first.get_instance_id()
	assert(await Wait.until(self, func(): return first.sidecar.is_ready() and not first.ui.council_page.report.is_empty(), 30.0), "connected, and the council's record arrived")
	var old_socket: WebSocketPeer = first.sidecar.socket
	# A merged change loads in place (the Work card's "Load now"): the world goes and comes back, keeping its connection.
	first.updates.waiting["rebuild"] = {}
	first.updates.load_now()
	assert(await Wait.until(self, func(): return reloaded(first_id), 30.0), "the change loaded in place")
	var second: Node3D = current_scene
	# The new world's Council page starts empty: only the server's {"type": "council"} fills it.
	assert(await Wait.until(self, func(): return not second.ui.council_page.report.is_empty(), 10.0), "the council's record comes again after the load")
	assert(second.sidecar.socket != old_socket and second.sidecar.renewing == null and second.sidecar.is_ready(), "a fresh connection took over, ready")
	assert(await Wait.until(self, func(): return old_socket.get_ready_state() == WebSocketPeer.STATE_CLOSED, 5.0), "and the old one is closed, nothing left unread on it")
	second.ui.show_council()
	assert(second.ui.content.find_child("Loading", true, false) == null, "the Council page isn't left waiting for its record")
	# What the server says after the load arrives (requests it can only answer "no such run").
	second.sidecar.received.connect(count)
	for attempt in 3:
		assert(second.sidecar.send({"type": "timeline", "run_id": "run_nonexistent"}), "the request leaves")
	assert(await Wait.until(self, func(): return errors >= 3, 10.0), "the server's answers after the load arrive: %d of 3" % errors)
	# A connection the world stopped polling hears nothing: it isn't ready, whatever it last heard.
	second.sidecar.set_process(false)
	second.sidecar.polled_msec -= SidecarClient.STALL_MSEC + 1000
	assert(not second.sidecar.is_ready(), "an unpolled connection isn't ready")
	second.sidecar.set_process(true)
	assert(await Wait.until(self, func(): return second.sidecar.is_ready(), 3.0), "polled again, it is")

func count(message: Dictionary) -> void:
	if str(message.get("type", "")) == "error":
		errors += 1

## A new world is up in place of the first, and the load is over.
func reloaded(first_id: int) -> bool:
	return current_scene != null and current_scene.get_instance_id() != first_id and current_scene.get("updates") != null and root.get_node_or_null(Updates.DRIVER) == null

## A stand-in server that greets the world and then stops answering, even its pings: the world says it is offline and
## connects again.
func a_silent_server() -> void:
	var server := TCPServer.new()
	assert(server.listen(0, "127.0.0.1") == OK, "a stand-in server listens")
	var client: Node = SidecarClient.new()
	client.heartbeat_seconds = 0.5
	client.retry_seconds = 0.5
	root.add_child(client)
	client.port = server.get_local_port()  # after _ready, which takes AGORA_PORT
	client.connect_now()
	var peers: Array[WebSocketPeer] = []
	var answering := true
	var greeted := false
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline and not (greeted and client.state == "offline" and peers.size() >= 2):
		await process_frame
		while server.is_connection_available():
			var peer := WebSocketPeer.new()
			peer.accept_stream(server.take_connection())
			peers.append(peer)
		if answering and not peers.is_empty():
			var peer := peers[0]
			peer.poll()
			if peer.get_ready_state() == WebSocketPeer.STATE_OPEN and peer.get_available_packet_count() > 0:
				peer.get_packet()  # its auth
				peer.send_text(JSON.stringify({"type": "ready", "live": false, "contractors": []}))
				peer.poll()
		if not greeted and client.is_ready():
			greeted = true
			answering = false  # from now on it says nothing, and answers no ping
	assert(greeted, "the stand-in greeted the world")
	assert(client.state == "offline", "a server that stopped answering reads as offline: " + client.state)
	assert(peers.size() >= 2, "and the world connected to it again")
	client.queue_free()
	server.stop()
