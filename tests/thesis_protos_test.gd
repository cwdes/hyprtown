extends SceneTree
## The first thesis prototypes (docs/research/hci_thesis.md), each from records only:
##   - the four proximity zones (scripts/proximity.gd, move 4): glance, notice, read, act, by distance and E;
##   - sample versus real as material (scripts/provenance.gd, move 10): the offline test server and the labelled sample
##     are chalk and clay, a live server's records finished materials;
##   - the explainer kit (scripts/explainers/explainer.gd, P1 groundwork): bars from zero in proportion, values
##     printed, unknown never guessed, tokens counted one to one, an illustration in chalk saying so.
##   godot --headless --path . --script tests/thesis_protos_test.gd
const Proximity = preload("res://scripts/proximity.gd")
const Provenance = preload("res://scripts/provenance.gd")
const Explainer = preload("res://scripts/explainers/explainer.gd")
const Wait = preload("res://tests/wait.gd")

var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(60.0).timeout
	if not finished:
		push_error("Thesis prototypes test timed out.")
		quit(1)

func run() -> void:
	zones()
	materials()
	explainers()
	finished = true
	Wait.done(self, "PASS: proximity zones by distance and E; sample records in chalk and clay, live ones finished; explainers draw bars from zero in proportion with their values, tokens one to one, unknown as unknown, illustrations in chalk")

# ---- move 4 ------------------------------------------------------------------------------------------------------------

func zones() -> void:
	var at := Vector3(10, 0, 10)
	assert(Proximity.zone(at, at + Vector3(40, 0, 0)) == Proximity.GLANCE)
	assert(Proximity.zone(at, at + Vector3(14, 0, 0)) == Proximity.NOTICE)
	assert(Proximity.zone(at, at + Vector3(0, -0.74, 2.5)) == Proximity.READ, "a table below you is as near as one beside you")
	assert(Proximity.zone(at, at + Vector3(40, 0, 0), true) == Proximity.ACT, "E or a name acts from anywhere it is offered")
	assert(Proximity.shows(Proximity.READ, Proximity.NOTICE) and not Proximity.shows(Proximity.NOTICE, Proximity.READ))
	var eye := Transform3D(Basis.IDENTITY, Vector3.ZERO)  # looking along -Z
	assert(Proximity.facing(eye, Vector3(0, 0, -3)) and not Proximity.facing(eye, Vector3(0, 0, 3)))
	assert(Proximity.ACT_REACH == load("res://scripts/world.gd").INTERACT_RANGE, "the interface's E reach is the act zone's")

# ---- move 10 -----------------------------------------------------------------------------------------------------------

func live_server(live: bool) -> Object:
	var script := GDScript.new()
	script.source_code = "extends RefCounted\nvar live := %s\n" % ("true" if live else "false")
	script.reload()
	return script.new()

func materials() -> void:
	assert(Provenance.is_sample(live_server(false)), "the offline test server's records are samples")
	assert(not Provenance.is_sample(live_server(true)))
	assert(Provenance.is_sample(live_server(true), {"source": "sample"}), "the labelled sample run is a sample anywhere")
	assert(Provenance.is_sample(null), "with no server, nothing is shown as real")
	var chalk := Provenance.material("token", true) as StandardMaterial3D
	assert(chalk.resource_name == "sample_chalk" and chalk.roughness == 1.0 and chalk.metallic == 0.0)
	assert(Provenance.material("token", false) != chalk)
	assert(Provenance.caption(true).begins_with("SAMPLE") and Provenance.caption(false) == "")

# ---- P1 ----------------------------------------------------------------------------------------------------------------

func explainers() -> void:
	var bars := Explainer.build({"type": "explainer", "id": "exp_1", "by": "genesis", "kind": "bars", "mode": "illustration",
		"title": "How an explainer reads", "unit": "", "caption": "Illustration: not your data", "freshness": "illustration",
		"items": [{"label": "Genesis", "value": 6.0}, {"label": "Builder", "value": 9.0}, {"label": "Mailman", "value": 3.0}, {"label": "Coach", "value": null}]})
	root.add_child(bars)
	var heights := []
	for k in 3:
		heights.append(float(bars.get_node("Bar_%d" % k).get_meta("height")))
	assert(is_equal_approx(heights[1], Explainer.BAR_MAX), "the largest reaches the full height")
	assert(absf(heights[0] / heights[1] - 6.0 / 9.0) < 0.01 and absf(heights[2] / heights[1] - 3.0 / 9.0) < 0.01, "heights from zero in proportion")
	var base: AABB = bars.get_node("Bar_1").mesh.get_aabb()
	assert(is_equal_approx(base.position.y, Explainer.TRAY_HEIGHT + Explainer.BASE.y), "every block stands on the same base")
	assert(bars.get_node("Value_1").text == "9" and bars.get_node("Value_3").text == "unknown", "values printed; unknown never guessed")
	assert(float(bars.get_node("Bar_3").get_meta("height")) == 0.0)
	assert(bars.get_meta("sample") and bars.get_node("Plaque").text.contains("NOT YOUR DATA"))
	assert(bars.get_node("Tray").mesh.surface_get_material(0) == Provenance.material("tray", true), "an illustration is chalk on slate")
	bars.queue_free()
	var tokens := Explainer.build({"type": "explainer", "by": "genesis", "kind": "tokens", "mode": "data", "title": "Tasks",
		"made_at": "2026-10-07T14:32:00+00:00", "freshness": "as_of",
		"items": [{"label": "Finished", "value": 5.0}, {"label": "Failed", "value": 1.0}, {"label": "Waiting", "value": 2.0}]})
	root.add_child(tokens)
	for k in 3:
		var count: int = tokens.get_children().filter(func(n): return n.name.begins_with("Token_%d_" % k)).size()
		assert(count == [5, 1, 2][k], "one token per thing")
	assert(not tokens.get_meta("sample") and tokens.get_node("Plaque").text.contains("as of"))
	assert(tokens.get_node("Tray").mesh.surface_get_material(0) == Provenance.material("tray", false), "data is oak")
	tokens.queue_free()
