"""Standing triggers: an event starts an agent's own job without a card, and it tells the owner (Stage 1 of the jobs
plan: an agent's standing instructions work like a scheduled job, so a new records delivery starts its job by itself).

A trigger is a line of config, not a model's choice: data/triggers.json (and the owner's own in
AGORA_HOME/triggers.json, same shape) gives each agent its triggers, each an event and a job template:

    {"id": "foia_delivery", "event": "drop.delivery", "label": "When a records delivery reaches its drop box",
     "job": {"title": "Take in {case}", "goal": "Take in {case} and cross-check it …", "plan": [...],
             "deliverable": "...", "delivery": "{delivery}", "work": "analysis", "counts_only": true}}

Events, each noticed by server code from records:
- "drop.delivery": a new records delivery in the Lab's drop box (lab.deliveries(), looked at every TICK seconds). The
  deliveries already there when a trigger is first seen are its baseline, not fired for.
- "mail.match": a mail watch matched a new message (watches.py, Watches.on_hit), for the watch's own agent; never an
  auto-reply or an unrelated match.
- "job.finished": a job ended (Jobs.on_end), with `match` {agent?, state?}; never a job this trigger started itself.
- "daily": once a local day at `match.at` ("HH:MM").

It fires only when all of these hold, else it doesn't and the agent's page says why:
- the owner hasn't paused it (the agent's page; {"type": "triggers", "action": "pause"|"resume", "id"});
- the agent's grant for its job's work (jobs.engine_for) is at Do and tell me, so Charter.propose_job starts the job on
  its own and reports it; a job that only reads counts as that; never a capability that always asks;
- the agent has started fewer than per_day jobs from triggers today (3 by default).
Firing is Jobs.propose(..., trigger={id, ref}) with the template filled from the event's record (a case id, a delivery
id, an agency's name, a watch's title, a job id, the date: never anything read inside a file or a letter). While the
agent already has a job waiting or working, the event is queued and tried again when a job ends and on each tick.

Records: AGORA_HOME/triggers_state.json (paused, what each trigger has seen, the queue, the last fires).
server -> client  {"type": "triggers", "items": [{id, agent_id, event, label, does, paused, ready, why, today, per_day,
                   last: [{at, outcome, job_id, why}]}]}
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
import time
from datetime import date, datetime, timedelta, timezone
from typing import Awaitable, Callable

from .charter import ProposalError, capability_risk
from .store import REPO_ROOT, agora_home, write_json

log = logging.getLogger("agora")

DEFAULTS = REPO_ROOT / "data" / "triggers.json"
OWN = "triggers.json"  # in AGORA_HOME: the owner's own triggers
STATE = "triggers_state.json"
EVENTS = ("drop.delivery", "mail.match", "job.finished", "daily")
EVENT_WORDS = {"drop.delivery": "a new records delivery in its drop box",
               "mail.match": "mail one of its watches waits for", "job.finished": "a job finishing",
               "daily": "a time each day"}
PER_DAY = 3
TICK = 60.0
KEEP_LOG = 60
KEEP_SEEN = 300
QUEUE_DAYS = 2
ID = re.compile(r"^[a-z][a-z0-9_]{1,40}$")
VALUE = re.compile(r"[^\w .,:@'()/-]")


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _read(path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


# What a template says on the agent's page, before an event fills it.
GENERIC = {"case": "the case", "delivery": "the delivery", "agency": "the agency", "watch": "the watch",
           "job": "the job", "date": "today"}


def fill(value: object, values: dict[str, str]) -> object:
    """The template with {name} filled from the event's values (each cleaned and short); unknown names stay empty."""
    if isinstance(value, str):
        return re.sub(r"\{(\w+)\}", lambda m: values.get(m[1], ""), value)
    if isinstance(value, list):
        return [fill(item, values) for item in value]
    if isinstance(value, dict):
        return {key: fill(item, values) for key, item in value.items()}
    return value


def clean_value(value: object, limit: int = 80) -> str:
    return VALUE.sub("", " ".join(str(value or "").split()))[:limit]


class Triggers:
    """The agents' standing triggers: config, the events that fire them, and what each did."""

    def __init__(self, charter, jobs, broadcast: Callable[[dict], Awaitable[None]] | None = None, *,
                 deliveries: Callable[[], list[dict]] | None = None, clock: Callable[[], float] = time.time):
        self.charter = charter
        self.jobs = jobs
        self.broadcast_ = broadcast
        self.clock = clock
        if deliveries is None:
            from . import lab
            deliveries = lab.deliveries
        self.deliveries = deliveries
        self.path = agora_home() / STATE
        self.state = self._load()
        self.ticker: asyncio.Task | None = None
        self.per_day = PER_DAY  # definitions() reads it from the config
        # A delivery the Mailman is still carrying over (errands.py, DECISIONS 166) waits: his errand fires this trigger
        # when the Analyst takes it, so the job starts when the delivery arrives on foot, not before.
        self.carried: Callable[[str], bool] | None = None

    # ---- config and records ----------------------------------------------------------------------------------------

    def _load(self) -> dict:
        data = _read(self.path)
        for key, kind in (("paused", list), ("seen", dict), ("log", list), ("queue", list), ("daily", dict)):
            if not isinstance(data.get(key), kind):
                data[key] = kind()
        return data

    def save(self) -> None:
        self.state["log"] = self.state["log"][-KEEP_LOG:]
        for key, refs in self.state["seen"].items():
            self.state["seen"][key] = refs[-KEEP_SEEN:]
        try:
            write_json(self.path, self.state)
        except OSError:
            log.exception("saving the triggers failed")

    def definitions(self) -> list[dict]:
        """Every trigger: the defaults, then the owner's own (same id: the owner's wins), each checked."""
        found: dict[str, dict] = {}
        per_day = PER_DAY
        # Each project desk's own triggers (projects.py, DECISIONS 176), the entry's, for its agent; then the config files.
        from . import projects
        desks: dict = {"agents": {}}
        try:
            for desk in projects.entries().values():
                if desk["triggers"]:
                    desks["agents"][desk["agent"]["id"]] = [dict(item) for item in desk["triggers"]]
        except Exception:  # the registry unreadable: the config files' triggers still fire
            log.exception("reading the project desks' triggers failed")
        for source in (desks, _read(DEFAULTS), _read(agora_home() / OWN)):
            if isinstance(source.get("per_day"), int) and 0 <= source["per_day"] <= 20:
                per_day = source["per_day"]
            agents = source.get("agents") if isinstance(source.get("agents"), dict) else {}
            for agent_id, items in agents.items():
                for item in items if isinstance(items, list) else []:
                    if not isinstance(item, dict) or not ID.match(str(item.get("id", ""))) \
                            or item.get("event") not in EVENTS or not isinstance(item.get("job"), dict):
                        continue
                    key = f"{agent_id}/{item['id']}"
                    found[key] = {**item, "key": key, "agent_id": str(agent_id),
                                  "match": item.get("match") if isinstance(item.get("match"), dict) else {}}
        self.per_day = per_day
        return list(found.values())

    def record(self, trigger: dict, ref: str, outcome: str, why: str = "", job_id: str = "") -> None:
        self.state["log"].append({"trigger": trigger["key"], "agent_id": trigger["agent_id"], "ref": ref[:120],
                                  "at": now(), "outcome": outcome, "why": why[:240], "job_id": job_id})

    def started_today(self, agent_id: str) -> int:
        today = datetime.fromtimestamp(self.clock()).date()
        count = 0
        for entry in self.state["log"]:
            try:
                when = datetime.fromisoformat(entry["at"]).astimezone().date()
            except (KeyError, ValueError):
                continue
            count += entry.get("agent_id") == agent_id and entry.get("outcome") == "started" and when == today
        return count

    # ---- whether one may fire --------------------------------------------------------------------------------------

    def blocked(self, trigger: dict) -> str:
        """"" when this trigger may start its job now, else why not, in plain words."""
        from .jobs import engine_for
        if trigger["key"] in self.state["paused"]:
            return "You paused it."
        contractor = self.charter.get(trigger["agent_id"])
        if contractor is None:
            return "That agent isn't in the charter."
        engine, capability = engine_for(self.charter, contractor)
        if not engine:
            return capability
        if capability:
            spec = self.charter.capabilities.get(capability, {})
            if capability_risk(spec)[1]:
                return f"“{spec.get('label', capability)}” always asks you, so it never starts on its own."
            if self.charter.decide(contractor, capability).outcome != "act":
                return (f"It starts on its own only while “{spec.get('label', capability)}” is at Do and tell me "
                        "(the Permissions page).")
        self.definitions()
        if self.started_today(contractor.id) >= self.per_day:
            return f"{contractor.name} has started today's {self.per_day} jobs from triggers; more go on tomorrow."
        return ""

    # ---- firing ----------------------------------------------------------------------------------------------------

    def fire(self, trigger: dict, ref: str, values: dict[str, str]) -> str:
        """Start the trigger's job for this event, queue it while the agent has a job, or say why not. Returns the
        outcome: "started", "queued" or "skipped"."""
        from .jobs import JobError
        why = self.blocked(trigger)
        if why:
            self.record(trigger, ref, "skipped", why)
            return "skipped"
        values = {**{key: clean_value(value) for key, value in values.items()},
                  "date": datetime.fromtimestamp(self.clock()).date().isoformat()}
        args = fill(trigger["job"], values)
        contractor = self.charter.get(trigger["agent_id"])
        if self.busy(contractor.id):
            self.enqueue(trigger, ref, values)
            return "queued"
        try:
            approval = self.jobs.propose(contractor, args, trigger={"id": trigger["key"], "ref": ref[:120],
                                                                    "counts_only": bool(args.get("counts_only"))})
        except (JobError, ProposalError) as error:
            if "already" in str(error):  # a job (or its card) of the agent's came first: queued
                self.enqueue(trigger, ref, values)
                return "queued"
            self.record(trigger, ref, "skipped", str(error))
            return "skipped"
        job = self.jobs.of_approval(approval["id"])
        self.record(trigger, ref, "started", "", job["id"] if job else "")
        log.info("trigger %s started %s for %s", trigger["key"], job["id"] if job else "a job", ref)
        return "started"

    def enqueue(self, trigger: dict, ref: str, values: dict) -> None:
        if not any(q["trigger"] == trigger["key"] and q["ref"] == ref for q in self.state["queue"]):
            self.state["queue"].append({"trigger": trigger["key"], "ref": ref[:120], "values": values, "at": now()})
            self.record(trigger, ref, "queued", "waits for the job it's on now")

    def event(self, kind: str, ref: str, values: dict, *, agent_id: str = "", job: dict | None = None) -> list[str]:
        """An event happened: each trigger of this kind that matches fires (once per ref). Returns the outcomes."""
        outcomes = []
        for trigger in self.definitions():
            if trigger["event"] != kind or not self.matches(trigger, agent_id, job):
                continue
            seen = self.state["seen"].setdefault(trigger["key"], [])
            if ref in seen:
                continue
            seen.append(ref)
            outcomes.append(self.fire(trigger, ref, values))
        if outcomes:
            self.save()
            self._schedule(self.publish())
        return outcomes

    @staticmethod
    def matches(trigger: dict, agent_id: str, job: dict | None) -> bool:
        match = trigger["match"]
        if trigger["event"] == "mail.match":
            return agent_id == trigger["agent_id"]
        if trigger["event"] == "job.finished":
            if job is None or (job.get("trigger") or {}).get("id") == trigger["key"]:
                return False  # never on a job it started itself
            return ((not match.get("agent") or match["agent"] == job.get("agent_id"))
                    and (not match.get("state") or match["state"] == job.get("state")))
        return True

    # ---- event sources ---------------------------------------------------------------------------------------------

    def look_at_drops(self) -> None:
        """New deliveries in the Lab's drop box; the ones there when a trigger is first seen are its baseline."""
        triggers = [t for t in self.definitions() if t["event"] == "drop.delivery"]
        if not triggers:
            return
        try:
            found = [d for d in self.deliveries() if d.get("state") == "new" and d.get("id")
                     and not (self.carried is not None and self.carried(str(d["id"])))]
        except Exception:
            log.exception("looking at the drop box for triggers failed")
            return
        for trigger in triggers:
            if trigger["key"] not in self.state["seen"]:
                self.state["seen"][trigger["key"]] = [str(d["id"]) for d in found]  # the baseline
                self.save()
        for delivery in sorted(found, key=lambda d: str(d.get("handed_at") or "")):
            self.event("drop.delivery", str(delivery["id"]),
                       {"case": delivery.get("case_id", ""), "delivery": delivery["id"],
                        "agency": delivery.get("agency", "")})

    def mail_hit(self, watch: dict, uid: int) -> None:
        """Watches.on_hit: a mail watch matched (never an auto-reply or an unrelated match)."""
        self.event("mail.match", f"{watch.get('id')}:{uid}", {"watch": watch.get("title", "")},
                   agent_id=str(watch.get("agent_id", "")))

    def job_ended(self, job: dict) -> None:
        """Jobs.on_end: chaining on a job's end, and the queue gets its turn."""
        if job.get("state") not in ("stopped", "rejected"):
            self.event("job.finished", job["id"], {"job": job["id"]}, job=job)
        self._schedule(self.drain())

    def look_at_clock(self) -> None:
        local = datetime.fromtimestamp(self.clock())
        for trigger in self.definitions():
            at = str(trigger["match"].get("at", ""))
            if trigger["event"] != "daily" or not re.fullmatch(r"\d{2}:\d{2}", at):
                continue
            today = local.date().isoformat()
            if self.state["daily"].get(trigger["key"]) == today or local.strftime("%H:%M") < at:
                continue
            self.state["daily"][trigger["key"]] = today
            self.event("daily", today, {})
            self.save()

    def busy(self, agent_id: str) -> bool:
        """Whether the agent has as many jobs going as it may at once (Jobs.busy: concurrency.max_parallel)."""
        if hasattr(self.jobs, "busy"):
            return self.jobs.busy(agent_id)
        return any(j["agent_id"] == agent_id and j["state"] in ("proposed", "running", "waiting", "paused")
                   for j in self.jobs.items)

    async def drain(self) -> None:
        """The queue: each event waiting for its agent's job to end, tried again once it has; old ones dropped."""
        queue = self.state["queue"]
        if not queue:
            return
        by_key = {t["key"]: t for t in self.definitions()}
        cutoff = datetime.now(timezone.utc) - timedelta(days=QUEUE_DAYS)
        self.state["queue"] = []
        changed = False
        for item in queue:
            trigger = by_key.get(item.get("trigger", ""))
            try:
                old = datetime.fromisoformat(item["at"]) < cutoff
            except (KeyError, ValueError):
                old = True
            if trigger is None or old:
                changed = True
            elif self.busy(trigger["agent_id"]):
                self.state["queue"].append(item)
            else:
                changed = True
                self.fire(trigger, item["ref"], item.get("values") or {})
        if changed:
            self.save()
            await self.publish()

    async def tick(self) -> None:
        self.look_at_drops()
        self.look_at_clock()
        await self.drain()

    def start(self) -> None:
        if self.ticker is None:
            self.ticker = asyncio.get_running_loop().create_task(self._tick_forever())

    async def _tick_forever(self) -> None:
        while True:
            try:
                await self.tick()
            except Exception:
                log.exception("the triggers' tick failed")
            await asyncio.sleep(TICK)

    def _schedule(self, work) -> None:
        try:
            asyncio.get_running_loop().create_task(work)
        except RuntimeError:  # no loop (a synchronous test)
            work.close()

    # ---- the owner and the world ----------------------------------------------------------------------------------

    async def handle(self, message: dict) -> dict | None:
        key = str(message.get("id", ""))
        if message.get("action") not in ("pause", "resume") or key not in {t["key"] for t in self.definitions()}:
            return {"type": "error", "message": "No such trigger."}
        paused = [k for k in self.state["paused"] if k != key]
        if message["action"] == "pause":
            paused.append(key)
        self.state["paused"] = paused
        self.save()
        await self.publish()
        return None

    def snapshot(self) -> dict:
        items = []
        for trigger in self.definitions():
            job = trigger["job"]
            last = [{"at": e["at"], "outcome": e["outcome"], "job_id": e.get("job_id", ""), "why": e.get("why", "")}
                    for e in self.state["log"] if e.get("trigger") == trigger["key"]][-3:]
            why = self.blocked(trigger)
            items.append({"id": trigger["key"], "agent_id": trigger["agent_id"], "event": trigger["event"],
                          "label": str(trigger.get("label") or EVENT_WORDS[trigger["event"]])[:120],
                          "does": f"Starts a job on its own: “{fill(str(job.get('goal', '')), GENERIC)}”"[:240],
                          "paused": trigger["key"] in self.state["paused"], "ready": not why, "why": why,
                          "today": self.started_today(trigger["agent_id"]), "per_day": self.per_day,
                          "queued": sum(q.get("trigger") == trigger["key"] for q in self.state["queue"]),
                          "last": list(reversed(last))})
        return {"type": "triggers", "items": items}

    async def publish(self) -> None:
        if self.broadcast_ is None:
            return
        try:
            await self.broadcast_(self.snapshot())
        except Exception:
            log.exception("broadcasting the triggers failed")

    def context_lines(self, contractor) -> list[str]:
        mine = [t for t in self.definitions() if t["agent_id"] == contractor.id]
        if not mine:
            return []
        lines = []
        for trigger in mine:
            why = self.blocked(trigger)
            lines.append(f"- {trigger.get('label') or EVENT_WORDS[trigger['event']]}: a job starts on its own"
                         + (f" (not now: {why})" if why else ""))
        return ["Your standing triggers (the owner's config; the server starts these jobs, you don't):\n"
                + "\n".join(lines)]
