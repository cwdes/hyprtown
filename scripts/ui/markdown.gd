extends RefCounted
## The markdown models write, as BBCode a RichTextLabel can show, and nothing more. Every "[" is escaped
## first, so neither a model nor a file name can inject a tag. Bold, italics, inline and fenced code,
## headings and bullets are converted; links become their plain text (nothing in a reply is clickable).
## Unclosed inline markers stay literal and an unclosed fence reads as code, so a reply that is still
## streaming renders safely at every step.

static var _code: RegEx
static var _bold: RegEx
static var _italic: RegEx
static var _link: RegEx
static var _heading: RegEx
static var _bullet: RegEx
static var _markup: RegEx

static func to_bbcode(source: String) -> String:
	_compile()
	var out := PackedStringArray()
	var fence := PackedStringArray()
	var in_fence := false
	for line in source.replace("\r\n", "\n").replace("[", "[lb]").split("\n"):
		if line.strip_edges(true, false).begins_with("```"):
			if in_fence:
				out.append("[code]%s[/code]" % "\n".join(fence))
				fence.clear()
			in_fence = not in_fence
			continue
		if in_fence:
			fence.append(line)
		else:
			out.append(_line(line))
	if in_fence:
		out.append("[code]%s[/code]" % "\n".join(fence))
	return "\n".join(out)

## The same markdown as plain text for a Label (which wraps without a width to manage): emphasis and code
## markers dropped, headings and bullets as to_bbcode writes them.
static func plain_text(source: String) -> String:
	if _markup == null:
		_markup = RegEx.create_from_string("\\[/?(?:b|i|code)\\]")
	return _markup.sub(to_bbcode(source), "", true).replace("[lb]", "[")

static func _compile() -> void:
	if _code != null:
		return
	_code = RegEx.create_from_string("`([^`\\n]+)`")
	_bold = RegEx.create_from_string("\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*")
	# *word* only when the stars hug the text, so "a * b * c" and 2*3*4 stay as written.
	_italic = RegEx.create_from_string("(?<![\\w*])\\*(?=[^\\s*])([^*\\n]*?[^\\s*])\\*(?![\\w*])")
	_link = RegEx.create_from_string("\\[lb\\]([^\\]\\n]*)\\]\\([^)\\s]*\\)")
	_heading = RegEx.create_from_string("^#{1,3}\\s+(.+)$")
	_bullet = RegEx.create_from_string("^(\\s*)[-*]\\s+(.*)$")

## Headings become bold lines and "- " / "* " items get a bullet; numbered items keep their numbers.
static func _line(line: String) -> String:
	var found := _heading.search(line)
	if found:
		return "[b]%s[/b]" % _inline(found.get_string(1))
	found = _bullet.search(line)
	if found:
		return found.get_string(1) + "• " + _inline(found.get_string(2))
	return _inline(line)

## Code spans are kept exactly as written; emphasis and links are converted only outside them.
static func _inline(text: String) -> String:
	var out := ""
	var at := 0
	for span in _code.search_all(text):
		out += _emphasis(text.substr(at, span.get_start() - at))
		out += "[code]%s[/code]" % span.get_string(1)
		at = span.get_end()
	return out + _emphasis(text.substr(at))

static func _emphasis(text: String) -> String:
	text = _link.sub(text, "$1", true)
	text = _bold.sub(text, "[b]$1[/b]", true)
	return _italic.sub(text, "[i]$1[/i]", true)
