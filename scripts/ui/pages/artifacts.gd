extends RefCounted
## Results in 2D: diffs, plans and reports in an opaque reader that fills the window, before-and-after
## pictures, and Builder's sample lighting study (demo data, labelled as such). Dense content never goes
## into the 3D world. Pictures are read only from the run's own folder (run_picture()).
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const UiTheme = preload("res://scripts/ui/theme.gd")
const Records = preload("res://scripts/ui/records.gd")
const DiffHighlighter = preload("res://scripts/diff_highlighter.gd")

var ui: CanvasLayer
## The sunlight as the world started, for the sample's illustrative diff (Restore puts back the world's current light).
var sun_original_color := Color.WHITE

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	sun_original_color = ui.world.get_sun().light_color

## One of a run's results. `back` is where ‹ returns to (Approvals, or the contractor's Work tab).
func show_artifact(run_id: String, artifact_id: String, back: Callable = Callable()) -> void:
	var run: Dictionary = ui.sidecar.runs.get(run_id, {})
	var artifact := {}
	for item in run.get("artifacts", []):
		if item["id"] == artifact_id:
			artifact = item
	if artifact.is_empty():
		return
	var sample: bool = run.get("source", "") == "sample"
	var subtitle := "From %s · %s" % [maker(run, artifact), run.get("title", "")]
	if sample:
		subtitle = "Sample · " + subtitle
	var options := {"subtitle": subtitle, "view": "artifact", "back": back, "placement": "wide", "wide": true}
	if artifact["kind"] == "pictures":
		ui.shell.begin(artifact["title"], options)
		pictures_view(run, artifact)
		return
	# The reader fills the window and scrolls itself: one scroll bar, never two.
	options["layout"] = "fill"
	ui.shell.begin(artifact["title"], options)
	var content: VBoxContainer = ui.content
	var diff: bool = artifact["kind"] == "diff"
	var reader := reading_view(artifact["body"], diff)
	var review: Dictionary = run.get("review", {})
	var hidden := false
	if diff and not review.is_empty():
		var stat: Dictionary = review["stat"]
		Kit.label(content, "%s changed · +%d −%d · commit %s on %s" % [Records.files_text(stat["files"].size()), stat["added"], stat["removed"],
			str(review["sha"]).left(8), review["branch"]], "Callout", Tokens.SECONDARY).name = "Stat"
		hidden = file_index(content, reader, stat["files"])
	content.add_child(reader)
	if sample:
		Kit.paragraph(content, "This result is part of a scripted sample. No agent produced it and nothing changed.", "Caption").name = "Note"
	elif hidden:
		Kit.paragraph(content, "A binary file in the change (a model the sandbox built) is not shown line by line.",
			"Caption").name = "Note"

## Who made a result: the contractor, or one of its helpers.
func maker(run: Dictionary, artifact: Dictionary) -> String:
	var lead := Records.contractor_name(ui.world, run.get("contractor_id", ""))
	for helper in run.get("helpers", []):
		if helper["id"] == artifact.get("helper_id", ""):
			return "%s, a helper of %s" % [helper["label"], lead]
	return lead

## Small capsules that scroll the reader to each file's part of the diff. Returns whether any listed file
## is missing from the text (a generated binary, such as the baked scene).
func file_index(content: Control, reader: CodeEdit, files: Array) -> bool:
	var index := Kit.flow(content, Tokens.CHIP_GAP)
	index.name = "FileIndex"
	# Where each file's part of the diff starts, in one pass over the text.
	var starts := {}
	for line in reader.get_line_count():
		var text := reader.get_line(line)
		if text.begins_with("diff --git a/"):
			starts[text.trim_prefix("diff --git a/").split(" b/")[0]] = line
	var hidden := false
	for path in files:
		var at: int = starts.get(path, -1)
		var jump := Kit.button(index, str(path).get_file(), func(): reader.set_line_as_first_visible(maxi(at, 0)), "Small")
		jump.tooltip_text = path if at >= 0 else path + " (binary: not shown)"
		jump.disabled = at < 0
		hidden = hidden or at < 0
	return hidden

## A read-only 2D text surface for anything too dense for the world: diffs, logs, reports. The theme draws
## every reader opaque, in SF Mono, whether or not it has focus.
func reading_view(text: String, diff: bool) -> CodeEdit:
	var reader := CodeEdit.new()
	reader.name = "ArtifactBody"
	reader.editable = false
	reader.custom_minimum_size.y = 160
	reader.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reader.wrap_mode = TextEdit.LINE_WRAPPING_NONE if diff else TextEdit.LINE_WRAPPING_BOUNDARY
	reader.gutters_draw_line_numbers = diff
	# Tab leaves the reader for the next control; it never types into read-only text.
	reader.tab_input_mode = false
	reader.accessibility_name = "The change, as a diff" if diff else "The result's text"
	if diff:
		reader.syntax_highlighter = DiffHighlighter.new()
	reader.text = text
	if diff:
		tint_rows(reader)
	return reader

## Tints a diff's rows under the highlighter's text colours: additions green, removals red, hunks blue.
static func tint_rows(reader: TextEdit) -> void:
	for line in reader.get_line_count():
		var text := reader.get_line(line)
		if text.begins_with("+") and not text.begins_with("+++"):
			reader.set_line_background_color(line, Color(Tokens.resolve(Tokens.SUCCESS), 0.15))
		elif text.begins_with("-") and not text.begins_with("---"):
			reader.set_line_background_color(line, Color(Tokens.resolve(Tokens.FAILED), 0.12))
		elif text.begins_with("@@"):
			reader.set_line_background_color(line, Color(Tokens.resolve(Tokens.INFO), 0.10))

# ---- pictures -------------------------------------------------------------------------------

## The same cameras on the user's branch and on the change, side by side. The Agora server took them in a
## sandbox from the scene each version of the world would load; they are pictures, not the live world.
func pictures_view(run: Dictionary, artifact: Dictionary) -> void:
	var content: VBoxContainer = ui.content
	var data = JSON.parse_string(artifact["body"])
	var pairs: Array = data.get("pairs", []) if data is Dictionary else []
	var who := Records.contractor_name(ui.world, run["contractor_id"])
	if data is Dictionary and data.has("world"):
		# Taken just before the change merged on its own (the sidecar's automerge.py), in the world it shows in.
		Kit.paragraph(content, "Left: your world just before. Right: with %s's change, as it went in on its own. Taken in a sandbox from the world each version would load." % who, "Callout")
	else:
		Kit.paragraph(content, "Left: your world as it is. Right: with %s's change. Taken in a sandbox from the scene each version would load." % who, "Callout")
	for index in pairs.size():
		var pair: Dictionary = pairs[index]
		var view := str(pair.get("view", ""))
		var card := Kit.card(content)
		card.get_parent().name = "View%d" % (index + 1)
		# A named viewpoint is its own title; a bare camera gets a number, with where it stands underneath.
		if view.begins_with("view:"):
			Kit.label(card, view_title(view), "Subhead")
		else:
			var titles := Kit.column(card, 0)
			Kit.label(titles, "Camera %d" % (index + 1), "Subhead")
			Kit.label(titles, view_title(view), "Caption", Tokens.TERTIARY)
		var row := Kit.row(card, 12)
		for side in [["Before", pair.get("before", "")], ["After", pair.get("after", "")]]:
			var cell := Kit.column(row, 6)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			Kit.label(cell, side[0], "Caption", Tokens.SECONDARY).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			var texture := run_picture(run["id"], str(side[1]))
			if texture == null:
				no_picture(cell)
			else:
				picture(cell, texture, "%s, %s" % [side[0], view_title(view)])

## A picture as wide as its half of the card and as tall as its aspect needs (it grows in Expand), with
## rounded corners.
func picture(cell: Control, texture: Texture2D, description: String) -> void:
	var frame := PanelContainer.new()
	frame.name = "Frame"
	# The rounded box is only a mask: the picture is drawn inside its shape.
	frame.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	frame.add_theme_stylebox_override("panel", UiTheme.box(Color.WHITE, Tokens.RADIUS_READING))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(frame)
	var image := TextureRect.new()
	image.name = "Picture"
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_FIT_HEIGHT_PROPORTIONAL
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	image.accessibility_name = description
	frame.add_child(image)

## Where a picture could not be loaded: an empty surface saying so, as tall as its neighbour.
func no_picture(cell: Control) -> void:
	var box := Kit.card(cell, "Surface")
	box.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.get_parent().custom_minimum_size.y = 120
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	Kit.label(box, "No picture", "Callout", Tokens.SECONDARY).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func view_title(view: String) -> String:
	if view.begins_with("view:"):
		return "%s viewpoint" % view.trim_prefix("view:")
	var ends := view.split(">")
	return "Camera at %s looking at %s" % [ends[0].strip_edges(), ends[1].split("@")[0].strip_edges()] if ends.size() == 2 else view

## A picture the Agora server saved for a run. Only plain names inside that run's folder are ever loaded.
func run_picture(run_id: String, relative: String) -> Texture2D:
	if RegEx.create_from_string("^run_[a-z0-9]+$").search(run_id) == null \
			or RegEx.create_from_string("^(review|looks|outcome)/[A-Za-z0-9_-]+\\.jpg$").search(relative) == null:
		return null
	var path: String = ui.sidecar.home_dir().path_join("runs").path_join(run_id).path_join(relative)
	if not FileAccess.file_exists(path):
		return null
	var image := Image.load_from_file(path)
	return ImageTexture.create_from_image(image) if image != null and not image.is_empty() else null

# ---- the sample lighting study (demo) -----------------------------------------------------------

func show_review() -> void:
	ui.shell.begin("Courtyard light", {"subtitle": "Sample · not a real change", "view": "review"})
	var content: VBoxContainer = ui.content
	Kit.paragraph(content, "A warmer afternoon, previewed in this session without changing the world.", "Body")
	var diff := CodeEdit.new()
	diff.name = "SampleDiff"
	diff.editable = false
	diff.tab_input_mode = false
	diff.scroll_fit_content_height = true
	diff.syntax_highlighter = DiffHighlighter.new()
	diff.accessibility_name = "The illustrative change"
	diff.text = "# Illustrative change · not a repository diff\n\n- sun.light_color = Color(\"%s\")\n+ sun.light_color = Color(\"ffdda8\")" % sun_original_color.to_html(false)
	content.add_child(diff)
	tint_rows(diff)
	Kit.paragraph(content, "The preview changes the sunlight colour only. No repository files, commits or approvals are created.", "Callout")
	var actions := Kit.row(content, 8)
	actions.name = "Actions"
	Kit.button(actions, "Preview warm light", ui.preview_light, "Primary")
	Kit.button(actions, "Restore original", ui.restore_light)
	Kit.paragraph(content, "No agent ran this task and no tests were run for this sample. Restarting restores the authored scene.", "Caption", Tokens.TERTIARY)

func preview_light() -> void:
	ui.world.get_sun().light_color = Color("ffdda8")
	ui.close_panel()
	ui.toast("Warm light preview · session only. Mason → sample lighting study → Restore original to undo.")

func restore_light() -> void:
	# The light the world is in now, which the "?" sheet may have switched since this page took the sun's colour.
	ui.world.set_light(ui.world.light)
	ui.close_panel()
	ui.toast("Original lighting restored.")
