extends Node
## A behavior for tests/behaviors_test.gd: notes the world it was set up with.
var world: Node

func setup(given: Node) -> void:
	world = given
	set_meta("set_up_with_player", given.player != null)
