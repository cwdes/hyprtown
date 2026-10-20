extends RefCounted
## Which microphone push-to-talk uses when the owner hasn't picked one, and the names the picker shows (DECISIONS 172).
##
## Bluetooth often can't carry a headset's microphone while the game plays sound (DECISIONS 152: a Bluetooth headset's
## switch to headset mode failed), so a wired, USB or 2.4 GHz-dongle headset is the microphone to use. With the choice
## at Automatic (the saved choice empty, or the device it names gone), the best input there is: a USB headset or
## microphone (a 2.4 GHz gaming headset's dongle is one), then any other USB input (a webcam), then the computer's own
## analog input only where its jack says something is plugged in (and it gave some signal this session); never a
## Bluetooth headset and never a monitor of an output. None of those: the system default, as before.
##
## Godot lists PulseAudio / PipeWire inputs by their ids ("alsa_input.usb-…", "bluez_input.…"); `pactl -f json list
## sources` gives each its description ("USB Audio Device", "Wireless Earbuds"), its bus and form factor, and whether its
## jack is plugged. That is read best-effort, off the main thread (it takes a tenth of a second), and only where
## pactl exists; without it the ids alone decide (a USB id still wins) and the picker shows tidied ids.

## What kind of input an id is: "usb_mic" (a USB headset or microphone), "usb" (another USB input), "webcam", "analog"
## (the computer's own jacks), "bluetooth", "monitor" (an output's monitor), "default" or "other".
static func kind_of(id: String, info: Dictionary) -> String:
	var lower := id.to_lower()
	var about: Dictionary = info.get(id, {})
	var bus := str(about.get("bus", "")).to_lower()
	var form := str(about.get("form", "")).to_lower()
	var words := (lower + " " + str(about.get("label", "")).to_lower())
	if lower == "default":
		return "default"
	if lower.ends_with(".monitor") or bool(about.get("monitor", false)):
		return "monitor"
	if "bluez" in lower or bus == "bluetooth" or str(about.get("api", "")) == "bluez5":
		return "bluetooth"
	if form == "webcam" or "webcam" in words or "camera" in words:
		return "webcam"
	if bus == "usb" or lower.begins_with("alsa_input.usb-"):
		if form in ["headset", "microphone", "headphone"]:
			return "usb_mic"
		for word in ["headset", "mic", "arctis", "hyperx", "blue_yeti", "yeti", "rode", "fifine", "snowball", "wireless", "dongle"]:
			if word in words:
				return "usb_mic"
		return "usb"
	if lower.begins_with("alsa_input.") or bus == "pci":
		return "analog"
	return "other"

## The order Automatic tries kinds in (lower first); a kind not here is never chosen on its own.
const RANK := {"usb_mic": 0, "usb": 1, "webcam": 2, "analog": 3}

## The best input for Automatic among `ids`, or "" for none (the system default then). `no_signal` lists ids that gave
## nothing but digital silence this session (an analog input with nothing really plugged in).
static func best(ids: PackedStringArray, info: Dictionary, no_signal: Dictionary = {}) -> String:
	var chosen := ""
	var chosen_rank := 99
	for id in ids:
		var kind := kind_of(id, info)
		if not RANK.has(kind) or no_signal.has(id):
			continue
		if kind == "analog" and not bool(info.get(id, {}).get("plugged", false)):
			continue  # its jack says nothing is plugged in (or pactl couldn't say)
		if int(RANK[kind]) < chosen_rank:
			chosen = id
			chosen_rank = RANK[kind]
	return chosen

## The name the owner sees: pactl's description, else the id tidied ("alsa_input.usb-Generic_Headset-00.mono-fallback"
## becomes "Generic Headset").
static func label_of(id: String, info: Dictionary) -> String:
	if id == "Default":
		return "System default"
	var label := str(info.get(id, {}).get("label", ""))
	if label != "":
		return label
	var name := id
	for prefix in ["alsa_input.usb-", "alsa_input.pci-", "alsa_input.", "bluez_input.", "bluez_source."]:
		if name.begins_with(prefix):
			name = name.substr(prefix.length())
			break
	if id.begins_with("bluez_"):
		return "Bluetooth headset (%s)" % name.get_slice(".", 0)
	name = name.get_slice(".", 0)
	var dash := name.rfind("-")
	if dash > 0 and name.substr(dash + 1).is_valid_int():
		name = name.left(dash)
	name = name.replace("_", " ").strip_edges()
	return name if name != "" else id

## What the owner hears said when Automatic switches to it.
static func spoken_kind(id: String, info: Dictionary) -> String:
	match kind_of(id, info):
		"usb_mic", "usb":
			return "your USB microphone"
		"webcam":
			return "your webcam's microphone"
		"analog":
			return "the microphone in the computer's jack"
	return "that microphone"

## pactl's sources as {id: {label, bus, form, api, monitor, plugged}}; {} where it can't be read. Blocking: call it off
## the main thread (mic.gd does).
static func read_info() -> Dictionary:
	if OS.get_name() != "Linux":
		return {}
	var out := []
	if OS.execute("pactl", ["-f", "json", "list", "sources"], out) != 0 or out.is_empty():
		return {}
	return parse_info(str(out[0]))

## The same from pactl's JSON text (tests feed it).
static func parse_info(text: String) -> Dictionary:
	var parsed = JSON.parse_string(text)
	var info := {}
	if not parsed is Array:
		return info
	for source in parsed:
		if not source is Dictionary or str(source.get("name", "")) == "":
			continue
		var props: Dictionary = source.get("properties", {}) if source.get("properties") is Dictionary else {}
		var plugged := false
		var active := str(source.get("active_port", ""))
		for port in source.get("ports", []):
			if port is Dictionary and str(port.get("name", "")) == active:
				plugged = str(port.get("availability", "")) == "available"
		info[str(source["name"])] = {"label": str(source.get("description", "")),
			"bus": str(props.get("device.bus", "")), "form": str(props.get("device.form_factor", "")),
			"api": str(props.get("device.api", "")),
			"monitor": str(props.get("device.class", "")) == "monitor" or str(source["name"]).ends_with(".monitor"),
			"plugged": plugged}
	return info
