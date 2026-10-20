"""Which Claude model each agent uses (DECISIONS 141).

Each agent has two: `chat`, for its conversations with the user (the world, the phone), and `background`, for what it
does on its own (Genesis' check-ins and triage, its rounds and its supervision decisions on the board, one agent asking
another, sorting mail). Ask for one with

    models.for_agent("genesis")                  -> "claude-sonnet-5-5"
    models.for_agent("genesis", "background")    -> "claude-haiku-5-5"

and build the request's model-dependent fields with request_options(model). That is the whole interface for new
features (agent-to-agent talk, Genesis' rounds): pick the purpose, never a model id.

The defaults are in data/models.json, one place, and not the charter: a model is not a permission, and nothing here
grants or limits anything (the daily budgets in the charter do that, priced per model in spend.py). The owner changes
an agent's models from About; those choices live outside git in ~/.agent-agora/models.json and win over the defaults.
Only a model listed in `choices` can be set, so no request goes out shaped for a model this code doesn't know.
AGORA_MODEL no longer touches conversations: it is the model for Builder's API tasks (tasks.py).
"""
from __future__ import annotations

import json
from typing import Any

from .store import REPO_ROOT, agora_home, write_json

DEFAULTS = REPO_ROOT / "data" / "models.json"
SETTINGS = "models.json"  # in ~/.agent-agora: the owner's choices from About
PURPOSES = ("chat", "background")
FALLBACK = {"chat": "claude-sonnet-5-5", "background": "claude-haiku-5-5"}  # if data/models.json can't be read
# Server-side fallback ("fallbacks": "default") isn't offered on these (Claude Haiku 5.5 has none): their requests
# leave it, and its beta header, out.
NO_FALLBACK = ("claude-haiku-",)
FALLBACK_BETA = "server-side-fallback-2026-07-01"
# If the frozen prompt does change (the user edits the charter or a persona), drop reasoning written under the old one
# instead of failing the turn. Every choice (Opus 5.5, Sonnet 5.5, Haiku 5.5) takes it.
BINDING_BETA = "thinking-binding-controls-2026-08-01"
THINKING = {"type": "adaptive", "block_binding": {"prefix_mismatch_behavior": "drop_block"}}


def _load(path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def defaults() -> dict:
    """data/models.json: {"default": {purpose: model}, "agents": {id: {purpose: model}}, "choices": [...]}."""
    return _load(DEFAULTS)


def choices() -> list[dict]:
    """The models the owner can pick from: [{"id", "label"}]."""
    found = [c for c in defaults().get("choices", []) if isinstance(c, dict) and isinstance(c.get("id"), str)]
    return [{"id": c["id"], "label": str(c.get("label") or c["id"])} for c in found]


def _choice_ids() -> set[str]:
    return {c["id"] for c in choices()}


def owner_settings() -> dict[str, dict[str, str]]:
    """The owner's choices from About ({agent id: {purpose: model}}), keeping only valid entries."""
    raw = _load(agora_home() / SETTINGS).get("agents", {})
    allowed = _choice_ids()
    out: dict[str, dict[str, str]] = {}
    if isinstance(raw, dict):
        for agent_id, picks in raw.items():
            if isinstance(agent_id, str) and isinstance(picks, dict):
                kept = {p: m for p, m in picks.items() if p in PURPOSES and m in allowed}
                if kept:
                    out[agent_id] = kept
    return out


def default_for(agent_id: str, purpose: str = "chat") -> str:
    """The model data/models.json gives this agent for this purpose."""
    purpose = purpose if purpose in PURPOSES else "chat"
    data = defaults()
    agent = data.get("agents", {}).get(agent_id, {})
    if isinstance(agent, dict) and isinstance(agent.get(purpose), str):
        return agent[purpose]
    desks = data.get("desks", {})
    if isinstance(desks, dict) and isinstance(desks.get(purpose), str) and _desk(agent_id) is not None:
        return desks[purpose]
    base = data.get("default", {})
    if isinstance(base, dict) and isinstance(base.get(purpose), str):
        return base[purpose]
    return FALLBACK[purpose]


def for_agent(agent_id: str, purpose: str = "chat") -> str:
    """The model this agent uses for `purpose` ("chat" or "background"): the owner's choice from About, else the
    default in data/models.json. Read at each call, so a change in About applies from the next call on."""
    purpose = purpose if purpose in PURPOSES else "chat"
    chosen = owner_settings().get(agent_id, {}).get(purpose)
    return chosen or default_for(agent_id, purpose)


EFFORTS = ("low", "medium", "high", "xhigh", "max")
WORK = ("analysis", "docs", "code")


def effort_for(agent_id: str, fallback: str = "medium") -> str:
    """The effort of this agent's conversation turns from data/models.json (the agent's own, else `default`'s), or
    `fallback` (agent.EFFORT) when neither names one. A seed contractor's own effort still wins (agent.py)."""
    data = defaults()
    desks = data.get("desks") if agent_id not in data.get("agents", {}) and _desk(agent_id) is not None else None
    for entry in (data.get("agents", {}).get(agent_id), desks, data.get("default")):
        if isinstance(entry, dict) and entry.get("effort") in EFFORTS:
            return entry["effort"]
    return fallback


def _desk(agent_id: str) -> dict | None:
    """The project desk whose agent this is (projects.for_agent), or None."""
    from . import projects
    try:
        return projects.for_agent(agent_id)
    except Exception:  # a broken shipped registry stops the server elsewhere; a model lookup never does
        return None


def desk_claude_code() -> str:
    """The Claude Code model a new desk entry gets when it names none (`claude_code.desks`, Opus)."""
    table = defaults().get("claude_code")
    model = str((table if isinstance(table, dict) else {}).get("desks") or "opus")
    return model if model in ("sonnet", "opus", "haiku") else "opus"


def claude_code_model(agent_id: str, work: str = "", failed_before: bool = False) -> str:
    """The Claude Code CLI alias a task runs on (`--model`). A project desk's agent (the Lab's too): its entry's
    limits.model, the one place a desk's model is set (DECISIONS 216). The Mason: by the kind of work (the job's
    `work`, else its usual kind): Sonnet for analysis, write-ups and docs, Opus for substantial code. Either way
    `after_failure` (Opus) once a run of the same job failed. "" leaves the CLI's own default."""
    table = defaults().get("claude_code")
    table = table if isinstance(table, dict) else {}
    by_work = table.get("work") if isinstance(table.get("work"), dict) else {}
    agents = table.get("agents") if isinstance(table.get("agents"), dict) else {}
    desk = _desk(agent_id) if agent_id not in agents else None
    if desk is not None:
        model = str(desk["limits"].get("model") or desk_claude_code())
    else:
        kind = work if work in WORK else str(agents.get(agent_id) or "analysis")
        model = str(by_work.get(kind) or "")
    escalate = str(table.get("after_failure") or "")
    if failed_before and escalate:
        model = escalate
    return model if model.replace("-", "").replace(".", "").isalnum() else ""


def set_model(agent_id: str, purpose: str, model: str | None) -> None:
    """The owner's choice from About. `model` None (or the default itself) goes back to the default. Raises
    ValueError for an unknown purpose or a model not in `choices`."""
    if purpose not in PURPOSES:
        raise ValueError(f"unknown purpose {purpose!r}")
    if not isinstance(agent_id, str) or not agent_id or len(agent_id) > 64:
        raise ValueError("unknown agent")
    if model is not None and model not in _choice_ids():
        raise ValueError(f"{model!r} isn't one of the models you can choose")
    settings = owner_settings()
    picks = settings.setdefault(agent_id, {})
    if model is None or model == default_for(agent_id, purpose):
        picks.pop(purpose, None)
    else:
        picks[purpose] = model
    if not picks:
        settings.pop(agent_id, None)
    home = agora_home()
    home.mkdir(parents=True, exist_ok=True)
    write_json(home / SETTINGS, {"agents": settings})


def request_options(model: str) -> dict[str, Any]:
    """The request fields that depend on the model: adaptive thinking (kept through a prompt change), and server-side
    fallback on a model that has it. Spread into a beta messages request beside model=, max_tokens= and the rest."""
    options: dict[str, Any] = {"thinking": THINKING, "betas": [BINDING_BETA]}
    if not any(model.startswith(prefix) for prefix in NO_FALLBACK):
        options["betas"] = [FALLBACK_BETA, BINDING_BETA]
        options["extra_body"] = {"fallbacks": "default"}
    return options


def quick_options(model: str) -> dict[str, Any]:
    """For a small classifying call with a JSON answer (sorting mail, filing public-records mail): Haiku answers without thinking;
    a larger model can't turn it off, so it thinks as little as it can. Spread into messages.create()."""
    if model.startswith("claude-haiku-"):
        return {"thinking": {"type": "disabled"}, "output_config": {"effort": "low"}}
    return {"output_config": {"effort": "low"}}


def snapshot(agents: list[tuple[str, str]]) -> dict:
    """What About shows: each agent's models (and whether each is the default), the choices, and their prices.
    `agents` is [(id, name)] in the order to show them."""
    from .spend import price_table
    owner = owner_settings()
    rows = []
    for agent_id, name in agents:
        row: dict[str, Any] = {"id": agent_id, "name": name}
        for purpose in PURPOSES:
            row[purpose] = for_agent(agent_id, purpose)
            row[f"{purpose}_default"] = purpose not in owner.get(agent_id, {})
        rows.append(row)
    return {"type": "models", "agents": rows, "choices": choices(),
            "prices": {c["id"]: price_table(c["id"]) for c in choices()}}


def summary(agents: list[str]) -> str:
    """One line for the server log: "builder claude-opus-5-5 (background claude-haiku-5-5), ..."."""
    return ", ".join(f"{a} {for_agent(a)} (background {for_agent(a, 'background')})" for a in agents)
