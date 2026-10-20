"""What Genesis spends on its own initiative, and the daily caps on it.

Genesis is the one contractor that calls the model without the user starting a conversation or approving a task: it
checks in on running tasks at milestones, triages the questions other contractors bring it (asking another of its
reports first when one may know: those consults are triage too, DECISIONS 61), and answers the user's texts from the
phone. None of that has a task budget, so each purpose counts against a daily cap the user sets in About:

    genesis.json         {"caps": {"oversight": 1.0, "phone_chat": 3.0, "rounds": 0.5}, "rounds": {...}}
                                                                          USD per local day; 0 turns it off
                                                                          (rounds.py keeps its settings here too)
    genesis_spend.json   {"2026-10-01": {"checkins": {"usd": 0.04, "calls": 2}, "triage": {...}, ...}}
    genesis_calls.jsonl  one line per record(): {"at" (UTC), "date" (local), "purpose", "usd", "calls", "model", "ref"}

Check-ins and triage share the "oversight" cap; the phone chat has its own. A caller asks allowed() before a call and
record() after it, so a call can overshoot the cap by its own cost and no more: the next allowed() says no. Days are
local, as in spend.today(). Phone chat turns are also conversation turns, so spend.record() counts them there too;
this ledger only answers "may Genesis spend more on this today".

The daily ledger is what the caps read; between() is exact, from the per-call file, for reports over any window (the
away digest, the morning brief). Both keep KEEP_DAYS days. Only the runtime and the world write these files.
"""
from __future__ import annotations

import json
import math
from datetime import date, datetime, timezone

from . import budgets
from .charter import RIGHT_HAND
from .store import agora_home, log, read_log, set_aside, write_json

SETTINGS = "genesis.json"
LEDGER = "genesis_spend.json"
CALLS = "genesis_calls.jsonl"
# Each purpose and the cap it counts against.
# Rounds (rounds.py, DECISIONS 143, 271): Genesis' look over the agora when something changed, on the chatter model,
# under a cap of its own.
PURPOSES = {"checkins": "oversight", "triage": "oversight", "phone_chat": "phone_chat", "rounds": "rounds",
            # The board (DECISIONS 201): the grader's verdicts, Genesis' supervision decisions, the drift watcher.
            "grading": "oversight", "supervision": "oversight", "drift": "oversight"}
DEFAULT_CAPS = {"oversight": 1.0, "phone_chat": 3.0, "rounds": 0.5}
MAX_CAP = 50.0
KEEP_DAYS = 60


def _read(name: str) -> dict:
    try:
        data = json.loads((agora_home() / name).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _valid_cap(value: object) -> bool:
    return (isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)
            and 0 <= value <= MAX_CAP)


def caps() -> dict[str, float]:
    """The user's caps, with the defaults for any missing or malformed one."""
    stored = _read(SETTINGS).get("caps")
    stored = stored if isinstance(stored, dict) else {}
    return {cap: round(float(stored[cap]), 2) if _valid_cap(stored.get(cap)) else default
            for cap, default in DEFAULT_CAPS.items()}


def set_caps(changes: object) -> dict[str, float]:
    """Change some caps (from About). Unknown names and values outside 0..MAX_CAP are ignored."""
    current = caps()
    if isinstance(changes, dict):
        for cap, value in changes.items():
            if cap in current and _valid_cap(value):
                current[cap] = round(float(value), 2)
    settings = _read(SETTINGS)
    settings["caps"] = current
    write_json(agora_home() / SETTINGS, settings)
    return current


def _day(day: str | None) -> str:
    return day or date.today().isoformat()


def _purposes(day: str | None = None) -> dict[str, dict]:
    entry = _read(LEDGER).get(_day(day))
    entry = entry if isinstance(entry, dict) else {}
    out = {}
    for purpose in PURPOSES:
        item = entry.get(purpose)
        item = item if isinstance(item, dict) else {}
        usd = item.get("usd")
        calls = item.get("calls")
        out[purpose] = {"usd": float(usd) if _valid_spend(usd) else 0.0,
                        "calls": int(calls) if isinstance(calls, int) and calls >= 0 else 0}
    return out


def _valid_spend(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value >= 0


def spent(cap: str, day: str | None = None) -> float:
    """Today's spend (or `day`'s) against one cap."""
    return round(sum(item["usd"] for purpose, item in _purposes(day).items() if PURPOSES[purpose] == cap), 6)


def allowed(purpose: str, day: str | None = None, pending: float = 0.0) -> bool:
    """May Genesis make another call for this purpose today? `pending` is what calls already made have cost but not yet
    been recorded (a consult in triage records its calls when it ends), counted as if they had. False for an unknown
    purpose or a cap of 0."""
    cap = PURPOSES.get(purpose)
    if cap is None:
        return False
    limit = caps()[cap]
    if budgets.refusal(RIGHT_HAND, pending=max(0.0, float(pending)), day=day):
        return False  # Genesis' own daily budget (DECISIONS 140) is reached, whatever this cap says
    return limit > 0 and spent(cap, day) + max(0.0, float(pending)) < limit


def _label(value: object) -> str:
    return value if isinstance(value, str) and len(value) <= 64 else ""


def _when(value: datetime | None) -> datetime:
    """An aware UTC time; a naive one is taken as local time."""
    return (value or datetime.now(timezone.utc)).astimezone(timezone.utc)


def record(purpose: str, usd: float, calls: int = 1, day: str | None = None, *,
           model: str = "", ref: str = "", at: datetime | None = None) -> None:
    """Count a call (or several) after it was made. Unknown purposes and malformed amounts are not counted, and nothing
    here raises for bookkeeping's sake: a caller never fails because of it. `model` and `ref` (what the call was about:
    a run id, a question id, "phone") go to the per-call file only."""
    if (purpose not in PURPOSES or not _valid_spend(usd) or not isinstance(calls, int) or isinstance(calls, bool)
            or calls < 0):
        return
    ledger = _read(LEDGER)
    key = _day(day)
    new_day = key not in ledger
    entry = ledger.get(key) if isinstance(ledger.get(key), dict) else {}
    item = _purposes(key)[purpose]
    entry[purpose] = {"usd": round(item["usd"] + float(usd), 6), "calls": item["calls"] + calls}
    ledger[key] = entry
    for old in sorted(ledger)[:-KEEP_DAYS]:
        del ledger[old]
    if purpose != "phone_chat":  # a phone turn is a conversation turn, already counted there (spend.record)
        budgets.record(RIGHT_HAND, float(usd), day=day)
    try:
        write_json(agora_home() / LEDGER, ledger)
        if new_day:
            _trim(min(ledger))
        _append({"at": _when(at).isoformat(), "date": key, "purpose": purpose, "usd": round(float(usd), 6),
                 "calls": calls, "model": _label(model), "ref": _label(ref)})
    except OSError:
        log.exception("could not record Genesis' spending")


def _append(line: dict) -> None:
    with (agora_home() / CALLS).open("a+b") as handle:
        # A torn last line (a crash mid-write) gets its own line ending, so this record starts a line of its own.
        if handle.tell() > 0:
            handle.seek(-1, 2)
            if handle.read(1) != b"\n":
                handle.write(b"\n")
        handle.write((json.dumps(line, ensure_ascii=False) + "\n").encode("utf-8"))


def _is_call(line: object) -> bool:
    if not (isinstance(line, dict) and line.get("purpose") in PURPOSES and _valid_spend(line.get("usd"))
            and isinstance(line.get("calls"), int) and isinstance(line.get("date"), str)
            and isinstance(line.get("at"), str)):
        return False
    try:
        return datetime.fromisoformat(line["at"]).tzinfo is not None
    except ValueError:
        return False


def _calls() -> list[dict]:
    return read_log(agora_home() / CALLS, _is_call)


def _trim(oldest: str) -> None:
    """Drop per-call lines of days the daily ledger no longer keeps (at most once a day, when a day starts)."""
    path = agora_home() / CALLS
    if not path.exists():
        return
    lines = _calls()
    kept = [line for line in lines if line["date"] >= oldest]
    if len(kept) != len(lines):
        set_aside(path, kept, [], why="old")


def between(since: datetime, until: datetime) -> dict:
    """Exactly what Genesis spent in [since, until), from the per-call file: {"usd", "calls", "by_purpose": {purpose:
    {"usd", "calls"}}}. Naive times are taken as local; torn or malformed lines are skipped."""
    start, end = _when(since), _when(until)
    by_purpose = {purpose: {"usd": 0.0, "calls": 0} for purpose in PURPOSES}
    for line in _calls():
        if start <= datetime.fromisoformat(line["at"]) < end:
            item = by_purpose[line["purpose"]]
            item["usd"] = round(item["usd"] + float(line["usd"]), 6)
            item["calls"] += line["calls"]
    return {"usd": round(sum(item["usd"] for item in by_purpose.values()), 6),
            "calls": sum(item["calls"] for item in by_purpose.values()), "by_purpose": by_purpose}


def today(day: str | None = None) -> dict:
    """For About and Genesis' status: each cap, what it has spent and what is left, and each purpose's calls."""
    limits = caps()
    by_purpose = _purposes(day)
    spent_by_cap = {cap: spent(cap, day) for cap in limits}
    return {"date": _day(day), "caps": limits, "spent": spent_by_cap,
            "left": {cap: round(max(0.0, limits[cap] - spent_by_cap[cap]), 6) for cap in limits},
            "by_purpose": by_purpose}


def snapshot() -> dict:
    """The world's "genesis" message: today's caps and spend (sent on join and after every change)."""
    return {"type": "genesis", **today()}
