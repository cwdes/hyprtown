"""The org manifest (docs/plans/genesis-harness.md §4.1): who is in Genesis' org, what each can do and how Genesis
reaches them, generated from what the server enforces so it can't drift from it.

One card per agent in the charter's org, in the shape of an A2A agent card (name, description, skills), with Agora's
own fields:

    {id, name, description (its role), home, model {chat, background, claude_code?}, reports_to,
     skills [{id, name, level}]       its grants, each at the level Charter.decide() gives it now
     tools [names]                    agent.tools_for(): exactly what it is offered when it talks with the owner
     reach {                          how the asker (Genesis) gets something from it:
        ask      {tool, reads [tool names], knows} | {refused}   a consult (consult.find, consult.tools, consult.knows)
        assign   {tools, engine, does, level, may, still} | {refused}   a job (jobs.engine_for, jobs.may_text,
                                                                         Charter.may_delegate, Charter.decide)
        board    bool                                             takes part on the board (say/post/claim: board_turns.NAMES)
        errands  [{id, purposes, from, to, carries}]              the active routes (errands.org(), read at runtime)
     }
     charts [what it may chart from]  charts.Sources.kinds(): only when make_chart is among its tools (DECISIONS 203)
     job_charts                       jobs.charts_in(): what its jobs' outcomes may chart, "" for none (DECISIONS 206)
     subagents                        a desk's: how many subagents each of its Claude Code runs may start (lab.subagents_for,
                                      0 for the Lab and a sensitive desk; DECISIONS 212, 215), so its jobs fan out
     web                              a desk's: whether its runs may search and read the web (lab.web_for, the
                                      rule lab_tasks.web_allowed holds them to; DECISIONS 214, 220)
     private: "" | why only counts and states leave its lane (consult.PRIVATE_LANES, jobs.private_work)}

Nothing here is written by hand: a capability, a tool or a route appears only when the code that enforces it says so,
and the test (tests/test_org_manifest.py) checks that every tool named is one the agent really gets. A card grants
nothing; each agent still acts only with its own grants, checked where each action happens.

text() renders it compactly for Genesis' cached system prompt (agent.capability_brief); tools/org_manifest.py prints
it, or the cards as JSON, for the owner.
"""
from __future__ import annotations

import re

from . import consult, errands, models
from .charts import Sources
from . import jobs as jobbing
from .charter import ALLOW_ONLY, CHANGE, RIGHT_HAND, ROOT, Charter, Contractor

LEVELS = {"act": "on its own", "ask": "asks the owner", "suggest": "suggests only"}
ASSIGN_LEVELS = {"act": "starts on its own and the owner is told", "ask": "waits for the owner's OK",
                 "suggest": "only a suggestion"}


def skills(charter: Charter, contractor: Contractor) -> list[dict]:
    """Its built grants, each at the level the charter decides now (a grant that can't be used is left out)."""
    found = []
    for capability_id in contractor.held:
        capability = charter.capabilities.get(capability_id) or {}
        if capability.get("status") != "active" or not charter.active(contractor, capability_id):
            continue
        if capability_id in ALLOW_ONLY and charter.active(contractor, capability_id) != "allow":
            continue  # asking before each use isn't built for these (agent.capability_brief says so)
        outcome = charter.decide(contractor, capability_id).outcome
        if outcome in LEVELS:
            found.append({"id": capability_id, "name": capability["label"], "level": outcome})
    return found


def home(contractor: Contractor) -> str:
    """Where it lives, by the place's name in the routes' file (errands.org()), else its place id."""
    places = {p.get("id"): p.get("name") for p in errands.org().get("places", []) if isinstance(p, dict)}
    place = errands.home_of(contractor.id) or contractor.home_place_id
    return str(places.get(place) or places.get(contractor.home_place_id) or contractor.home_place_id or "")


def model(contractor: Contractor, engine: str) -> dict:
    found = {"chat": models.for_agent(contractor.id, "chat"),
             "background": models.for_agent(contractor.id, "background")}
    if engine in jobbing.CLAUDE_CODE:
        found["claude_code"] = models.claude_code_model(contractor.id)
        # Whose account its tasks run on: the Lab's always on the owner's Claude Code (lab_tasks.py); the Mason's on
        # the engine the owner chose in About (claude_code.chosen(): "" is Claude Code when it's signed in, else the API).
        from . import claude_code
        found["tasks_on"] = "claude_code" if engine == "lab" else (claude_code.chosen() or "auto")
    return found


TASKS_ON = {"claude_code": "the owner's own Claude Code subscription (not billed per token to the API)",
            "auto": "the owner's own Claude Code subscription while it's signed in (not billed per token), else the "
                    "API (the owner picks in About, Builder's engine)",
            "api": "the API, billed per token (the owner chose it in About; Claude Code on their subscription is the "
                   "other choice)"}


def side_words(charter: Charter, side: str, asker: Contractor) -> str:
    """A route's end in words: "you" (the asker's department), a department's lead by name, or any lead."""
    if side in ("*lead", "*"):
        return "any lead" if side == "*lead" else "anyone"
    if side in (asker.id, errands.department_of(asker.id)):
        return "you"
    lead = next((d.get("lead") for d in errands.org().get("departments", [])
                 if isinstance(d, dict) and d.get("id") == side), side)
    found = charter.get(str(lead))
    return found.name if found else str(lead)


def routes(charter: Charter, asker: Contractor, contractor: Contractor) -> list[dict]:
    """The active routes (errands.route_for's rule: status "active") with this agent at one end."""
    found = []
    for route in errands.org().get("routes", []):
        if not isinstance(route, dict) or route.get("status") != "active":
            continue
        start, end = str(route.get("from", "")), str(route.get("to", ""))
        at_start, at_end = errands._side(start, contractor.id), errands._side(end, contractor.id)
        if not (at_start or at_end):
            continue
        if route.get("purposes") == ["unstick"] and contractor.id not in errands.UNSTICK_SOURCES:
            continue  # the server unsticks only these leads' runs (errands.UNSTICK_SOURCES)
        both_any = start.startswith("*") and end.startswith("*")
        found.append({"id": route.get("id", ""), "purposes": list(route.get("purposes") or []),
                      "from": "it" if at_start and not both_any else side_words(charter, start, asker),
                      "to": "it" if at_end and not at_start and not both_any else side_words(charter, end, asker),
                      "carries": list(route.get("carries") or [])})
    return found


def ask(charter: Charter, asker: Contractor, contractor: Contractor) -> dict:
    target, why = consult.find(charter, asker, contractor.id)
    if target is None:
        return {"refused": why}
    return {"tool": "ask_contractor", "reads": [tool["name"] for tool in consult.tools(target, charter)],
            "knows": consult.knows(target, charter)}


def assign(charter: Charter, asker: Contractor, contractor: Contractor, offered: set[str]) -> dict:
    engine, capability = jobbing.engine_for(charter, contractor)
    refused = "" if engine else capability
    refused = refused or charter.may_delegate(asker, contractor)
    tools = [name for name in ("delegate_job", "dispatch") if name in offered]
    if contractor.id == "builder" and "ask_builder" in offered and charter.active(contractor, CHANGE):
        tools.append("ask_builder")  # agent.BUILDER: the Mason's own task, as its request
    if refused or not tools:
        return {"refused": refused or f"{asker.name} has no tool to give it work."}
    outcome = charter.decide(contractor, capability).outcome if capability else "act"
    may, still = jobbing.may_text(engine, charter, contractor)
    return {"tools": tools, "engine": engine, "does": jobbing.engine_words(engine, contractor.id),
            "level": outcome, "may": may, "still": still}


def card(charter: Charter, asker: Contractor, contractor: Contractor, offered: set[str]) -> dict:
    from .agent import tools_for
    from .board_turns import NAMES as BOARD_TOOLS
    engine = jobbing.engine_for(charter, contractor)[0]
    found = {"id": contractor.id, "name": contractor.name, "description": contractor.role, "home": home(contractor),
             "model": model(contractor, engine), "reports_to": charter.reports_to(contractor.id) or "",
             "skills": skills(charter, contractor), "tools": [t["name"] for t in tools_for(contractor, charter)]}
    found["charts"] = Sources(charter).kinds(contractor) if "make_chart" in found["tools"] else []
    found["job_charts"] = jobbing.charts_in(engine, charter, contractor)
    if engine == "lab":  # a desk's runs may fan out (lab.subagents_for: the rule its runs are held to; DECISIONS 212)
        from .lab import other_desk, subagents_for, web_for
        found["subagents"] = subagents_for(other_desk(contractor))
        found["web"] = web_for(other_desk(contractor))  # lab_tasks.web_allowed, DECISIONS 214
    if contractor.id == asker.id:
        return found
    private = contractor.id in consult.PRIVATE_LANES or jobbing.private_work(contractor.id, engine)
    found["reach"] = {"ask": ask(charter, asker, contractor), "assign": assign(charter, asker, contractor, offered),
                      "board": any(t["name"] in BOARD_TOOLS for t in tools_for(contractor, charter)),
                      "errands": routes(charter, asker, contractor)}
    found["private"] = ("its work's words never leave it (they name real people): you get counts and states only."
                        if private else "")
    return found


def manifest(charter: Charter, asker_id: str = RIGHT_HAND) -> dict:
    """The asker's org: itself and everyone below it in the charter's org (its reports, theirs, …)."""
    from .agent import tools_for
    asker = charter.get(asker_id)
    if asker is None:
        return {"asker": asker_id, "agents": []}
    offered = {t["name"] for t in tools_for(asker, charter)}
    below = [c for c in charter.contractors.values() if c.id != asker.id and asker.id in charter.chain(c.id)]
    return {"asker": asker.id, "reports_to": charter.reports_to(asker.id) or ROOT,
            "agents": [card(charter, asker, c, offered) for c in [asker, *below]]}


# ---- the compact text, for Genesis' prompt and the owner ---------------------------------------------------------

def _owner(words: str) -> str:
    """A label written to the owner ("Reads your email") as the model reads it ("Reads the owner's email")."""
    return re.sub(r"\byou\b", "the owner", re.sub(r"\byour\b", "the owner's", words))


def _model_name(model_id: str) -> str:
    return next((c.get("label") for c in models.choices() if c.get("id") == model_id), model_id) or "?"


def text(charter: Charter, asker_id: str = RIGHT_HAND) -> str:
    """The manifest in a few lines per agent (about a thousand tokens for today's org)."""
    from .agent import tools_for
    found = manifest(charter, asker_id)
    if not found["agents"]:
        return ""
    asker = charter.get(asker_id)
    lines = ["Your org (generated from what the Hyprtown server enforces; authoritative). You reach the others only as "
             "listed: Ask = ask_contractor (an answer this turn, read-only, with the tools listed); Assign = a job "
             "with the owner's goal that runs to an outcome (delegate_job for one agent, dispatch for two to four in "
             "turn); Board = post an item for them or say to them on one (their answer comes back in its log); Walks "
             "= routes the server walks from records. A reporting line grants nothing. "
             "If nobody here can do what the owner asks, say so plainly; never file work that can't succeed. A "
             "job's proof is the server's record of its runs (checks, results, files changed), in its outcome and to "
             "the grader: ask for results, never 'show proof', raw check output or a proof script. Don't assign a "
             "job again that is still going or just ended."]
    from .workspace import WRITABLE
    server_barred = not any(path.startswith("sidecar") for path in WRITABLE)
    if server_barred and any(tool["name"] == "post" and "for" in tool["input_schema"]["properties"]
                             for tool in tools_for(asker, charter)):
        # Nobody's tasks may write the server (workspace.WRITABLE leaves out sidecar/): its changes are the owner's
        # Claude Code session's, asked for on the board (board.CLAUDE_CODE, DECISIONS 202).
        lines.append("Nobody in this org changes the Hyprtown server itself (its sidecar code; every agent's tasks are "
                     "barred from it, the Mason's included). When the owner asks for something that needs a server "
                     "change, tell them plainly that no agent can do it now and that it needs a Claude Code session, "
                     "and post it on the board with for=claude_code, the goal in their words. Don't give it to the "
                     "Mason.")
    for agent in found["agents"]:
        chat = _model_name(agent["model"]["chat"])
        coder = (f"; its tasks run in Claude Code ({agent['model']['claude_code']}) on "
                 f"{TASKS_ON.get(agent['model'].get('tasks_on'), 'Claude Code')}" if agent["model"].get("claude_code")
                 else "")
        if "reach" not in agent:
            lines.append(f"- You, {agent['name']} ({agent['id']}): {agent['description']}, at {agent['home']}, on "
                         f"{chat}; you report to the owner. Your own grants are listed above.")
            continue
        boss = "you" if agent["reports_to"] == found["asker"] else agent["reports_to"]
        lines.append(f"- {agent['name']} ({agent['id']}): {agent['description']}, at {agent['home']}, on {chat}"
                     f"{coder}; reports to {boss}.")
        can = "; ".join(_owner(s["name"]) + ("" if s["level"] == "act" else f" ({LEVELS[s['level']]})")
                        for s in agent["skills"])
        lines.append(f"  Can: {can or 'nothing beyond small talk'}.")
        reach = agent["reach"]
        if "refused" in reach["ask"]:
            lines.append("  Ask: no.")
        else:
            reads = ", ".join(reach["ask"]["reads"])
            lines.append(f"  Ask: from {reach['ask']['knows'].replace('the user', 'the owner')}"
                         + (f" (tools: {reads})." if reads else "; no read tools."))
        if "refused" in reach["assign"]:
            lines.append(f"  Assign: no ({reach['assign']['refused'].rstrip('.')}).")
        else:
            work = reach["assign"]
            does = work["does"]
            if work["engine"] == "look" and work["may"]:  # what the look does (jobs.may_text), not just "a look"
                does = "; ".join(line[0].lower() + line[1:] for line in work["may"] if not line.startswith("Look again"))
            does = _owner(does)
            lines.append(f"  Assign ({', '.join(work['tools'])}): {does}; "
                         f"{ASSIGN_LEVELS.get(work['level'], work['level'])}.")
        walks = "; ".join(f"{route['id']} ({'/'.join(route['purposes'])}, {route['from']} to {route['to']})"
                          for route in reach["errands"])
        extra = [part for part in ("board: yes" if reach["board"] else "", f"walks: {walks}" if walks else "") if part]
        if extra:
            joined = "; ".join(extra)
            lines.append("  " + joined[0].upper() + joined[1:] + ".")
        if agent["charts"]:
            lines.append("  Charts (make_chart, each value checked against its record): from "
                         + "; ".join(agent["charts"]) + (" (counts only outside its lane)." if agent["private"] else "."))
        if agent.get("subagents"):
            lines.append(f"  Fan-out: each of its Claude Code runs may start up to {agent['subagents']} subagents on "
                         "independent pieces in parallel, so give it one job for work with several pieces (sources, "
                         "layers, views), not one job per piece.")
        if agent.get("web"):
            lines.append("  Web research: its Claude Code runs may search the web and read pages (each in the run's log "
                         "and outcome) and keep throwaway notes in scratch/; its chat has no web tool.")
        if agent.get("job_charts"):
            lines.append(f"  Charts in its jobs' outcomes: {agent['job_charts']}.")
        if agent["private"]:
            lines.append(f"  Private lane: {agent['private']}")
    return "\n".join(lines)
