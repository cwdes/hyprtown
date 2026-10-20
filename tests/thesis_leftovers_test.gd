extends SceneTree
## The thesis prototypes' leftovers (DECISIONS 111, 112; docs/research/hci_thesis.md), in the Nordic world, fed with the
## Agora server's own message shapes (headless, offline):
##   - questions Genesis brought to you while you were away (the digest's `question` items, away.py) are said by
##     Genesis and listed on the Since page with where they stand;
##   - an explainer's 2D twin page: bars from zero in proportion, values printed, unknown never guessed, tokens counted,
##     the illustration said in words, opened from the object.
##   godot --headless --path . --script tests/thesis_leftovers_test.gd
const ExplainerPage = preload("res://scripts/ui/pages/explainer.gd")
const Wait = preload("res://tests/wait.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(90.0).timeout
	if not finished:
		push_error("Thesis leftovers test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func text_of(control: Node) -> String:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return " ".join(texts)

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.residents.still = true
	scene.sidecar.set_process(false)
	ui = scene.ui
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder", "correspondent"]})
	await questions_on_the_since_page()
	await explainer_page()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: questions brought to you while you were away are said and listed on the Since page; an explainer's 2D twin draws bars in proportion, unknown as unknown, tokens counted, the illustration in words")

# ---- P3: questions brought while you were away ------------------------------------------------------------------------

const DIGEST := {"type": "since", "since": "2026-10-07T18:00:00+00:00", "until": "2026-10-07T23:30:00+00:00",
	"items": [
		{"kind": "run", "id": "run_a", "contractor_id": "builder", "title": "Lamps on the jetty", "status": "running", "started": true, "at": "2026-10-07T18:40:00+00:00"},
		{"kind": "question", "id": "q_warm", "asker": "builder", "title": "Warm or cool light?", "run_id": "run_a",
			"run_title": "Lamps on the jetty", "status": "with_you", "arrived": true, "answered": false, "at": "2026-10-07T19:00:00+00:00"},
		{"kind": "question", "id": "q_tall", "asker": "builder", "title": "How tall?", "run_id": "run_a",
			"run_title": "Lamps on the jetty", "status": "answered", "arrived": false, "answered": true, "answered_by": "you (phone)",
			"at": "2026-10-07T20:00:00+00:00"}],
	"waiting": 0, "questions_waiting": 1, "spend": {"usd": 0.0}, "gaps": []}

func questions_on_the_since_page() -> void:
	feed({"type": "questions", "waiting": 1, "items": [{"id": "q_warm", "asker": "builder", "status": "with_you", "text": "Warm or cool light?"}]})
	scene.away.digest = DIGEST.duplicate(true)
	scene.away.seen = false
	await frames()
	assert(Array(scene.away.sentences(scene.away.digest)).any(func(line): return line.contains("Mason asked you a question")))
	ui.show_since()
	ui.finish_transitions()
	await frames()
	# Still waiting, it is under Needs you (once); answered ones are under Also with how they were answered.
	var row: Node = ui.content.find_child("Need_q_warm", true, false)
	assert(row != null and text_of(row).contains("Mason asks: “Warm or cool light?”") and text_of(row).contains("Waiting"),
		"on the page with where it stands now")
	assert(ui.content.find_child("Item_q_warm", true, false) == null)
	assert(text_of(ui.content.find_child("Item_q_tall", true, false)).contains("You answered it from your phone"))
	ui.close_panel(false)
	await frames()

# ---- P1: the explainer's 2D twin --------------------------------------------------------------------------------------

func explainer_page() -> void:
	var bars := {"type": "explainer", "id": "exp_1", "by": "genesis", "kind": "bars", "mode": "illustration",
		"title": "How an explainer reads", "unit": "", "caption": "Illustration: not your data", "freshness": "illustration",
		"narration": ["Each bar starts at zero.", "Coach's is unknown, so it's an empty outline."],
		"items": [{"label": "Genesis", "value": 6.0}, {"label": "Builder", "value": 9.0}, {"label": "Mailman", "value": 3.0}, {"label": "Coach", "value": null}]}
	ui.show_explainer(bars)
	ui.finish_transitions()
	await frames()
	assert(ui.current_view == "explainer" and ui.modal.visible)
	assert(text_of(ui.content.find_child("Provenance", true, false)).contains("not your data"), "an illustration says so in words")
	var lengths := []
	for k in 3:
		var line: Node = ui.content.find_child("Bar_%d" % k, true, false)
		lengths.append(float(line.get_meta("length")))
		assert((line.find_child("Fill", false, false) as Control).custom_minimum_size.x == lengths[k])
	assert(is_equal_approx(lengths[1], ExplainerPage.BAR_SPAN), "the largest is the full length")
	assert(absf(lengths[0] / lengths[1] - 6.0 / 9.0) < 0.01 and absf(lengths[2] / lengths[1] - 3.0 / 9.0) < 0.01, "from zero, in proportion")
	var unknown: Node = ui.content.find_child("Bar_3", true, false)
	assert(unknown.find_child("Fill", false, false) == null and unknown.find_child("Unknown", false, false) != null, "unknown is an outline")
	assert((unknown.find_child("Value", false, false) as Label).text == "unknown", "never a guess")
	assert((ui.content.find_child("Bar_1", true, false).find_child("Value", false, false) as Label).text == "9")
	assert(text_of(ui.content.find_child("Narration", true, false)).contains("Each bar starts at zero."))
	var tokens := {"type": "explainer", "id": "exp_2", "by": "genesis", "kind": "tokens", "mode": "illustration", "title": "Tasks",
		"freshness": "illustration", "narration": [],
		"items": [{"label": "Finished", "value": 5.0}, {"label": "Failed", "value": 1.0}, {"label": "Waiting", "value": null}]}
	ui.show_explainer(tokens)
	ui.finish_transitions()
	await frames()
	for k in 2:
		var line: Node = ui.content.find_child("Tokens_%d" % k, true, false)
		assert(int(line.get_meta("count")) == [5, 1][k] and (line.find_child("Dots", false, false) as Label).text.length() == [5, 1][k], "one dot per thing")
	assert((ui.content.find_child("Tokens_2", true, false).find_child("Value", false, false) as Label).text == "unknown")
	ui.close_panel(false)
	await frames()
	# From the object on Genesis' table: with nothing to narrate, E there opens its page; with lines, each offers it.
	var object: Node3D = scene.explainers.place(tokens)
	assert(object != null)
	scene.explainers.entries["genesis"]["action"].call()
	ui.finish_transitions()
	await frames()
	assert(ui.current_view == "explainer", "E at an explainer with nothing to say opens its page")
	ui.close_panel(false)
	await frames()
	scene.explainers.place(bars)
	scene.explainers.entries["genesis"]["action"].call()
	await Wait.until(self, func(): return scene.notices.is_showing())
	assert(scene.notices.is_showing(), "Genesis says the first line")
	scene.notices.run_action()
	ui.finish_transitions()
	await frames()
	assert(ui.current_view == "explainer", "and As a page opens the twin")
	ui.close_panel(false)
	await frames()
