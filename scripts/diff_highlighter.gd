extends SyntaxHighlighter
## Colours a unified diff one line at a time, for the 2D change reader: additions green, removals red, hunk
## headers lavender, file headers in the accent. The reader tints the same rows' backgrounds (artifacts.gd), so
## a change reads at a glance; everything else stays quiet. Colours are the status tokens, lightened for text.
## Additions: Tokens.SUCCESS lightened 55 %.
const ADDED := Color("a2eab4")
## Removals: Tokens.FAILED lightened 50 %.
const REMOVED := Color("ffa1a2")
## Hunk headers: a quiet lavender, apart from the accent of the file headers.
const HUNK := Color("c2b8f5")
## File headers: Tokens.ACCENT.
const HEADER := Color("9cc9e4")
## Unchanged lines: Tokens.INK at 0.9.
const PLAIN := Color(0.933, 0.949, 0.961, 0.9)

func _get_line_syntax_highlighting(line: int) -> Dictionary:
	var text := get_text_edit().get_line(line)
	var color := PLAIN
	if text.begins_with("diff --git") or text.begins_with("+++ ") or text.begins_with("--- ") \
			or text.begins_with("index ") or text.begins_with("new file") or text.begins_with("deleted file") \
			or text.begins_with("Binary files"):
		color = HEADER
	elif text.begins_with("@@"):
		color = HUNK
	elif text.begins_with("+"):
		color = ADDED
	elif text.begins_with("-"):
		color = REMOVED
	return {0: {"color": color}}
