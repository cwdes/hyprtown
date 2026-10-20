"""Each contractor's daily budget (charter v2, DECISIONS 140): what it spent today on model calls and how many tasks it
started, against the limits the charter and the owner's Permissions page set (Charter.budget, "usd_per_day" and
"tasks_per_day"; None is no limit).

    agent_spend.json   {"2026-10-08": {"builder": {"usd": 1.23, "tasks": 1}, ...}}   local days, KEEP_DAYS kept

Spending is recorded where it happens: a conversation turn (spend.record), Genesis' check-ins and triage
(oversight.record), a task's model calls and its start (tasks.py), sorting mail (mail.py). Each of those asks
refusal() first and says plainly when the day's budget is reached; a call can overshoot by its own cost and no more, as
oversight.py's caps do. Only the runtime writes the ledger; nothing here raises for bookkeeping's sake.
"""
from __future__ import annotations

import json
import math
from datetime import date

from .store import agora_home, log, write_json

LEDGER = "agent_spend.json"
KEEP_DAYS = 60
# Set by the charter whenever it loads: contractor id -> (name, budget). Contractors it doesn't know have no limit.
_limits: dict[str, tuple[str, dict]] = {}
# A project desk's agent -> its desk's id. Its daily runs and dollars have one home, its registry entry's `limits`
# (~/.agent-agora/projects.json: runs_per_day, usd_per_day), read here at each check, so the owner's edit there applies
# at once and no copy is kept anywhere else (DECISIONS 216). Everyone else's are the charter's, then the Permissions
# page's (Charter._with_levels).
_desks: dict[str, str] = {}


def configure(limits: dict[str, tuple[str, dict]], desks: dict[str, str] | None = None) -> None:
    global _limits, _desks
    _limits = dict(limits)
    _desks = dict(desks or {})


def _budget(contractor_id: str) -> tuple[str, dict]:
    """(name, budget) as it holds now: a desk agent's from its entry, everyone else's as the charter loaded it."""
    name, budget = _limits.get(contractor_id, (contractor_id, {}))
    desk_id = _desks.get(contractor_id)
    if desk_id:
        from . import projects
        entry = projects.entry(desk_id)
        if entry is not None:
            budget = {**budget, "usd_per_day": entry["limits"]["usd_per_day"],
                      "tasks_per_day": entry["limits"]["runs_per_day"]}
    return name, budget


def where(contractor_id: str, field: str = "tasks_per_day") -> str:
    """The one place this contractor's daily runs (or dollars) are set, for a refusal to name."""
    desk_id = _desks.get(contractor_id)
    if desk_id:
        name = "runs_per_day" if field == "tasks_per_day" else field
        return f"~/.agent-agora/projects.json ({desk_id}: limits.{name})"
    return "the Permissions page (tasks a day)" if field == "tasks_per_day" else "the Permissions page"


def known(contractor_id: str) -> bool:
    """Whether the charter loaded this contractor (one it doesn't know has no limit of its own)."""
    return contractor_id in _limits


def name_of(contractor_id: str) -> str:
    return _limits.get(contractor_id, (contractor_id, {}))[0] or contractor_id


def desk_of(contractor_id: str) -> str:
    """The desk whose entry holds this agent's limits, or ""."""
    return _desks.get(contractor_id, "")


def _day(day: str | None) -> str:
    return day or date.today().isoformat()


def _ledger() -> dict:
    try:
        data = json.loads((agora_home() / LEDGER).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _amount(value: object) -> float:
    ok = isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value >= 0
    return float(value) if ok else 0.0


def today(contractor_id: str, day: str | None = None) -> dict:
    """{"usd", "tasks"} spent and started today (or on `day`)."""
    entry = _ledger().get(_day(day), {})
    mine = entry.get(contractor_id, {}) if isinstance(entry, dict) else {}
    mine = mine if isinstance(mine, dict) else {}
    tasks = mine.get("tasks")
    return {"usd": round(_amount(mine.get("usd")), 6),
            "tasks": tasks if isinstance(tasks, int) and not isinstance(tasks, bool) and tasks >= 0 else 0}


def record(contractor_id: str, usd: float = 0.0, tasks: int = 0, day: str | None = None) -> None:
    """Counts spending after it happened. Malformed amounts are not counted; a failure to write is logged, never
    raised: the work itself matters more than its bookkeeping."""
    usd = _amount(usd)
    tasks = tasks if isinstance(tasks, int) and not isinstance(tasks, bool) and tasks > 0 else 0
    if not contractor_id or (not usd and not tasks):
        return
    key = _day(day)
    ledger = _ledger()
    entry = ledger.get(key) if isinstance(ledger.get(key), dict) else {}
    now = today(contractor_id, key)
    entry[contractor_id] = {"usd": round(now["usd"] + usd, 6), "tasks": now["tasks"] + tasks}
    ledger[key] = entry
    for old in sorted(ledger)[:-KEEP_DAYS]:
        del ledger[old]
    try:
        write_json(agora_home() / LEDGER, ledger)
    except OSError:
        log.exception("could not record %s's spending", contractor_id)


def limits(contractor_id: str) -> dict:
    return dict(_budget(contractor_id)[1])


def refusal(contractor_id: str, kind: str = "usd", pending: float = 0.0, day: str | None = None) -> str:
    """"" while the contractor may spend more today; else why not, in plain words. kind "usd": another model call
    (`pending`: what calls already made have cost but not yet been recorded); "task": a task starting (its count, and
    the day's spend)."""
    name, budget = _budget(contractor_id)
    spent = today(contractor_id, day)
    if kind == "task":
        most = budget.get("tasks_per_day")
        if most is not None and spent["tasks"] >= most:
            return (f"{name} has reached today's budget: {spent['tasks']} of {most} task{'s' if most != 1 else ''} "
                    f"started. Raise it in {where(contractor_id)}, or wait until tomorrow.")
    usd = budget.get("usd_per_day")
    if usd is not None and spent["usd"] + _amount(pending) >= usd:
        return (f"{name} has reached today's budget: ${spent['usd'] + _amount(pending):.2f} of ${usd:.2f} spent. "
                f"Raise it in {where(contractor_id, 'usd_per_day')}, or wait until tomorrow.")
    return ""


def snapshot(day: str | None = None) -> dict:
    """The world's "budgets" message: each contractor's limits, today's spend and tasks, and whether it is reached."""
    agents = {}
    for contractor_id in _limits:
        budget = _budget(contractor_id)[1]
        spent = today(contractor_id, day)
        reached = refusal(contractor_id, "task", day=day) if budget.get("tasks_per_day") is not None \
            else refusal(contractor_id, day=day)
        agents[contractor_id] = {"budget": dict(budget), **spent, "reached": reached,
                                 **({"set_in": where(contractor_id)} if contractor_id in _desks else {})}
    return {"type": "budgets", "date": _day(day), "agents": agents}
