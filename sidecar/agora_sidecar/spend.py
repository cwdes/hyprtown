"""What model calls cost: list prices, and a record of every conversation turn.

Tasks price each call against their budget (tasks.py). A conversation's turn can take several calls, and each is
recorded here:

    contractors/<id>/usage.jsonl   one line per turn, beside the transcript: its calls, their tokens by kind
                                   and the estimated cost at list prices
    chat_spend.json                each day's total for conversations, overall and per contractor, for the
                                   world to show (today() is in the history and done messages)

between() adds up the turns of any window from the per-turn lines, for "while you were away" (away.py).
"""
from __future__ import annotations

import json
import re
from datetime import date, datetime, timezone

from . import budgets
from .charter import now
from .store import ContractorStore, agora_home, write_json

USAGE_KEYS = ("input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
# USD per million tokens: input, output, cache read. Cache writes bill 1.25x input (5-minute TTL). List prices from
# platform.claude.com/docs/en/about-claude/pricing, checked 2026-10-08.
PRICES = {
    "claude-opus-5-5": (4.0, 20.0, 0.20),
    "claude-opus-5": (5.0, 25.0, 0.50),
    "claude-sonnet-5-5": (2.0, 10.0, 0.10),
    "claude-sonnet-5": (2.0, 10.0, 0.20),
    "claude-haiku-5-5": (0.10, 0.50, 0.01),
    "claude-haiku-4-5": (1.0, 5.0, 0.10),
    "claude-fable-5-1": (10.0, 50.0, 0.25),
    "offline-test": (0.0, 0.0, 0.0),
}
# A model priced by prompt length: a call whose prompt (input, cache reads and cache writes together) is longer than
# this many tokens pays the second set of prices, for the whole call. Claude Haiku 5.5: over 100,000 tokens.
LONG_PROMPT = {"claude-haiku-5-5": (100_000, (0.50, 2.50, 0.05))}
UNKNOWN_PRICE = (10.0, 50.0, 1.0)  # never under-count an unfamiliar model
LEDGER = "chat_spend.json"


def base_model(model: str) -> str:
    return re.sub(r"-\d{8}$", "", model or "")


def price_table(model: str) -> dict:
    """A model's list prices per million tokens for About: {"input", "output", "cache_read"}, and "long" (with the
    prompt length "above" which it applies) where the model has long-prompt prices."""
    base = base_model(model)
    inp, out, read = PRICES.get(base, UNKNOWN_PRICE)
    table: dict = {"input": inp, "output": out, "cache_read": read}
    if base in LONG_PROMPT:
        above, (long_in, long_out, long_read) = LONG_PROMPT[base]
        table["long"] = {"above": above, "input": long_in, "output": long_out, "cache_read": long_read}
    return table


def cost(model: str, usage: dict) -> float:
    base = base_model(model)
    inp, out, read = PRICES.get(base, UNKNOWN_PRICE)
    if base in LONG_PROMPT:
        above, long_prices = LONG_PROMPT[base]
        prompt = sum(int(usage.get(key) or 0) for key in
                     ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
        if prompt > above:
            inp, out, read = long_prices
    return (usage.get("input_tokens", 0) * inp + usage.get("output_tokens", 0) * out
            + usage.get("cache_read_input_tokens", 0) * read
            + usage.get("cache_creation_input_tokens", 0) * inp * 1.25) / 1_000_000


def tokens(usage: dict | None) -> dict:
    """The four kinds of token a call is billed for, as whole numbers (the API leaves some out, or null)."""
    return {key: int((usage or {}).get(key) or 0) for key in USAGE_KEYS}


class Turn:
    """The calls of one conversation turn, priced one by one (a fallback can answer with another model)."""

    def __init__(self) -> None:
        self.calls = 0
        self.models: list[str] = []
        self.usage = {key: 0 for key in USAGE_KEYS}
        self.cost = 0.0

    def add(self, model: str, usage: dict) -> None:
        counted = tokens(usage)
        self.calls += 1
        if model not in self.models:
            self.models.append(model)
        for key in USAGE_KEYS:
            self.usage[key] += counted[key]
        self.cost += cost(model, counted)


def record(store: ContractorStore, contractor_id: str, turn: Turn, stop_reason: str) -> None:
    """One line beside the transcript, and the day's totals. Only turns that called the model are recorded."""
    if not turn.calls:
        return
    day = date.today().isoformat()
    line = {"at": now(), "date": day, "models": turn.models, "calls": turn.calls, **turn.usage,
            "cost_usd": round(turn.cost, 6), "stop_reason": stop_reason}
    with (store.dir / "usage.jsonl").open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(line, ensure_ascii=False) + "\n")
    path = agora_home() / LEDGER
    ledger = _ledger()
    totals = ledger.setdefault(day, {"usd": 0.0, "turns": 0, "by_contractor": {}})
    mine = totals["by_contractor"].setdefault(contractor_id, {"usd": 0.0, "turns": 0})
    for entry in (totals, mine):
        entry["usd"] = round(entry["usd"] + turn.cost, 6)
        entry["turns"] += 1
    write_json(path, ledger)
    budgets.record(contractor_id, turn.cost)  # against the contractor's daily budget (DECISIONS 140)


def today(contractor_id: str) -> dict:
    """What conversations cost today: with this contractor, and with all of them together."""
    day = date.today().isoformat()
    totals = _ledger().get(day, {})
    mine = totals.get("by_contractor", {}).get(contractor_id, {})
    return {"date": day, "usd": mine.get("usd", 0.0), "turns": mine.get("turns", 0),
            "all_usd": totals.get("usd", 0.0), "all_turns": totals.get("turns", 0)}


def between(since: datetime, until: datetime) -> dict:
    """What conversations cost in a window, (since, until]: every turn recorded in contractors/<id>/usage.jsonl at a
    time inside it. For "while you were away" (away.py); a line that doesn't parse is left out."""
    usd, turns = 0.0, 0
    for path in sorted((agora_home() / "contractors").glob("*/usage.jsonl")):
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except OSError:
            continue
        for line in lines:
            try:
                turn = json.loads(line)
                at = datetime.fromisoformat(str(turn["at"]))
                cost_usd = float(turn.get("cost_usd") or 0.0)
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
            if at.tzinfo is None:
                at = at.replace(tzinfo=timezone.utc)
            if since < at <= until:
                usd += cost_usd
                turns += 1
    return {"usd": round(usd, 6), "turns": turns}


def _ledger() -> dict:
    try:
        ledger = json.loads((agora_home() / LEDGER).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return ledger if isinstance(ledger, dict) else {}
