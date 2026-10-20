"""Display names that differ from the charter's wording.

`data/charter.json` is enforcement data the owner reviews, so its capability summaries still say "the
Correspondent" and "Builder". The contractors' stable ids are `correspondent` and `builder`; their display names are
"Mailman" and "Mason" (said "the Mason"; data/world_seed.json and the personas). Text taken from the charter for the
user's screen or a model's prompt goes through `shown()`.

A renamed contractor still answers to its former name for a while: "Builder, undo that" reaches the Mason
(`also_called()`, used by voice addressing and the undo phrase).
"""
from __future__ import annotations

import re

_RENAMED = ((re.compile(r"the Correspondent's"), "Mailman's"), (re.compile(r"the Correspondent"), "Mailman"),
            (re.compile(r"Correspondent's"), "Mailman's"), (re.compile(r"Correspondent"), "Mailman"),
            (re.compile(r"(^|[.!?]\s+)(?:the\s+)?Builder\b"), r"\1The Mason"),
            (re.compile(r"\b(?:the\s+)?Builder\b"), "the Mason"))

# A display name -> the names it was known by before, still heard as that contractor.
_FORMERLY = {"Mason": ("Builder",)}


def shown(text: str) -> str:
    for old, new in _RENAMED:
        text = old.sub(new, text)
    return text


def also_called(name: str) -> tuple[str, ...]:
    """The former names of the contractor now shown as `name` ("Mason" -> ("Builder",))."""
    return _FORMERLY.get(str(name).strip(), ())


def shown_snapshot(snapshot: dict) -> dict:
    """The charter snapshot with each capability's summary in the display names (a copy; the charter is untouched)."""
    capabilities = [{**c, "summary": shown(c["summary"])} if isinstance(c.get("summary"), str) else c
                    for c in snapshot.get("capabilities", [])]
    return {**snapshot, "capabilities": capabilities}
