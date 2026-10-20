extends RefCounted
## The SEC EDGAR section of About (DECISIONS 146): the contact email the SEC asks every automated reader for. It shows
## only the server's `sec_contact` report (sidecar_client.gd); Save sends the owner's entry and the section follows the
## server's next report (an address it refuses changes nothing, and its notice is shown).
##   SecContact > SecContactStatus, SecContactField, SaveSecContact
const Kit = preload("res://scripts/ui/kit.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")

var ui: CanvasLayer
var holder: VBoxContainer

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.sec_contact_changed.connect(func(_value: String, notice: String):
		if notice != "":
			ui.toast(notice)
		refresh())

func build(parent: Node) -> void:
	holder = Kit.column(parent, 8)
	holder.name = "SecContact"
	fill()

func refresh() -> void:
	if ui.current_view != "about" or not is_instance_valid(holder):
		return
	var field := holder.find_child("SecContactField", true, false) as LineEdit
	if field != null and field.has_focus():
		return  # never pull the text out from under the owner's typing
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	fill()

func fill() -> void:
	var heading := Kit.column(holder, 4)
	Kit.label(heading, "SEC EDGAR", "Subhead")
	Kit.paragraph(heading, "Genesis and the council read SEC EDGAR (company filings, filed figures, full-text search) when they look things up. The SEC asks every automated reader to give a contact email: add yours and it is sent, in the reader's User-Agent, only to the SEC's own sites (sec.gov), nowhere else. Until then EDGAR isn't read.")
	if not ui.sidecar.is_ready() or not ui.sidecar.sec_contact_known:
		Kit.paragraph(holder, "Not connected", "Callout").name = "SecContactOffline"
		return
	var contact: String = ui.sidecar.sec_contact
	var status := Kit.status_line(holder, ("SEC contact email: %s" % contact) if contact != "" else "No SEC contact email yet: EDGAR isn't read",
		Tokens.SUCCESS if contact != "" else Tokens.NEEDS_YOU)
	status.name = "SecContactStatus"
	var line := Kit.row(holder, 8)
	var field := LineEdit.new()
	field.name = "SecContactField"
	field.placeholder_text = "you@example.com"
	field.accessibility_name = "SEC contact email"
	field.text = contact
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(field)
	var save := Kit.button(line, "Save", func(): save_contact(field.text), "Small")
	save.name = "SaveSecContact"
	field.text_submitted.connect(func(text: String): save_contact(text))

func save_contact(text: String) -> void:
	var value := text.strip_edges()
	if value != "" and not RegEx.create_from_string("^[^@\\s]+@[^@\\s]+\\.[A-Za-z]{2,}$").search(value):
		ui.toast("That doesn't look like an email address.")
		return
	if not ui.sidecar.save_sec_contact(value):
		ui.toast("The Hyprtown server isn't running, so that can't be saved.")
	else:
		ui.toast("Saved." if value != "" else "Removed: EDGAR won't be read.")
