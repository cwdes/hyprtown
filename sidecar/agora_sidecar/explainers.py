"""Explainers (docs/research/hci_thesis.md §7.1, P1): an agent answers a question by making an object on its own table
and talking you through it. The model chooses the *form* from a fixed kit; the records supply the *values*.

This module is the server's half and, for now, groundwork only. It validates a spec, resolves every bound value from
its record (a model's own number is never shown as your data), stamps provenance and time, and returns the message the
world builds the object from (scripts/explainers/explainer.gd). No contractor can make one yet: the tool would come
with a new grant, `world.explain`, which is a charter change and waits for the owner (DECISIONS 68). Until then the
only explainers are **illustrations** (chalk on slate in the world, captioned "illustration: not your data"), made by
the tests and by the offline test server's demo (`demo()`, server.py's `explainer_demo`, --fake only).

A spec, as a model would write it (validated, bounded):

    {"kind": "bars" | "tokens", "title", "mode": "data" | "illustration",
     "items": [{"label", "bind"} | {"label", "value"}], "narration": [line, ...], "unit"?}

- `kind`: the kit. v1 builds `bars` and `tokens`; `timeline`, `model` and `flow` are known but not built yet and are
  refused as such; anything else is refused.
- `mode`: `data` (every value is a `bind`, resolved here from the records; a literal number is refused) or
  `illustration` (literal values allowed, never bound, always drawn in chalk and captioned as not your data).
- `bind`: a path in BINDINGS. Each binding names the grants that may read it, so an explainer never shows more than
  its maker could already read. A binding that doesn't resolve shows "unknown" on its part (value None), never a guess.
- Limits: bars 7 items (and a range of at most 50:1, else it is not a rough comparison: P4), tokens 60 in all; labels
  24 characters; a title 60; narration up to 6 lines of 140 characters, spoken only.

server -> client
    {"type": "explainer", "id", "by", "kind", "title", "mode", "unit", "items": [{"label", "value", "source"}],
     "narration", "made_at", "freshness": "live" | "as_of" | "illustration", "caption", "sources"}
"""
from __future__ import annotations

import math
import re
import secrets
from datetime import datetime, timezone
from typing import Callable

KINDS = ("bars", "tokens")
LATER_KINDS = ("timeline", "model", "flow")
MODES = ("data", "illustration")
GRANT = "world.explain"  # not in the charter yet: the owner decides (DECISIONS 68)
MAX_BARS = 7
MAX_TOKENS = 60
BAR_RANGE = 50.0
LABEL = 24
TITLE = 60
LINES = 6
LINE = 140
ILLUSTRATION = "Illustration: not your data"


class ExplainerError(ValueError):
    """A spec the kit refuses, with why in words a person reads."""


class Sources:
    """Where bound values come from: small callables over the server's records. Each returns a number or None."""

    def __init__(self, spend_today: Callable[[str], float | None] | None = None,
                 mail_counts: Callable[[], dict | None] | None = None,
                 runs: Callable[[], list[dict]] | None = None,
                 approvals_waiting: Callable[[], int | None] | None = None) -> None:
        self.spend_today = spend_today or (lambda _id: None)
        self.mail_counts = mail_counts or (lambda: None)
        self.runs = runs or (lambda: [])
        self.approvals_waiting = approvals_waiting or (lambda: None)


def _spend(sources: Sources, match: re.Match) -> float | None:
    return sources.spend_today(match[1])


def _mail(sources: Sources, match: re.Match) -> float | None:
    counts = sources.mail_counts()
    return counts.get(match[1]) if isinstance(counts, dict) else None


def _runs(sources: Sources, match: re.Match) -> float | None:
    return sum(1 for run in sources.runs() if run.get("source") == "task" and run.get("status") == match[1])


def _waiting(sources: Sources, _match: re.Match) -> float | None:
    return sources.approvals_waiting()


# path pattern, the grants that may read it (any one), its unit, how it resolves, and the record it comes from.
BINDINGS: list[tuple[re.Pattern, tuple[str, ...], str, Callable, str]] = [
    (re.compile(r"spend\.today\.([a-z0-9][a-z0-9_-]{0,40})"), ("agora.status",), "usd", _spend, "chat_spend.json"),
    (re.compile(r"mail\.counts\.(important|later|promotions)"), ("mail.read", "mail.brief"), "messages", _mail,
     "mail snapshot"),
    (re.compile(r"runs\.count\.(completed|failed|cancelled|interrupted|running)"), ("agora.status",), "tasks", _runs,
     "runs/"),
    (re.compile(r"approvals\.waiting"), ("agora.status",), "requests", _waiting, "approvals.json"),
]


def binding(path: str) -> tuple[re.Match, tuple[str, ...], str, Callable, str] | None:
    for pattern, grants, unit, resolve, record in BINDINGS:
        match = pattern.fullmatch(path)
        if match:
            return match, grants, unit, resolve, record
    return None


def _text(value: object, limit: int, what: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ExplainerError(f"{what} is missing.")
    text = " ".join(value.split())
    if len(text) > limit:
        raise ExplainerError(f"{what} is longer than {limit} characters.")
    return text


def _number(value: object, what: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ExplainerError(f"{what} is not a number.")
    number = float(value)
    if not math.isfinite(number):
        raise ExplainerError(f"{what} is not a finite number.")
    if number < 0:
        raise ExplainerError(f"{what} is negative; the kit shows amounts from zero.")
    return number


def validate(spec: object) -> dict:
    """The spec's shape and limits, before anything is resolved. Returns a cleaned copy or raises ExplainerError."""
    if not isinstance(spec, dict):
        raise ExplainerError("An explainer is an object.")
    kind = spec.get("kind")
    if kind in LATER_KINDS:
        raise ExplainerError(f"The {kind} explainer isn't built yet; use bars or tokens.")
    if kind not in KINDS:
        raise ExplainerError(f"Unknown kind {kind!r}: the kit has bars and tokens.")
    mode = spec.get("mode", "data")
    if mode not in MODES:
        raise ExplainerError(f"Unknown mode {mode!r}: data or illustration.")
    items = spec.get("items")
    if not isinstance(items, list) or not items:
        raise ExplainerError("An explainer needs at least one item.")
    if kind == "bars" and len(items) > MAX_BARS:
        raise ExplainerError(f"Bars take at most {MAX_BARS} items; more belongs in a 2D table.")
    if len(items) > MAX_TOKENS:
        raise ExplainerError(f"At most {MAX_TOKENS} items.")
    cleaned = []
    for index, item in enumerate(items):
        if not isinstance(item, dict):
            raise ExplainerError(f"Item {index + 1} is not an object.")
        entry = {"label": _text(item.get("label"), LABEL, f"Item {index + 1}'s label")}
        if mode == "data":
            if "value" in item:
                raise ExplainerError(f"Item {index + 1} has a number of its own; in data mode every value comes from "
                                     "a record (bind).")
            path = item.get("bind")
            if not isinstance(path, str) or binding(path) is None:
                raise ExplainerError(f"Item {index + 1} binds to {path!r}, which isn't a known record.")
            entry["bind"] = path
        else:
            if "bind" in item:
                raise ExplainerError("An illustration is never bound to records; use data mode for your data.")
            entry["value"] = _number(item.get("value"), f"Item {index + 1}'s value")
        cleaned.append(entry)
    narration = spec.get("narration", [])
    if not isinstance(narration, list) or len(narration) > LINES:
        raise ExplainerError(f"Narration is at most {LINES} lines.")
    lines = [_text(line, LINE, f"Narration line {index + 1}") for index, line in enumerate(narration)]
    unit = spec.get("unit", "")
    if not isinstance(unit, str) or len(unit) > 16:
        raise ExplainerError("The unit is at most 16 characters.")
    return {"kind": kind, "mode": mode, "title": _text(spec.get("title"), TITLE, "The title"), "items": cleaned,
            "narration": lines, "unit": unit}


def build(spec: object, maker: str, grants: dict[str, str] | None = None, sources: Sources | None = None,
          clock: Callable[[], datetime] | None = None) -> dict:
    """The `explainer` message: validated, every bound value resolved from its record, stamped. `grants` are the
    maker's (charter: capability -> allow/ask); data mode needs `world.explain` and, per binding, one of its grants."""
    clean = validate(spec)
    grants = grants or {}
    made_at = (clock or (lambda: datetime.now(timezone.utc)))().astimezone(timezone.utc).isoformat(timespec="seconds")
    items: list[dict] = []
    sources_used: list[dict] = []
    unit = clean["unit"]
    if clean["mode"] == "data":
        if grants.get(GRANT) != "allow":
            raise ExplainerError(f"{maker} can't make explainers from your records: that needs the {GRANT} grant, "
                                 "which only you can add to the charter.")
        sources = sources or Sources()
        for entry in clean["items"]:
            match, may_read, bound_unit, resolve, record = binding(entry["bind"])  # validated above
            if not any(grants.get(grant) for grant in may_read):
                raise ExplainerError(f"{maker} can't read {entry['bind']} (needs {' or '.join(may_read)}).")
            try:
                value = resolve(sources, match)
                value = float(value) if value is not None and math.isfinite(float(value)) else None
            except (TypeError, ValueError):
                value = None  # unknown, never a guess
            items.append({"label": entry["label"], "value": value, "source": entry["bind"]})
            sources_used.append({"bind": entry["bind"], "record": record})
            unit = unit or bound_unit
        freshness = "as_of"
        caption = ""
    else:
        items = [{"label": entry["label"], "value": entry["value"], "source": ""} for entry in clean["items"]]
        freshness = "illustration"
        caption = ILLUSTRATION
    known = [item["value"] for item in items if item["value"] is not None]
    positive = [value for value in known if value > 0]
    if clean["kind"] == "bars" and positive and max(positive) / min(positive) > BAR_RANGE:
        raise ExplainerError(f"Those values span more than {BAR_RANGE:.0f} to 1: too wide for a rough comparison. "
                             "Use tokens or say it in a sentence.")
    if clean["kind"] == "tokens":
        for item in items:
            if item["value"] is not None and item["value"] != int(item["value"]):
                raise ExplainerError("Tokens count whole things.")
        if sum(int(value) for value in known) > MAX_TOKENS:
            raise ExplainerError(f"Tokens show at most {MAX_TOKENS} things; say a larger count in a sentence.")
    return {"type": "explainer", "id": "exp_" + secrets.token_hex(4), "by": maker, "kind": clean["kind"],
            "title": clean["title"], "mode": clean["mode"], "unit": unit, "items": items,
            "narration": clean["narration"], "made_at": made_at, "freshness": freshness, "caption": caption,
            "sources": sources_used}


# The offline test server's demo: illustrations only, with made-up numbers that say so.
DEMOS = {
    "bars": {"kind": "bars", "title": "How an explainer reads (illustration)", "mode": "illustration", "unit": "",
             "items": [{"label": "Genesis", "value": 6}, {"label": "Mason", "value": 9},
                       {"label": "Mailman", "value": 3}],
             "narration": ["This is an illustration, drawn in chalk: none of these numbers are yours.",
                           "Each block is one of us, its height from the same floor, its number on the front.",
                           "Made from your records, the same blocks would be oak, and dated."]},
    "tokens": {"kind": "tokens", "title": "Counting things (illustration)", "mode": "illustration",
               "items": [{"label": "Finished", "value": 5}, {"label": "Failed", "value": 1},
                         {"label": "Waiting", "value": 2}],
               "narration": ["Chalk, so made up: one token per thing, so you count rather than judge sizes.",
                             "From your records they would be bronze, slate for a failure."]},
}


def demo(kind: str) -> dict:
    """An illustration of one kind, for the --fake demo (server.py) and the tests."""
    if kind not in DEMOS:
        raise ExplainerError(f"No demo for {kind!r}: bars or tokens.")
    return build(DEMOS[kind], "genesis")
