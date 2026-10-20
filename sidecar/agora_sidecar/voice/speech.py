"""What of a reply is spoken aloud (DECISIONS 97): conversation and quick answers only.

The rule: never read code aloud, never read full emails or long documents; speak summaries. A reply is spoken as a
short summary made here, by rules, from the reply's own words (no model call, so it costs nothing and cannot invent
anything): code blocks, inline code that isn't a plain word, tool results, quoted text, email headers, tables and
links are left out, markdown is read as plain words, and at most a few sentences are spoken. When anything was left
out or cut, the summary ends by saying the rest is in the chat. The full reply always stays in the chat.
"""
from __future__ import annotations

import re

# At most this many sentences and characters are spoken (about fifteen seconds of speech).
MAX_SENTENCES = 3
MAX_CHARS = 280
REST_IN_CHAT = "The rest is in the chat."
ONLY_IN_CHAT = "I've put that in the chat."

_FENCE = re.compile(r"(^|\n)[ \t]*(```|~~~)[^\n]*\n.*?(\n[ \t]*\2[ \t]*(?=\n|$)|$)", re.S)
_TOOL = re.compile(r"\[tool:[^\]]*\]|\[offline test model\]\s*", re.I)
_HEADER = re.compile(r"^\s*(from|to|cc|bcc|subject|date|sent|reply-to|message-id)\s*:\s*\S", re.I)
_ORIGINAL = re.compile(r"^\s*(-{2,}\s*(original message|forwarded message)\s*-{2,}|on .{4,80} wrote:)\s*$", re.I)
_LINK = re.compile(r"!?\[([^\]]*)\]\((?:[^)]*)\)")
_URL = re.compile(r"\b(?:https?://|www\.)\S+", re.I)
_EMAIL = re.compile(r"\b[\w.+-]+@[\w-]+\.[\w.-]+\b")
_INLINE = re.compile(r"`([^`\n]*)`")
_PLAIN_WORD = re.compile(r"^[A-Za-z][A-Za-z' -]{0,23}$")
_PATH = re.compile(r"(?<![\w])(?:[\w.-]+/)+[\w.-]+|\b[\w-]+\.(?:py|gd|json|md|tscn|gdshader|sh|js|ts|rs|go|toml|cfg|txt)\b")
_SENTENCE = re.compile(r"(?<=[.!?])\s+(?=[A-Z0-9\"'(])")


def spoken(reply: str) -> str:
    """The words to speak for `reply` (markdown-lite, as the chat shows it). Never empty for a non-empty reply."""
    text, cut = _strip(reply or "")
    sentences = [s.strip() for s in _SENTENCE.split(text) if s.strip()]
    said: list[str] = []
    length = 0
    for sentence in sentences:
        if len(said) >= MAX_SENTENCES or length + len(sentence) > MAX_CHARS:
            if not said:
                # One long sentence: its first words, to a word boundary.
                words = sentence[:MAX_CHARS].rsplit(" ", 1)[0].rstrip(",;:-")
                said.append(words + ".")
            cut = True
            break
        said.append(sentence)
        length += len(sentence) + 1
    if not said:
        return ONLY_IN_CHAT if (reply or "").strip() else ""
    words = " ".join(said)
    if not words.endswith((".", "!", "?")):
        words += "."
    return f"{words} {REST_IN_CHAT}" if cut else words


def plain_words(text: str) -> str:
    """All of `text`'s plain prose, by the same rules (no code, links, headers or quoted mail), uncut: a council member's
    speech, which the world sends a few sentences at a time as its subtitles (council.py, DECISIONS 189)."""
    return " ".join(_strip(text or "")[0].split())


def _strip(reply: str) -> tuple[str, bool]:
    """The reply's plain prose and whether anything was left out."""
    cut = False
    text, count = _FENCE.subn("\n", reply.replace("\r\n", "\n"))
    cut |= count > 0
    text, count = _TOOL.subn(" ", text)
    cut |= count > 0 and "[tool:" in reply.lower()
    kept: list[str] = []
    in_quote_block = False
    for line in text.split("\n"):
        stripped = line.strip()
        if _ORIGINAL.match(stripped):
            cut = True
            break  # everything after "----- Original Message -----" is the email
        if stripped.startswith(">") or _HEADER.match(stripped):
            cut = True
            in_quote_block = True
            continue
        if stripped.count("|") >= 2 or re.fullmatch(r"[-=*_|: ]{3,}", stripped or "x"):
            cut |= bool(stripped)
            continue  # tables and rules
        if line.startswith(("    ", "\t")) and stripped and not re.match(r"[-*+]|\d+[.)]", stripped):
            cut = True
            continue  # an indented code block
        if in_quote_block and not stripped:
            in_quote_block = False
        stripped = re.sub(r"^#{1,6}\s+", "", stripped)  # headings read as sentences
        item = re.match(r"^([-*+•]|\d+[.)])\s+(.*)$", stripped)
        if item:
            stripped = item.group(2)
            if stripped and stripped[-1] not in ".!?:":
                stripped += "."
        elif stripped and stripped[-1] == ":" and len(stripped) < 120:
            pass
        kept.append(stripped)
    text = "\n".join(kept)
    text = _LINK.sub(lambda m: m.group(1), text)
    text, count = _URL.subn("", text)
    cut |= count > 0
    text, count = _EMAIL.subn("an address", text)

    def inline(match: re.Match) -> str:
        nonlocal cut
        words = match.group(1).strip()
        if _PLAIN_WORD.match(words):
            return words
        cut = True
        return ""

    text = _INLINE.sub(inline, text)
    text, count = _PATH.subn("", text)
    cut |= count > 0
    text = re.sub(r"(\*\*|__|\*|_|~~)(?=\S)(.+?)(?<=\S)\1", r"\2", text)  # emphasis read plainly
    text = re.sub(r"[*_`#~<>{}\[\]\\|]", " ", text)
    text = re.sub(r"[^\w\s.,;:!?'\"()%&$£€+-]", " ", text)  # emoji and symbols are not read
    text = re.sub(r"\(\s*\)", " ", text)
    text = re.sub(r"\s+([.,;:!?])", r"\1", text)
    text = re.sub(r"([.,;:!?])(?=[^\s.,;:!?'\")])", r"\1 ", text)
    text = re.sub(r"\n{2,}", ". ", text)
    text = re.sub(r"\s+", " ", text).strip()
    text = re.sub(r"(?<=[.!?:])\.\s", " ", text)
    text = re.sub(r"\.{2,}", ".", text)
    text = re.sub(r":\s*$", ".", text)
    return text, cut
