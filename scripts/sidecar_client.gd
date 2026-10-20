extends Node
## Connection to the local Python sidecar, which owns credentials, transcripts and memory.
## The world never talks to a model API directly.
signal state_changed(state: String, detail: String)
## The Agora server's own status (sidecar/agora_sidecar/lifecycle.py), whenever it reports it: {pid, started_at,
## started_by ("login-item", "world" or "terminal"), managed, fake, commit, subject, dirty, repo, login_item
## {installed, ...}, key {state "ok" | "missing" | "not_needed", source, detail, add_command}, code {changed, files},
## restart {state "" | "waiting" | "now", waiting_for}, log}. Kept as last seen while offline: it says how the server
## that went away was started (scripts/agora_server.gd starts some of them again).
signal server_changed(server: Dictionary)
signal received(message: Dictionary)
## The same records the sidecar enforces; the world only ever draws these.
signal charter_changed(charter: Dictionary)
signal approvals_changed(approvals: Dictionary)
## A run's latest snapshot: the only source for helpers, their status and their results.
signal run_changed(run: Dictionary)
## A change opened in its own sandboxed window: {run_id, title, state, detail}.
signal preview_changed(preview: Dictionary)
## What happened while no world was connected, once per connection when anything did (sidecar/agora_sidecar/away.py):
## {since, until, items, waiting, spend, gaps}. The world keeps it for the session (scripts/away.gd).
signal since_received(digest: Dictionary)
## Genesis messaging the user's phone, as the server reports it (relay.py): {state, detail, bot, chat, pairing, last,
## settings, problem, sample, ...}. Empty while disconnected.
signal phone_changed(phone: Dictionary)
## The Mailman's mail desk whenever the server reports it (scripts/ui/pages/mail.gd draws it). A request the
## server refused comes back to this world alone with a "notice" saying why.
signal mail_changed(mail: Dictionary)
## Questions contractors asked Genesis, up the org chart (sidecar/agora_sidecar/questions.py): {waiting, items}.
## Empty of items while disconnected.
signal questions_changed(questions: Dictionary)
## What Genesis spent today on its own initiative and its daily caps (sidecar/agora_sidecar/oversight.py): {date,
## caps, spent, left, by_purpose}. Empty while disconnected.
signal genesis_changed(genesis: Dictionary)
## Builder's engine (sidecar/agora_sidecar/claude_code.py): {engine, chosen, cli, note, caps, date, runs_today, limit}:
## the owner's Claude Code or the API, and why. Empty while disconnected.
signal builder_changed(builder: Dictionary)
## The repository against GitHub: ahead, behind, publishing and syncing (sidecar/agora_sidecar/publish.py). Empty
## while disconnected.
signal repo_changed(repo: Dictionary)
## What voice can do on the server (sidecar/agora_sidecar/voice/service.py): {local: {stt, tts}, cloud: {stt, tts},
## models, fetch}, each part {ready, detail}. Empty while disconnected.
signal voice_changed(voice: Dictionary)
## Trust levels (charter v2, DECISIONS 140), sent only by a server that has them; a v1 server sends none of these.
## Each contractor's daily budget and today's use: {date, agents: {id: {budget, usd, tasks, reached}}}.
signal budgets_changed(budgets: Dictionary)
## What contractors did on their own at "Do and tell me": {unread, items: [{id, at, contractor_id, capability, text,
## read}]}, newest first.
signal reports_changed(reports: Dictionary)
## The Permissions page's answers: {state: "preview" | "saved" | "refused" | "unchanged" | "history", token?, changes?,
## detail?, history?}. A preview and a refusal come to this world alone.
signal permissions_changed(answer: Dictionary)
## Each agent's models (sidecar/agora_sidecar/models.py, DECISIONS 141): {agents: [{id, name, chat, background,
## chat_default, background_default}], choices: [{id, label}], prices: {id: {input, output, cache_read, long?}}}.
## Empty while disconnected, and from a server that predates them.
signal models_changed(models: Dictionary)
## Threads between agents (sidecar/agora_sidecar/threads.py): {items, spent_today, caps, model, models}. Empty while
## disconnected: then nothing is known to be under way.
signal threads_changed(threads: Dictionary)
## The task board (sidecar/agora_sidecar/board.py, DECISIONS 201): {items [owner cards: {id, title, goal, done_when,
## state, poster, assignee, supervisor, parent, job_id, authority, tainted, private, scope, envelope, entries, last, ...}],
## live, sample}. Empty while disconnected: then nothing is known to be under way. An item whole ("board_item"), each
## new entry ("board_entry") and a refused owner action ("board_refused") come through `received`.
signal board_changed(board: Dictionary)
## Genesis' rounds (sidecar/agora_sidecar/rounds.py): {settings, items, running}. Empty while disconnected.
signal rounds_changed(rounds: Dictionary)
## The owner's SEC contact email (sidecar/agora_sidecar/webread.py, About → SEC EDGAR): "" while none is set. A save
## the server refused comes back to this world with a `notice` saying why (and the value unchanged).
signal sec_contact_changed(value: String, notice: String)
## The Project Lab (sidecar/agora_sidecar/lab.py): {state, project, dashboards, board {cards, strings}, foia, findings,
## intake, changed, run, sample}. Kept as last seen while offline, with its run's state cleared (nothing is known to be
## under way).
signal lab_changed(lab: Dictionary)
## Watches agents keep for the owner (sidecar/agora_sidecar/watches.py): {items [{id, agent_id, kind, ref, title, about,
## tell, status, created_at, hits, last_hit, ...}], settings}. Kept as last seen while offline.
signal watches_changed(watches: Dictionary)
## Agents coming to find the owner (presence.py): {items [{id, agent_id, walker, message, card {kind, id}, urgency,
## status "coming" | "waiting" | "pending" | "delivered" | "phoned" | "batched" | "missed", ...}]}. Empty offline:
## then nobody is known to be coming.
signal finds_changed(finds: Dictionary)
## Agents using their tools in a conversation turn (sidecar/agora_sidecar/activity.py): {agent id: {agent_id, turn,
## channel, since, state "tool" | "thinking", tool, action, label, detail, started, steps}}, one per agent from its
## turn's first tool call to the turn's end. Empty offline: then nobody is known to be at work.
signal activity_changed(activity: Dictionary)
## Jobs (sidecar/agora_sidecar/jobs.py, DECISIONS 159): {items [{id, agent_id, title, goal, plan, deliverable, may,
## still_asks, limits, engine, state "proposed" | "running" | "waiting" | "paused" | "done" | "stuck" | "failed" |
## "out_of_limits" | "stopped" | "rejected", line, activity, paused_until, runs [{n, ref, status, reason, verdict, model,
## started_at, log, counted}], outcome {did, found, changed, next, counts, links}, private, trigger}], live}. Kept as last
## seen while offline.
signal jobs_changed(jobs: Dictionary)
## Agents' standing triggers (sidecar/agora_sidecar/triggers.py): {items [{id, agent_id, event, label, does, paused,
## ready, why, today, per_day, queued, last [{at, outcome, job_id, why}]}]}.
signal triggers_changed(triggers: Dictionary)
## Errands (sidecar/agora_sidecar/errands.py, DECISIONS 166): {items [{id, from, to, purpose, anchor, carries, subject,
## headline, state "queued" | "walking" | "talking" | "accepted" | "declined" | "working" | "done" | "stuck", travel
## {from_place, to_place, seconds, depart_at, arrive_at, waiting}, lines [{who, text, at}], child_job_id, outcome}]}:
## agents walking to each other along routes, from records (scripts/errands.gd walks the live ones).
signal errands_changed(errands: Dictionary)
## The Workshop's terminal (sidecar/agora_sidecar/terminal.py, DECISIONS 274): {available, why, state
## "hidden" | "shown", reason ("asked" | "focus" | "moved" | "closed" | "game" | "left" | "stopped"), focused, sessions
## [{name, folder, state "working" | "waiting" | "idle" | "unknown", waiting_for, kind}], sessions_known, sessions_note,
## answer "shown" | "refused" and detail only to the world that asked}. The world can only ask to show it over the glass
## or hide it (terminal_action): its keys go from the keyboard to the compositor to the owner's terminal, never through
## the game.
signal terminal_changed(terminal: Dictionary)
## A chart the world asked for arrived (sidecar/agora_sidecar/charts.py, DECISIONS 203): charts[chart_key(id, place)]
## holds {"chart": the record as the server lets that place have it, "names": its refs in words, "texture": its
## picture} or {"missing": true}. The place is where the card shows (the agent whose chat it is in, or "board"): the
## server sends a private lane's chart whole only in its own lane, else counts only.
signal chart_received(key: String)

const URL := "ws://127.0.0.1:%d"
const RETRY_SECONDS := 3.0
## The connection pings the server this often; a ping still unanswered when the next is due closes it (Godot's
## WebSocketPeer heartbeat), so a server that stopped answering reads as offline within two of these and is connected
## to again, rather than leaving a world that looks connected but hears nothing.
const HEARTBEAT_SECONDS := 15.0
## A connection this world stopped polling (the node left the tree, or stopped processing) is not "ready", whatever it
## last heard: after this long without a poll, is_ready() says so.
const STALL_MSEC := 5000
## While the user is active, the server hears so at most this often; once they have been idle for the server's
## "away after" minutes (or no world is connected), Genesis messages their phone instead of the world.
const PRESENCE_SECONDS := 30.0
## A gamepad's stick or trigger counts as the user once past this (a resting stick drifts a little).
const PAD_DEADZONE := 0.3

var port := 8765
var socket := WebSocketPeer.new()
## "offline" or "ready"; whether a real model runs is the separate `live` flag.
var state := "offline"
var live := false
var model := ""
## The server's status as it last reported it (see server_changed); {} until one has.
var server := {}
## The server closed the connection to restart (close code 4012, lifecycle.RESTART_CLOSE): it is expected back.
var restarting := false
## Seconds between attempts to connect; shorter while the world is starting the server.
var retry_seconds := RETRY_SECONDS
var conversational: Array = []
var charter := {}
var approvals := {"pending": 0, "items": []}
var runs := {}
## The phone relay as the server last reported it; {} while disconnected.
var phone := {}
## When the user last touched the world, and when the server last heard of it (ticks, ms).
var last_input_msec := 0
var presence_sent_msec := -1
## The mail desk as the server last reported it: {status: {state, detail, address, ...}, counts, important, lists,
## tidy, spend_today}. Kept as last seen while offline, with no status: then nothing is known to be under way.
var mail := {}
## Questions up the org chart as the server last reported them (see questions_changed).
var questions := {"waiting": 0, "items": []}
## Genesis' caps and today's spend as the server last reported them (see genesis_changed); {} while disconnected.
var genesis := {}
## Builder's engine as the server last reported it (see builder_changed); {} while disconnected.
var builder := {}
## The repository's GitHub status as the server last reported it (see repo_changed); {} while disconnected.
var repo := {}
## Where the agent screens' pages are, with this server run's key (the `ready` message's `screens`; screens.py): for
## the agent screens' own browser profile alone. "" until a server that serves them has said.
var screen_pages := ""
## Voice as the server last reported it (see voice_changed); {} while disconnected.
var voice := {}
## See budgets_changed and reports_changed; {} until a server that has them sends them.
var budgets := {}
var reports := {}
## See models_changed.
var models := {}
## Threads between agents and Genesis' rounds as the server last reported them; {} while disconnected.
var threads := {}
var rounds := {}
## The task board as the server last reported it (see board_changed); {} while disconnected.
var board := {}
## The SEC contact email as the server last reported it (see sec_contact_changed); known once it has.
var sec_contact := ""
var sec_contact_known := false
## The Project Lab as the server last reported it (see lab_changed).
var lab := {}
## Charts asked for (chart_open), by chart_key(id, place): {"chart", "names", "texture"}, {"missing": true}, or
## {"pending": true} while asked.
var charts := {}
## See watches_changed and finds_changed.
var watches := {}
var finds := {}
var activity := {}
## See jobs_changed.
var jobs := {}
## See triggers_changed.
var triggers := {}
## See errands_changed.
var errands := {}
## See terminal_changed; {} until a server that has the terminal says.
var terminal := {}
## Nodes in this group are hidden for the frame a picture of the window is taken (capture_view): words on the
## Workshop's glass (its sessions) never go to the phone.
const PRIVATE_IN_PICTURES := "private_in_pictures"
## Whether the server allows scripted sample runs (the `ready` message's `demo`: --fake or AGORA_DEMO=1). Off, the
## sample button isn't offered and no sample shows among real work.
var demo := false
## Where the owner is, for the server's presence report besides the idle time: {place, busy} (scripts/finds.gd keeps
## it). Position is never a grant; the server keeps it in memory only.
var presence_info := {}
var auth_sent := false
## A second connection opened while this one still serves (renew()): it takes over once the server greets it.
var renewing: WebSocketPeer = null
var renew_auth_sent := false
## The connection a renewal replaced, polled until its close is done (what it still hears is old news).
var retiring: WebSocketPeer = null
## When _process last polled the connection (ticks, ms); 0 before it ever has.
var polled_msec := 0
## Seconds between heartbeats (HEARTBEAT_SECONDS; a test shortens it).
var heartbeat_seconds := HEARTBEAT_SECONDS
var retry_timer := 0.0
var request_counter := 0
## False in a preview window: that is a copy of the world to walk around in, not a client of the server.
var enabled := true
## Tests only (tests/voice_test.gd): an array here collects what send() would have sent, and nothing is sent.
var outbox = null

func _ready() -> void:
	var env_port := OS.get_environment("AGORA_PORT")
	if env_port.is_valid_int():
		port = env_port.to_int()
	if enabled:
		connect_now()

func home_dir() -> String:
	var configured := OS.get_environment("AGORA_HOME")
	if configured != "":
		return configured
	var home := OS.get_environment("HOME")
	if home == "":
		home = OS.get_environment("USERPROFILE")
	return home.path_join(".agent-agora")

func read_token() -> String:
	var path := home_dir().path_join("sidecar.token")
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path).strip_edges()

func connect_now() -> void:
	socket = new_socket()
	auth_sent = false
	if socket.connect_to_url(URL % port) != OK:
		set_state("offline", "Could not open a connection.")

func new_socket() -> WebSocketPeer:
	var peer := WebSocketPeer.new()
	# Runs arrive with their results, whole diffs included: at Godot's default 64 KB a single big one closed
	# the connection, and every reconnect failed the same way.
	peer.inbound_buffer_size = 16 * 1024 * 1024
	# A picture of the owner's view (capture_view) is a few hundred KB; Godot's default send buffer is 64 KB.
	peer.outbound_buffer_size = 1024 * 1024
	peer.heartbeat_interval = heartbeat_seconds
	return peer

## Hears the server's greeting again without going offline: a second connection opens while this one still serves,
## and takes over (this one closes) once the server has said "ready" on it; everything the server greets a world with
## follows (the charter, the runs, the council, the board, the Lab...). For a world that took this connection over
## from the last one (an in-place load, scripts/updates.gd): its pages heard none of that. Offline, the next
## connection is greeted anyway.
func renew() -> void:
	if not enabled or outbox != null or state != "ready" or renewing != null:
		return
	renewing = new_socket()
	renew_auth_sent = false
	if renewing.connect_to_url(URL % port) != OK:
		renewing = null

## The renewing connection: authenticated once open; what it hears before the server's "ready" also reached the one
## still serving (every world hears the same news), so it is dropped. Its "ready" makes it the connection: what the old
## one still holds is heard first, then it closes. If it fails, the old one simply carries on.
func poll_renewal() -> void:
	renewing.poll()
	match renewing.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not renew_auth_sent:
				renew_auth_sent = true
				renewing.send_text(JSON.stringify({"type": "auth", "token": read_token()}))
			while renewing.get_available_packet_count() > 0:
				var raw := renewing.get_packet().get_string_from_utf8()
				var message = JSON.parse_string(raw)
				if not (message is Dictionary and message.get("type") == "ready"):
					continue
				socket.poll()
				while socket.get_ready_state() == WebSocketPeer.STATE_OPEN and socket.get_available_packet_count() > 0:
					handle(socket.get_packet().get_string_from_utf8())
				socket.close(1000, "Renewed")
				retiring = socket
				socket = renewing
				renewing = null
				auth_sent = true
				handle(raw)
				return
		WebSocketPeer.STATE_CLOSED:
			renewing = null

func set_state(next: String, detail: String) -> void:
	if next == "ready":
		restarting = false
	if next == state and detail == "":
		return
	state = next
	if state != "ready":  # an answer asked for before it went away won't come: ask again when it's back
		for chart_id in charts.keys().filter(func(id): return charts[id].has("pending")):
			charts.erase(chart_id)
	state_changed.emit(state, detail)

func _process(delta: float) -> void:
	if not enabled:
		return
	polled_msec = Time.get_ticks_msec()
	if renewing != null:
		poll_renewal()
	if retiring != null:
		retiring.poll()
		while retiring.get_available_packet_count() > 0:
			retiring.get_packet()
		if retiring.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			retiring = null
	socket.poll()
	match socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not auth_sent:
				auth_sent = true
				socket.send_text(JSON.stringify({"type": "auth", "token": read_token()}))
			while socket.get_available_packet_count() > 0:
				handle(socket.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			renewing = null
			if state != "offline":
				var reason := socket.get_close_reason()
				if reason == "" and socket.get_close_code() == -1 and state == "ready":
					reason = "Lost the connection to the Hyprtown server: it stopped answering, or went away."
				restarting = socket.get_close_code() == 4012
				# Pending counts are unknowable while disconnected; the charter stays as last seen.
				approvals = {"pending": 0, "items": []}
				phone = {}
				questions = {"waiting": 0, "items": []}
				genesis = {}
				builder = {}
				repo = {}
				voice = {}
				models = {}
				threads = {}
				rounds = {}
				board = {}
				finds = {}
				finds_changed.emit(finds)
				activity = {}
				activity_changed.emit(activity)
				if not mail.is_empty():
					# Nothing is known to be under way; whether it was the made-up mailbox still is.
					mail["status"] = {"sample": mail.get("status", {}).get("sample", false)}
				set_state("offline", reason if reason != "" else "Sidecar not running.")
				approvals_changed.emit(approvals)
				phone_changed.emit(phone)
				mail_changed.emit(mail)
				questions_changed.emit(questions)
				genesis_changed.emit(genesis)
				builder_changed.emit(builder)
				repo_changed.emit(repo)
				voice_changed.emit(voice)
				models_changed.emit(models)
				threads_changed.emit(threads)
				rounds_changed.emit(rounds)
				board_changed.emit(board)
				if not lab.is_empty():
					lab["run"] = {}
					lab["offline"] = true
				lab_changed.emit(lab)
			retry_timer += delta
			if retry_timer >= retry_seconds:
				retry_timer = 0.0
				connect_now()

func handle(raw: String) -> void:
	var message = JSON.parse_string(raw)
	if typeof(message) != TYPE_DICTIONARY:
		return
	match message.get("type"):
		"ready":
			live = message.get("live", false)
			demo = message.get("demo", not live)
			model = message.get("model", "")
			conversational = message.get("contractors", [])
			screen_pages = str(message.get("screens", ""))
			set_state("ready", "")
			send_presence()
		"charter":
			charter = message
			conversational = charter["contractors"].map(func(record): return record["id"])
			charter_changed.emit(charter)
		"capture":
			capture_view(str(message.get("id", "")))
		"approvals":
			approvals = message
			approvals_changed.emit(approvals)
		"runs":
			for run in message["items"]:
				runs[run["id"]] = run
				run_changed.emit(run)
		"run":
			runs[message["id"]] = message
			run_changed.emit(message)
		"preview":
			preview_changed.emit(message)
		"server":
			server = message
			server_changed.emit(server)
		"since":
			since_received.emit(message)
		"phone":
			phone = message
			phone_changed.emit(phone)
		"mail":
			mail = message.duplicate()
			mail.erase("notice")
			mail_changed.emit(message)
		"questions":
			questions = message
			questions_changed.emit(questions)
		"genesis":
			genesis = message
			genesis_changed.emit(genesis)
		"builder":
			builder = message
			builder_changed.emit(builder)
		"repo":
			# A notice answers one click of this world's (a refused Publish): passed on once, never kept.
			repo = message.duplicate()
			repo.erase("notice")
			repo_changed.emit(message)
		"voice":
			voice = message
			voice_changed.emit(voice)
		"budgets":
			budgets = message
			budgets_changed.emit(budgets)
		"reports":
			reports = message
			reports_changed.emit(reports)
		"permissions":
			permissions_changed.emit(message)
		"models":
			models = message
			models_changed.emit(models)
		"threads":
			threads = message
			threads_changed.emit(threads)
		"rounds":
			rounds = message
			rounds_changed.emit(rounds)
		"board":
			board = message
			board_changed.emit(board)
		"lab":
			lab = message.duplicate()
			lab_changed.emit(lab)
		"sec_contact":
			sec_contact = str(message.get("value", ""))
			sec_contact_known = true
			sec_contact_changed.emit(sec_contact, str(message.get("notice", "")))
		"watches":
			watches = message
			watches_changed.emit(watches)
		"finds":
			finds = message
			finds_changed.emit(finds)
		"activity":
			activity = {}
			for record in message.get("items", []):
				if record is Dictionary and str(record.get("agent_id", "")) != "":
					activity[str(record["agent_id"])] = record
			activity_changed.emit(activity)
		"jobs":
			jobs = message
			jobs_changed.emit(jobs)
		"triggers":
			triggers = message
			triggers_changed.emit(triggers)
		"errands":
			errands = message
			errands_changed.emit(errands)
		"chart":
			take_chart(message)
		"terminal":
			terminal = message
			terminal_changed.emit(message)
	received.emit(message)

## An agent came to find the owner (presence.py): "waiting" (there, but the owner is busy), "delivered" (the owner got
## it: `how` "in_person" or "toast", `ack` "opened", "spoke" or "seen"), "unseen" (said, not taken in: missed), from
## the Missed list "opened" / "cleared", or "previewed" (a screen's overlay showed it: neither delivered nor missed).
func find_report(find_id: String, action: String, how: String = "", ack: String = "") -> bool:
	var payload := {"type": "find", "action": action, "id": find_id}
	if how != "":
		payload["how"] = how
	if ack != "":
		payload["ack"] = ack
	return send(payload)

## The owner opened a subject's page ("job:<id>", "card:<id>", "question:<id>": a job's page, a card or a question in
## Work): its notices need not be brought (presence.py opened(); it settles nothing, DECISIONS 256). `ids`: the notices
## about it this world knew of (only those); none, every open one.
func subject_opened(subject: String, ids: Array = []) -> bool:
	var payload := {"type": "subject_opened", "subject": subject}
	if not ids.is_empty():
		payload["ids"] = ids
	return send(payload)

## The owner cancels a watch (watches.py).
func cancel_watch(watch_id: String) -> bool:
	return send({"type": "watches", "action": "cancel", "id": watch_id})

## The owner's SEC contact email ("" clears it): the server checks it and reports the value it keeps. False when it
## could not be sent.
func save_sec_contact(value: String) -> bool:
	return send({"type": "sec_contact", "value": value})

## The Project Lab (lab.py): "refresh" (look at the project again now) or "seen" (mark what changed as seen).
func lab_action(action: String) -> bool:
	return send({"type": "lab", "action": action})

## Where a chart's copy for a place is kept in `charts`.
static func chart_key(chart_id: String, place: String) -> String:
	return chart_id + "@" + place

## Asks the server for a chart (charts.py) for the place its card shows, unless it is here or asked for already;
## chart_received says when it is.
func chart_open(chart_id: String, place: String = "") -> bool:
	var key := chart_key(chart_id, place)
	var known: Dictionary = charts.get(key, {})
	if known.has("chart") or known.has("pending"):
		return true
	if not send({"type": "chart", "id": chart_id, "in": place}):
		return false
	charts[key] = {"pending": true}
	return true

## The server's chart for a place: its record as that place may have it, its refs in words, and its PNG made a
## texture here (nothing else is decoded or loaded).
func take_chart(message: Dictionary) -> void:
	var chart_id := str(message.get("id", ""))
	if chart_id == "":
		return
	var key := chart_key(chart_id, str(message.get("in", "")))
	if message.get("missing", false) or not message.get("chart") is Dictionary:
		charts[key] = {"missing": true}
	else:
		var image := Image.new()
		var texture: Texture2D = null
		if str(message.get("png", "")) != "" and image.load_png_from_buffer(Marshalls.base64_to_raw(str(message["png"]))) == OK:
			texture = ImageTexture.create_from_image(image)
		charts[key] = {"chart": message["chart"], "texture": texture,
			"names": message.get("names", {}) if message.get("names") is Dictionary else {}}
	chart_received.emit(key)

## The owner stops a job and its run (jobs.py).
func stop_job(job_id: String) -> bool:
	return send({"type": "jobs", "action": "stop", "id": job_id})

## The owner pauses or resumes a standing trigger (triggers.py): `action` "pause" or "resume".
## The Workshop's terminal: "show" with {"rect": the glass in the window's pixels, "window": its size}, or
## "hide" (terminal_changed).
func terminal_action(action: String, extra: Dictionary = {}) -> bool:
	var payload := {"type": "terminal", "action": action}
	payload.merge(extra)
	return send(payload)

func trigger_action(trigger_id: String, action: String) -> bool:
	return send({"type": "triggers", "action": action, "id": trigger_id})

## One job as the server last reported it, or {}.
func job(job_id: String) -> Dictionary:
	for item in jobs.get("items", []):
		if item is Dictionary and str(item.get("id", "")) == job_id:
			return item
	return {}

## `contractor_id`'s conversation turn using its tools (see activity_changed), or {} (also while disconnected).
func chat_work(contractor_id: String) -> Dictionary:
	if not is_ready():
		return {}
	var record = activity.get(contractor_id, {})
	return record if record is Dictionary else {}

## What the task board says the agent is doing now (sidecar board.py `work`, drawn from item states alone):
## {state: "working" | "supervising" | "blocked", item, title, sample}; {} for nothing, and offline.
func board_work(contractor_id: String) -> Dictionary:
	if not is_ready():
		return {}
	var work = board.get("work", {})
	var record = work.get(contractor_id, {}) if work is Dictionary else {}
	return record if record is Dictionary else {}

## Connected, greeted, and still heard: a connection this world stopped polling hears nothing, so it isn't ready.
func is_ready() -> bool:
	return state == "ready" and not stalled()

## This world stopped polling an open connection (it had been): what it last heard is no longer news. Only an open
## socket counts: a client with none (a test or a preview feeding it the server's messages by hand, then holding it
## still with set_process(false)) is as ready as what it was told.
func stalled() -> bool:
	return enabled and polled_msec > 0 and socket.get_ready_state() == WebSocketPeer.STATE_OPEN \
		and Time.get_ticks_msec() - polled_msec > STALL_MSEC

func can_talk(contractor_id: String) -> bool:
	return is_ready() and conversational.has(contractor_id)

## The owner asked Genesis for a picture of their view (sidecar reach.py, DECISIONS 197): the window as it is after
## the next frame, as a JPEG at most 1024 wide, back to the Agora server only, which passes it to the paired phone.
func capture_view(request_id: String) -> void:
	if request_id == "" or not is_inside_tree():
		return
	var blanked := blank_private()
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	unblank(blanked)
	if image == null or image.is_empty():
		return
	if image.get_width() > 1024:
		image.resize(1024, int(image.get_height() * 1024.0 / image.get_width()), Image.INTERPOLATE_LANCZOS)
	send({"type": "capture", "id": request_id, "jpeg": Marshalls.raw_to_base64(image.save_jpg_to_buffer(0.8))})

## What mustn't be in a picture of the window (PRIVATE_IN_PICTURES), hidden for the frame it's taken from: the nodes
## hidden, for unblank() once it's drawn.
func blank_private() -> Array[Node3D]:
	var blanked: Array[Node3D] = []
	if not is_inside_tree():
		return blanked
	for node in get_tree().get_nodes_in_group(PRIVATE_IN_PICTURES):
		if node is Node3D and (node as Node3D).visible:
			(node as Node3D).visible = false
			blanked.append(node)
	return blanked

func unblank(blanked: Array[Node3D]) -> void:
	for node in blanked:
		if is_instance_valid(node):
			node.visible = true

func send(payload: Dictionary) -> bool:
	if outbox != null:
		outbox.append(payload)  # a test reads what would have been sent
		return is_ready()
	# The socket can close a frame before _process notices; check it directly.
	if not is_ready() or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	return socket.send_text(JSON.stringify(payload)) == OK

func open_contractor(contractor_id: String) -> void:
	send({"type": "open", "contractor_id": contractor_id})

## `extra` marks a message the user spoke ({"voice": true, "speak": true, "engine": "local"}, scripts/voice/voice.gd).
func say(contractor_id: String, text: String, extra: Dictionary = {}) -> String:
	request_counter += 1
	var request_id := "%s-%d-%d" % [contractor_id, Time.get_ticks_msec(), request_counter]
	var payload := {"type": "say", "contractor_id": contractor_id, "text": text, "request_id": request_id}
	payload.merge(extra)
	if send(payload):
		return request_id
	return ""

## A push-to-talk request (sidecar/agora_sidecar/voice/service.py): "status", "warm", "start", "chunk", "cancel",
## "end" or "stop", with `extra`. False when it could not be sent.
func voice_action(action: String, extra: Dictionary = {}) -> bool:
	var payload := {"type": "voice", "action": action}
	payload.merge(extra)
	return send(payload)

## Sends a decision; false when it could not be sent (the server is offline or the socket just dropped),
## so the interface never says "Sent" for a decision that went nowhere.
## `option`: the card's second way to approve, as the server named it on the card (DECISIONS 222), or "".
func resolve(approval_id: String, approve: bool, option: String = "") -> bool:
	var message := {"type": "resolve", "approval_id": approval_id, "decision": "approve" if approve else "reject"}
	if option != "":
		message["option"] = option
	return send(message)

## Each returns whether the request left for the server, so the interface never claims one that did not.
func start_sample_run(contractor_id: String) -> bool:
	return send({"type": "start_sample_run", "contractor_id": contractor_id})

func cancel_run(run_id: String) -> bool:
	return send({"type": "cancel_run", "run_id": run_id})

## Ask the server to open a change that is waiting for review in its own sandboxed window.
func try_change(run_id: String) -> bool:
	return send({"type": "preview", "run_id": run_id})

## A request to the phone relay: "pair", "cancel", "unpair", "test" or "settings" (with `extra`, such as
## {"away_after_minutes": 10}). False when it could not be sent; the server's next `phone` report shows the result.
func phone_action(action: String, extra: Dictionary = {}) -> bool:
	var payload := {"type": "phone", "action": action}
	payload.merge(extra)
	return send(payload)

## Answers a question a contractor asked (it reached the user through Genesis): one of its suggested answers by
## index, or the user's own words. False when it could not be sent; the next `questions` report shows the result.
func answer_question(question_id: String, option: int = -1, text: String = "") -> bool:
	var payload := {"type": "answer", "question_id": question_id}
	if option >= 0:
		payload["option"] = option
	else:
		payload["text"] = text
	return send(payload)

## Changes Genesis' daily caps, e.g. {"oversight": 1.5}. The next `genesis` report shows the caps as they are.
func genesis_settings(caps: Dictionary) -> bool:
	return send({"type": "genesis", "action": "settings", "caps": caps})

## Changes Builder's engine or its caps, e.g. {"engine": "api"} or {"caps": {"max_turns": 60}}. The next `builder`
## report shows them as they are.
func builder_settings(changes: Dictionary) -> bool:
	var payload := {"type": "builder", "action": "settings"}
	payload.merge(changes)
	return send(payload)

## Asks the server to look for Claude Code again (About opened); the next `builder` report says what it found.
## Picks an agent's model for "chat" or "background" (one of the report's choices). The next `models` report shows
## the models as they are.
func models_settings(agent_id: String, purpose: String, model: String) -> bool:
	return send({"type": "models", "action": "settings", "agent_id": agent_id, "purpose": purpose, "model": model})
## A thread between agents, whole (the server answers with {"type": "thread", ...}).
func open_thread(thread_id: String) -> bool:
	return send({"type": "thread", "id": thread_id})

## A thread's summary was shown to the owner: it isn't delivered again.
func thread_seen(thread_id: String) -> bool:
	return send({"type": "thread_seen", "id": thread_id})

## The chatter model and the caps on agents talking (threads.py ignores anything else).
func talk_settings(changes: Dictionary) -> bool:
	return send({"type": "talk", "action": "settings"}.merged(changes))

## The owner's Board page (board.py's handle): each returns whether the request left for the server. The server
## answers with the item whole ({"type": "board_item"}) or, refused, {"type": "board_refused", "id", "message"}.
func board_open(item_id: String) -> bool:
	return send({"type": "board", "action": "open", "id": item_id})

## Posts an item as the owner: {title, goal, done_when?, assignee?, message?, scope? {verbs}}.
func board_post(fields: Dictionary) -> bool:
	return send({"type": "board", "action": "post"}.merged(fields))

## The owner writes in an item's log: `kind` "question", "answer", "steer" or "finding" ("" lets the server choose);
## `to` names whom it is for (empty: everyone on the item).
func board_say(item_id: String, text: String, to: Array = [], kind: String = "") -> bool:
	var payload := {"type": "board", "action": "say", "id": item_id, "text": text}
	if not to.is_empty():
		payload["to"] = to
	if kind != "":
		payload["kind"] = kind
	return send(payload)

func board_steer(item_id: String, text: String) -> bool:
	return send({"type": "board", "action": "steer", "id": item_id, "text": text})

## More room for an item: {minutes?, runs?, dollars?}; none of them is half as much again (1.5x).
func board_extend(item_id: String, amounts: Dictionary = {}) -> bool:
	return send({"type": "board", "action": "extend", "id": item_id}.merged(amounts))

func board_stop(item_id: String, text: String = "") -> bool:
	var payload := {"type": "board", "action": "stop", "id": item_id}
	if text != "":
		payload["text"] = text
	return send(payload)

## Genesis' rounds: {"on"?, "every_minutes"?}; or one now.
func rounds_settings(changes: Dictionary) -> bool:
	return send({"type": "genesis", "action": "rounds"}.merged(changes))

func round_now() -> bool:
	return send({"type": "genesis", "action": "round_now"})

func builder_refresh() -> bool:
	return send({"type": "builder", "action": "refresh"})

## A request about the repository and GitHub (publish.py), with `extra` such as the exact commits shown.
func repo_action(action: String, extra: Dictionary = {}) -> bool:
	var payload := {"type": "repo", "action": action}
	payload.merge(extra)
	return send(payload)

## A request to the user's own browser (browser.py): "open"/"resize" with {width, height, scale}, "close",
## "navigate" with {text}, "back", "forward", "reload", "input" with {event}, "copy" with {cut}. False when it could
## not be sent.
## Input anywhere in the world counts as the user being here. It is only watched, never consumed.
func _input(event: InputEvent) -> void:
	note_input(event)

## The user touched the world: a key, a click, the mouse, a touch, a gesture, or a gamepad (a button, a stick or trigger
## past PAD_DEADZONE). A screen in use takes its page's input before it gets here (scripts/browser/screen_use.gd), so it
## tells this itself: a page's keys, clicks, wheel and a game's mouse look under its pointer lock are the user being here
## too, and two hours of a game never read as away (DECISIONS 257). A key's repeats are not: a key stuck down isn't
## somebody there.
func note_input(event: InputEvent) -> void:
	if not enabled or (event is InputEventKey and (event as InputEventKey).echo):
		return
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) < PAD_DEADZONE:
		return
	if not (event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion
			or event is InputEventScreenTouch or event is InputEventGesture or event is InputEventJoypadButton
			or event is InputEventJoypadMotion):
		return
	last_input_msec = Time.get_ticks_msec()
	if presence_sent_msec < 0 or last_input_msec - presence_sent_msec >= PRESENCE_SECONDS * 1000.0:
		send_presence()

## Tells the server how long since the user last touched the world (on connecting, and while they are active).
func send_presence() -> void:
	var report := {"type": "presence", "idle_seconds": (Time.get_ticks_msec() - last_input_msec) / 1000.0}
	report.merge(presence_info)
	if send(report):
		presence_sent_msec = Time.get_ticks_msec()

## The mail desk's requests. Each is sent only on the user's click, and returns whether it left for the server.
## Read the inbox now.
func check_mail() -> bool:
	return send({"type": "mail_check"})

## The setup form: the server writes the address into AGORA_HOME/mail.json (the password never comes here).
func save_mail_address(address: String) -> bool:
	return send({"type": "mail_setup", "address": address})

## Ask the Mailman to draft a tidy-up (the promotions in the inbox and these lists); it waits in Approvals.
func propose_tidy(unsubscribe: Array) -> bool:
	return send({"type": "mail_propose", "unsubscribe": unsubscribe})

## Track a public-records case (foia.py): the Mailman may then save its records for the Project Lab.
func foia_track(case_id: String) -> bool:
	return send({"type": "foia_track", "case_id": case_id})

## The user saw these important messages (whole numbers, as the server sent them).
func mail_seen(uids: Array) -> bool:
	return send({"type": "mail_seen", "uids": uids.map(func(uid): return int(uid))})

## The contractor's most recent run, finished or not.
func latest_run(contractor_id: String) -> Dictionary:
	var latest := {}
	for run in runs.values():
		if run["contractor_id"] == contractor_id and run.get("started_at", "") > latest.get("started_at", ""):
			latest = run
	return latest

func capability(capability_id: String) -> Dictionary:
	for entry in charter.get("capabilities", []):
		if entry["id"] == capability_id:
			return entry
	return {}

## The Permissions page (DECISIONS 140): ask the server what these changes would do. Nothing changes until the user
## confirms the preview it answers with (permissions_confirm). Each change is {contractor_id, capability, level} or
## {contractor_id, budget: {usd_per_day?, tasks_per_day?}}.
func permissions_preview(changes: Array) -> bool:
	return send({"type": "permissions", "action": "preview", "changes": changes})

func permissions_confirm(token: String) -> bool:
	return send({"type": "permissions", "action": "confirm", "token": token})

func permissions_cancel(token: String) -> bool:
	return send({"type": "permissions", "action": "cancel", "token": token})

func permissions_history() -> bool:
	return send({"type": "permissions", "action": "history"})

## The user saw these reports.
func reports_read(ids: Array) -> bool:
	return send({"type": "reports_read", "ids": ids})

## Undo on a change merged on its own (the sidecar's automerge.py): a new commit puts its files back, then the world is
## rebuilt without it. The run's merge and the report say when it is done.
func undo_change(run_id: String) -> bool:
	return send({"type": "undo_change", "run_id": run_id})

func charter_record(contractor_id: String) -> Dictionary:
	for record in charter.get("contractors", []):
		if record["id"] == contractor_id:
			return record
	return {}

## Asks the server to restart once nothing is running, or (`cancel`) calls a waiting restart off. False when it could
## not be sent; the server's next status says where the restart stands.
func restart_when_idle(cancel: bool = false) -> bool:
	return send({"type": "restart", "cancel": true} if cancel else {"type": "restart"})

## The connected server's API key: "ok", "missing" (contractors can't answer), "not_needed" (the offline test model),
## or "" while that isn't known.
func key_state() -> String:
	return str(server.get("key", {}).get("state", "")) if is_ready() else ""
