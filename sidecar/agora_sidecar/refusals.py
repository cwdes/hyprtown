"""The words of a refusal, when a contractor asks for a tool its charter doesn't give it (usability round 1, fix 5).

A refusal used to say only "Not permitted: Mailman does not hold mail.brief.", which tells a person nothing and the
model little more. It now also names the capability in the charter's own words and who holds it, so the model can say
who can help, and the world can offer to ask them:

    Not permitted: Mailman does not hold mail.brief (Today's important mail). Genesis can do this: the user could ask
    Genesis.

The first sentence stays exactly as it was, so every check that reads it ("Not permitted", the capability id) still
holds, and the world shows the capability id only under Details (scripts/ui/chat_format.gd). This module only writes
words from the charter as loaded: it decides nothing, grants nothing and changes no check (the checks stay where they
are, in charter.py's active() at each call site).
"""
from __future__ import annotations

from .charter import Charter, Contractor


def holders(charter: Charter, capability: str, besides: Contractor | None = None) -> list[Contractor]:
    """The contractors whose charter gives them `capability` now (granted and built), in the charter's order."""
    return [c for c in charter.contractors.values()
            if (besides is None or c.id != besides.id) and charter.active(c, capability)]


def names(people: list[Contractor]) -> str:
    """"Genesis", "Genesis and Coach", "Genesis, Coach and Scout"."""
    shown = [c.name for c in people]
    return shown[0] if len(shown) == 1 else ", ".join(shown[:-1]) + " and " + shown[-1]


def not_held(charter: Charter, contractor: Contractor, capability: str) -> str:
    """The tool result for a call the charter doesn't allow: the old first sentence, the capability's label, and who
    can do it instead (or that nobody can until the user changes the charter)."""
    label = charter.capabilities.get(capability, {}).get("label", "")
    text = f"Not permitted: {contractor.name} does not hold {capability}"
    text += f" ({label})." if label else "."
    others = holders(charter, capability, contractor)
    if others:
        return text + f" {names(others)} can do this: the user could ask {others[0].name}."
    return text + " No contractor holds it; only the user can grant it, by changing the charter."
