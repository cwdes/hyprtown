"""Who heard what the user said (DECISIONS 97). Proximity addressing, by fixed rules, before any model:

1. **Named**: the utterance opens with a contractor's name ("Genesis, what's new?", "Hey Mason ...") or ends on
   one after a comma ("... is it ready, Mason?"). A name in the middle ("ask the Mason to ...") is talk about it,
   not to it. A former name still counts for a while ("Builder, ..." reaches the Mason; display_names.py).
2. **Panel**: otherwise, the contractor whose chat panel is open.
3. **Facing**: otherwise, the contractor the world reports nearest in front of the player within a few metres.
4. **The room**: otherwise, the one the room the owner stands in gives its words to (`room`, chosen by the server from
   the place the world reports: Genesis in the council hall while no session sits, DECISIONS 196).
5. **Nobody**: otherwise no one. The world shows the words and discards them; nothing reaches a model.

Only contractors that can talk (the charter's) can be addressed; what the world reports is checked against them.
"""
from __future__ import annotations

import re
from dataclasses import dataclass

from ..display_names import also_called

GREETING = r"(?:(?:hey|hi|hello|ok|okay|yo|oh|so|and|well)[\s,.!]+)?"


@dataclass(frozen=True)
class Addressed:
    to: str | None   # the contractor's id, or None: nobody was addressed
    how: str         # "named", "panel", "facing" or ""


def names_of(contractors) -> dict[str, list[str]]:
    """id -> the words that name it: its display name, its former names and its id (Mason, Builder and "builder")."""
    out: dict[str, list[str]] = {}
    for contractor in contractors:
        words = {str(contractor.name).strip(), str(contractor.id).strip(), *also_called(contractor.name)}
        out[contractor.id] = sorted((w for w in words if w), key=len, reverse=True)
    return out


def named(text: str, names: dict[str, list[str]]) -> str | None:
    """The contractor `text` is said to by name, or None."""
    spoken = text.strip()
    for contractor_id, words in names.items():
        for word in words:
            name = re.escape(word)
            if re.match(rf"^\W*{GREETING}(?:the\s+)?{name}(?![\w'])", spoken, re.I):
                return contractor_id
            if re.search(rf",\s*(?:the\s+)?{name}\W*$", spoken, re.I):
                return contractor_id
    return None


def resolve(text: str, names: dict[str, list[str]], panel: str = "", facing: str = "", room: str = "") -> Addressed:
    if not text.strip():
        return Addressed(None, "")
    by_name = named(text, names)
    if by_name:
        return Addressed(by_name, "named")
    if panel and panel in names:
        return Addressed(panel, "panel")
    if facing and facing in names:
        return Addressed(facing, "facing")
    if room and room in names:
        return Addressed(room, "room")
    return Addressed(None, "")
