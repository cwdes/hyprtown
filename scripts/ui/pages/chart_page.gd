extends RefCounted
## A chart card opened large (⤢ on a card in a conversation or a board entry; scripts/ui/chart_card.gd): the window
## goes to Expand, as its own ⤢ does, and the card fills it with bigger type. ‹ or Esc comes back to where the card
## was, the window docked again if it was docked. The card asks the server for the chart for the same place, so a
## private lane's chart is no more whole here than where it came from.
const Tokens = preload("res://scripts/ui/tokens.gd")
const ChartCard = preload("res://scripts/ui/chart_card.gd")

var ui: CanvasLayer
var chart_id := ""
var place := ""
var back := Callable()
## Whether opening the chart grew the window (so coming back docks it again).
var grew := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui

func show(id: String, where: String, back_to: Callable) -> void:
	chart_id = id
	place = where
	back = back_to
	var known: Dictionary = ui.sidecar.charts.get(ui.sidecar.chart_key(id, where), {})
	var chart: Dictionary = known.get("chart", {}) if known.get("chart") is Dictionary else {}
	ui.shell.begin(str(chart.get("title", "Chart")), {"view": "chart", "back": go_back, "wide": true, "expandable": false})
	if not ui.expanded:
		grew = true
		ui.shell.toggle_expanded()
	var card := ChartCard.make(ui.content, id, ui.sidecar, 0.0, where)
	card.large = true
	card.fill()
	var plot := card.find_child("Plot", true, false) as Control
	if plot != null:
		plot.grab_focus.call_deferred()

## ‹ or Esc: back to where the card was, docked again if opening it grew the window.
func go_back() -> void:
	if grew and ui.expanded:
		ui.shell.toggle_expanded()
	grew = false
	if back.is_valid():
		back.call()
	else:
		ui.close_panel()
