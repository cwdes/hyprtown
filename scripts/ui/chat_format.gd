extends RefCounted
## How a conversation's records read in the chat (scripts/ui/chat_view.gd): pure functions over the text the Agora
## server sends, with nothing invented.
##
## - blocks(): a reply's markdown as the blocks the chat draws: text (BBCode for a RichTextLabel: bold, italics,
##   inline code in Plex Mono on a quiet fill, links, bullet and numbered lists, headings, quotes) and fenced code
##   (drawn on its own opaque reader). Every "[" is escaped first, so neither a model nor a file name can inject a
##   tag; unclosed markers stay literal and an unclosed fence reads as code, so a reply still streaming renders
##   safely at every step.
## - offline(): the offline test model's replies carry their tool's result inline, "[offline test model] … [tool:
##   …]" (sidecar/agora_sidecar/agent.py); this splits that into the words, the tool's result and the test-model mark.
## - event(): a tool's result (from the record, or from the bracket above) as the chat's event chip says it: a
##   short title faithful to the result's own words, its detail, a tone and the page it concerns. The chip's
##   tooltip keeps the record's exact text, so the short title never stands in for it.
const Tokens = preload("res://scripts/ui/tokens.gd")

## The offline test model's mark at the start of its replies.
const TEST_MARK := "[offline test model]"
## The longest record text a chip carries (its tooltip, its details).
const MAX_RECORD := 600
## Inline code's fill, a quiet white over the glass, as BBCode.
const CODE_FILL := "#ffffff17"
## Links in the glacier accent (Tokens.ACCENT), quote text at the secondary level.
const LINK_COLOR := "#9cc9e4"
const QUOTE_COLOR := "#eef2f5b8"

static var _code: RegEx
static var _bold: RegEx
static var _italic: RegEx
static var _link: RegEx
static var _heading: RegEx
static var _bullet: RegEx
static var _number: RegEx
static var _quote: RegEx
static var _rule: RegEx
static var _tool: RegEx
static var _created: RegEx
static var _refused: RegEx
static var _chart: RegEx

static func _compile() -> void:
	if _code != null:
		return
	_code = RegEx.create_from_string("`([^`\\n]+)`")
	_bold = RegEx.create_from_string("\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*")
	# *word* only when the stars hug the text, so "a * b * c" and 2*3*4 stay as written.
	_italic = RegEx.create_from_string("(?<![\\w*])\\*(?=[^\\s*])([^*\\n]*?[^\\s*])\\*(?![\\w*])")
	# A markdown link (its "[" already escaped to "[lb]"), or a bare web address (its last character not punctuation).
	_link = RegEx.create_from_string("\\[lb\\]([^\\]\\n]*)\\]\\((https?://[^)\\s\\[\\]]+)\\)|(?<![\\w/=])(https?://[^\\s\\[\\]<>()]*[^\\s\\[\\]<>().,;:!?'\"])")
	_heading = RegEx.create_from_string("^(#{1,6})\\s+(.+)$")
	_bullet = RegEx.create_from_string("^(\\s*)[-*+]\\s+(.*)$")
	_number = RegEx.create_from_string("^(\\s*)(\\d{1,3})[.)]\\s+(.*)$")
	_quote = RegEx.create_from_string("^>\\s?(.*)$")
	_rule = RegEx.create_from_string("^\\s*([-*_])(\\s*\\1){2,}\\s*$")
	# The offline model's tool result: " [tool: …]" at the very end of its reply (agent.py's FakeAgent).
	_tool = RegEx.create_from_string("\\s?\\[tool: ([\\s\\S]*)\\]\\s*$")
	_created = RegEx.create_from_string("^(.+?) was created \\(")
	_chart = RegEx.create_from_string("^(ch_[0-9a-f]{8}):")  # make_chart's line (sidecar charts.describe)
	# A refusal from the charter (sidecar/agora_sidecar/refusals.py): who, the capability id, its label, who holds it
	# and whom to ask; records written before the label and holders were added carry only the first two.
	_refused = RegEx.create_from_string("^Not permitted: (.+?) does not hold ([\\w.]+)(?: \\(([^)]*)\\))?\\.(?: (.+?) can do this: the user could ask (.+?)\\.)?")

# ---- the offline model's inline tool result ----------------------------------------------------------------

## {"body": the words, "test": whether the reply carries the test model's mark, "tool": the result's text ("" for
## none), "open": a "[tool:" still streaming in, without its "]" yet (its words are held back, not shown raw)}.
static func offline(text: String) -> Dictionary:
	_compile()
	var out := {"body": text, "test": false, "tool": "", "open": false}
	var body := text
	if body.begins_with(TEST_MARK):
		out["test"] = true
		body = body.trim_prefix(TEST_MARK).strip_edges(true, false)
	# Only the test model writes the bracket; a real model's words are left exactly as written.
	if out["test"]:
		var found := _tool.search(body)
		if found:
			out["tool"] = found.get_string(1).strip_edges()
			body = body.substr(0, found.get_start())
		else:
			var at := body.rfind("[tool:")
			if at >= 0:
				out["open"] = true
				body = body.substr(0, at)
		# "Did the tool run?" in a streaming partial "[too" is unknowable; hold back a trailing "[" fragment too.
		var tail := body.rfind("[")
		if tail >= 0 and "[tool:".begins_with(body.substr(tail)) and tail > body.length() - 7:
			body = body.substr(0, tail)
	out["body"] = body.strip_edges()
	return out

# ---- tool results as event chips -------------------------------------------------------------------------------

## What a tool's result says, for its chip: {"title", "detail", "tone" (a Tokens colour), "link" ("approvals",
## "notebook", "work", "contractors" or ""), "kind" ("action", "read" or "failed"), "record" (the exact text, cut to
## MAX_RECORD)}. `tool` is the tool's name when the record has it ("" for the offline model's bracket), `failed`
## the record's own is_error. Words come from the result's own text first, so a chip never claims more than it.
static func event(tool: String, text: String, failed: bool = false) -> Dictionary:
	_compile()
	var record := text.strip_edges()
	# A read that tainted the turn carries a note to the model after a blank line; it is not part of the result.
	var cut := record.find("\n\n(For the rest of this turn")
	if cut >= 0:
		record = record.substr(0, cut)
	if record.length() > MAX_RECORD:
		record = record.left(MAX_RECORD - 1) + "…"
	var out := {"title": "", "detail": "", "tone": Tokens.OFFLINE, "link": "", "kind": "read", "record": record}
	var first := record.get_slice("\n", 0)
	if record.begins_with("{\"INVALID_INPUT\""):
		return _with(out, "A tool call was malformed, so it didn't run", "", Tokens.FAILED, "", "failed")
	var refused := _refused.search(record)
	if refused:
		return refusal(out, refused)
	for prefix in ["Not permitted", "Not made", "Not drawn", "Not done", "Not asked", "Not started", "Task refused", "Proposal refused", "Tidy-up refused"]:
		if record.begins_with(prefix + ":"):
			return _with(out, prefix, record.trim_prefix(prefix + ":").strip_edges(), Tokens.FAILED, "", "failed")
	if record.begins_with("Submitted for the user's approval"):
		# The tidy-up's names what it would do ("…approval: Tidy your inbox: archive 4 messages. Nothing has changed…").
		var what := ""
		if record.begins_with("Submitted for the user's approval:"):
			what = record.trim_prefix("Submitted for the user's approval:").get_slice(". Nothing", 0).strip_edges()
		return _with(out, "Submitted for your approval", what, Tokens.NEEDS_YOU, "approvals", "action")
	if record.begins_with("Submitted, but it can't start yet:"):
		return _with(out, "Submitted, but it can't start yet", record.trim_prefix("Submitted, but it can't start yet:").strip_edges(),
			Tokens.NEEDS_YOU, "approvals", "action")
	# Charter v2's Suggest level (DECISIONS 140): filed for you to read; nothing is carried out.
	if record.begins_with("Filed as a suggestion"):
		return _with(out, "Suggested · nothing carried out", "It may only suggest this; raise its level on the Permissions tab to let it go ahead.",
			Tokens.NEEDS_YOU, "approvals", "action")
	# What it did on its own at "Do and tell me", as the server reported it to you (the history's reports).
	if tool == "report":
		return _with(out, "Did this on its own · told you", record, Tokens.INFO, "approvals", "action")
	# "Builder" in records written before the rename (DECISIONS 165).
	if record.begins_with("Asked: the Mason's request waits for the user's approval") or record.begins_with("Asked: Builder's request waits for the user's approval"):
		return _with(out, "Asked the Mason · waits for your approval", "", Tokens.NEEDS_YOU, "approvals", "action")
	if record.begins_with("Started:"):
		return _with(out, "Task started", "The charter lets it begin without asking. A change whose checks all pass can go in on its own, with Undo; anything else waits for your review.",
			Tokens.SUCCESS, "work", "action")
	var created := _created.search(first)
	if created:
		return _with(out, "Created " + created.get_string(1), "The charter allows this without asking.", Tokens.SUCCESS, "contractors", "action")
	if record == "Saved." and tool in ["", "remember"]:
		return _with(out, "Noted in memory", "", Tokens.SUCCESS, "notebook", "action")
	if record == "Removed." and tool in ["", "forget"]:
		return _with(out, "Removed a note from memory", "", Tokens.SUCCESS, "notebook", "action")
	if tool == "round":
		# Genesis' round (sidecar/agora_sidecar/rounds.py): its report, where the conversation stood then.
		return _with(out, "Round skipped" if failed else "On its round", record, Tokens.OFFLINE if failed else Tokens.INFO, "", "read")
	if record.begins_with("Started a thread with"):
		return _with(out, "Started a thread", record.get_slice(". ", 0).trim_prefix("Started a thread with "), Tokens.INFO, "", "action")
	if tool == "make_chart" and not failed:
		# charts.py's line starts with the chart's id; the chat draws the chart itself under this chip (chart_card.gd).
		var made := _chart.search(first)
		if made:
			out["chart"] = made.get_string(1)
			return _with(out, "Made a chart", "", Tokens.INFO, "", "action")
	if failed:
		return _with(out, "Didn't work", first, Tokens.FAILED, "", "failed")
	var reads := {"agora_status": "Checked how everyone's doing", "read_mail": "Read your mail",
		"important_mail": "Looked for important mail", "read_message": "Read a message", "ask_contractor": "Asked another contractor"}
	return _with(out, reads.get(tool, "Looked something up"), "", Tokens.OFFLINE, "", "read")

## A refusal in plain words (usability fix 5): "Mailman can't do that", what it would have needed in the charter's own
## words and who can help, never the capability id, which stays in the record under Details. `ask` names the
## contractor the chip offers to ask instead ("" when nobody holds it).
static func refusal(out: Dictionary, found: RegExMatch) -> Dictionary:
	var who := found.get_string(1)
	var label := found.get_string(3)
	var helpers := found.get_string(4)
	var detail := "Its charter doesn't allow that."
	if label != "" and helpers != "":
		detail = "That needs “%s”, which %s can do." % [label, helpers]
	elif label != "":
		detail = "That needs “%s”, which no one here can do yet. Only you can allow it, in the charter." % label
	elif helpers != "":
		detail = "%s can do that." % helpers
	_with(out, "%s can't do that" % who, detail, Tokens.FAILED, "", "failed")
	out["ask"] = found.get_string(5)
	return out

static func _with(out: Dictionary, title: String, detail: String, tone: Color, link: String, kind: String) -> Dictionary:
	out["title"] = title
	out["detail"] = detail
	out["tone"] = tone
	out["link"] = link
	out["kind"] = kind
	return out

# ---- markdown-lite --------------------------------------------------------------------------------------------

## A reply as the chat draws it: [{"kind": "text", "bbcode"}, {"kind": "code", "text", "lang"}, …], in order.
static func blocks(source: String) -> Array:
	_compile()
	var out := []
	var lines := PackedStringArray()
	var fence := PackedStringArray()
	var lang := ""
	var in_fence := false
	for line in source.replace("\r\n", "\n").split("\n"):
		var stripped := line.strip_edges(true, false)
		if stripped.begins_with("```"):
			if in_fence:
				out.append({"kind": "code", "text": "\n".join(fence), "lang": lang})
				fence.clear()
			else:
				_flush(out, lines)
				lang = stripped.trim_prefix("```").strip_edges()
			in_fence = not in_fence
			continue
		if in_fence:
			fence.append(line)
		else:
			lines.append(line)
	if in_fence:
		out.append({"kind": "code", "text": "\n".join(fence), "lang": lang})
	else:
		_flush(out, lines)
	return out

## Plain words of a reply (no markers), for tests, tooltips and screen readers.
static func plain(source: String) -> String:
	var parts := PackedStringArray()
	for block in blocks(source):
		if block["kind"] == "code":
			parts.append(block["text"])
		else:
			var label := RichTextLabel.new()
			label.bbcode_enabled = true
			label.text = block["bbcode"]
			parts.append(label.get_parsed_text())
			label.free()
	return "\n".join(parts)

## A run of prose lines as one text block, its blank lines trimmed at both ends.
static func _flush(out: Array, lines: PackedStringArray) -> void:
	while not lines.is_empty() and lines[0].strip_edges() == "":
		lines.remove_at(0)
	while not lines.is_empty() and lines[lines.size() - 1].strip_edges() == "":
		lines.remove_at(lines.size() - 1)
	if lines.is_empty():
		return
	out.append({"kind": "text", "bbcode": to_bbcode(lines)})
	lines.clear()

## Prose lines as BBCode. Consecutive bullets become one list (nested by indent), numbered items that count from 1 a
## numbered list; a blank line is a half-line gap, not a whole empty line.
static func to_bbcode(lines: PackedStringArray) -> String:
	var out := PackedStringArray()
	# Open lists, innermost last: "ul" or "ol", with the indent each was opened at.
	var open: Array = []
	var gap := false
	for raw in lines:
		var line := raw.replace("[", "[lb]")
		var bullet := _bullet.search(line)
		var number := _number.search(line)
		if number and open.is_empty() and number.get_string(2) != "1":
			number = null  # a list that doesn't count from 1 keeps its own numbers, as written
		if bullet or number:
			var found := bullet if bullet else number
			var indent := found.get_string(1).replace("\t", "    ").length()
			var kind := "ul" if bullet else "ol"
			while not open.is_empty() and (indent < open[-1][1] or (indent == open[-1][1] and open[-1][0] != kind)):
				out.append("[/%s]" % open.pop_back()[0])
			if open.is_empty() or indent > open[-1][1]:
				if gap and open.is_empty():
					out.append(_gap())
				out.append("[ul bullet=•]" if kind == "ul" else "[ol type=1]")
				open.append([kind, indent])
			out.append(_inline((bullet.get_string(2) if bullet else number.get_string(3))) + "\n")
			gap = false
			continue
		if line.strip_edges() == "":
			gap = true
			continue
		while not open.is_empty():
			out.append("[/%s]" % open.pop_back()[0])
		if gap and not out.is_empty():
			out.append(_gap())
		gap = false
		out.append(_line(line) + "\n")
	while not open.is_empty():
		out.append("[/%s]" % open.pop_back()[0])
	return "".join(out).strip_edges(false, true)

## A blank line between paragraphs, as a gap of half a line (an empty line in a small size; a space would keep the
## paragraph's full height).
static func _gap() -> String:
	return "[font_size=6]\n[/font_size]"

static func _line(line: String) -> String:
	var found := _heading.search(line)
	if found:
		var size := 17 if found.get_string(1).length() <= 2 else 15
		return "[font_size=%d][b]%s[/b][/font_size]" % [size, _inline(found.get_string(2))]
	if _rule.search(line):
		return "[color=#ffffff40]────────[/color]"
	found = _quote.search(line)
	if found:
		return "[indent][color=%s]%s[/color][/indent]" % [QUOTE_COLOR, _inline(found.get_string(1))]
	return _inline(line)

## Code spans are kept exactly as written (mono on a quiet fill); links and emphasis are converted only outside them.
static func _inline(text: String) -> String:
	var out := ""
	var at := 0
	for span in _code.search_all(text):
		out += _links(text.substr(at, span.get_start() - at))
		out += "[bgcolor=%s][code]%s[/code][/bgcolor]" % [CODE_FILL, span.get_string(1)]
		at = span.get_end()
	return out + _links(text.substr(at))

## Web links (markdown or bare) become [url] in the accent, their address their meta; the rest gets emphasis.
static func _links(text: String) -> String:
	var out := ""
	var at := 0
	for found in _link.search_all(text):
		out += _emphasis(text.substr(at, found.get_start() - at))
		var address := found.get_string(2) if found.get_string(2) != "" else found.get_string(3)
		var words := found.get_string(1) if found.get_string(2) != "" else address
		out += "[url=%s][color=%s]%s[/color][/url]" % [address, LINK_COLOR, _emphasis(words)]
		at = found.get_end()
	return out + _emphasis(text.substr(at))

static func _emphasis(text: String) -> String:
	text = _bold.sub(text, "[b]$1[/b]", true)
	return _italic.sub(text, "[i]$1[/i]", true)

# ---- times ------------------------------------------------------------------------------------------------------

## When something happened, as a group header says it: "now", "4 min", "14:02", "Yesterday 14:02", "Oct 3, 14:02".
static func relative_time(unix: float, now: float) -> String:
	var ago := now - unix
	if ago < 60.0:
		return "now"
	if ago < 3600.0:
		return "%d min" % int(ago / 60.0)
	var then := Time.get_datetime_dict_from_unix_time(int(unix + _offset()))
	var today := Time.get_datetime_dict_from_unix_time(int(now + _offset()))
	var clock := "%02d:%02d" % [then["hour"], then["minute"]]
	if then["year"] == today["year"] and then["month"] == today["month"] and then["day"] == today["day"]:
		return clock
	if ago < 2 * 86400.0 and today["weekday"] == (int(then["weekday"]) + 1) % 7:
		return "Yesterday " + clock
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%s %d, %s" % [MONTHS[int(then["month"]) - 1], then["day"], clock]

## The exact local time, for a tooltip: "14:02:31".
static func clock_time(unix: float) -> String:
	var then := Time.get_datetime_dict_from_unix_time(int(unix + _offset()))
	return "%02d:%02d:%02d" % [then["hour"], then["minute"], then["second"]]

static func _offset() -> float:
	return Time.get_time_zone_from_system().get("bias", 0) * 60.0
