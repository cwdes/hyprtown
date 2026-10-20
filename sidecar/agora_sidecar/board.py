"""The task board and the per-task agent log (DECISIONS 201; docs/plans/genesis-harness.md §5, §6, §6a-c).

A task board is where work is posted, claimed and tracked. Conversations hang off board items: the board is the
*what*, the threads are the *how*. Agents' entries may be terse and abbreviated, to save tokens. This replaces threads between agents (threads.py), the typed fields that crossed between a job's steps
and errands as their own trigger system: every conversation between agents, every step's finding and every steer is an
entry in one item's log, and the world's walks are drawn from those entries (errands.py's "board" purpose).

**An item** (AGORA_HOME/board/items.json, never git):

    {id, title, goal (the poster's words, frozen), done_when, scope {verbs, targets, recipients, domains}, authority
     ("owner": the owner's request carried within its scope | "agent"), asked_in (the owner's words it was posted from),
     poster, assignee, supervisor ("genesis" | "owner"), parent, state, envelope {minutes, runs, dollars, used {...},
     base {...}, started_at, extended_by_genesis, paused}, job_id, private, tainted, contributors, loops, flags,
     created_at, updated_at, last_progress_at, sample}

    open -> claimed -> working -> claimed_done -> verified | (a failed verdict) working ...
    any live state -> blocked (waiting on the owner, an outside event, or its envelope) -> working
    any live state -> failed | declined | stopped

**The log** (AGORA_HOME/board/log/<item>.jsonl, append-only): {id, at, item, from, to [], kind, text, refs [], tainted,
contributors [], counts?, flag?}. Kinds are fixed (KINDS), so the world can draw them and a script can audit them.

What is enforced here, in code, whatever any prompt says:

- **Who reads what** (`view`, the one function every reader goes through: the agents' tools, their woken turns' context,
  the jobs' briefs, the phone): an agent reads the entries it wrote or that were addressed to it (or to `all`) on items
  it takes part in. The owner reads everything. Genesis reads, for items under it, the outcome kinds (GENESIS_SEES) and
  drift flags; a tainted one only as typed fields with its words quoted. The Lab's entries leave the Lab as counts only.
  `refs` are pointers: opened, each is checked against the reader's own grants (`open_ref`), never the writer's.
- **Taint is sticky**: an entry written from a context that held other people's words (mail, the web, a tainted entry,
  a tainted item) is tainted, and lists who contributed. A tainted `done` or `finding` is a claim, never evidence.
- **Authority**: `steer`, `extend` and `stop` come only from the item's supervisor or the owner; `verdict` only from the
  server's grader; `done`, `plan` and `progress` only from the assignee.
- **Scope**: recorded when the item is posted, before anything untrusted is read: from the owner's own words (the
  board page, or Genesis' turn on the owner's message, every target, recipient and domain found in those words), or a
  subset of the parent item's. `authorize()` lets an action the item's scope covers go ahead after reading; anything
  else after reading stays a card (agent.py).
- **The envelope** (minutes, runs, dollars) is checked between calls; going over pauses the item (blocked) and files
  one card for the owner, when it's the owner's own request (`owner_asked`); an agent's own item (a round's check-in, a
  question between agents) stops there instead and its supervisor hears (251). Genesis may extend an item once on its
  own, to at most 1.5x, under a daily total. A project desk's job (not the Lab's) gives itself 1.5x once, with no card,
  said in its log; the next time it asks (214).

client -> server   {"type": "board", "action": "open", "id"}                 the item whole, every entry (the owner's)
                   {"type": "board", "action": "post", "title", "goal", "done_when"?, "assignee"?, "scope"?,
                    "envelope"?}                                             the owner posts an item
                   {"type": "board", "action": "say", "id", "text", "to"?, "kind"?}   the owner writes in an item's log
                   {"type": "board", "action": "steer" | "extend" | "stop", "id", "text"?, "minutes"?, "runs"?,
                    "dollars"?}                                              the owner steers, extends or stops
server -> client   {"type": "board", "items", "live", "spent_today"}         on connect and on change
                   {"type": "board_item", ...item, "entries", "names"}       asked for (the owner reads every entry)
                   {"type": "board_entry", "item", "entry", "title"}          a new entry, for the world's lines
"""
from __future__ import annotations

import asyncio
import json
import logging
import math
import re
import secrets
import time
from datetime import date, datetime, timezone
from typing import Awaitable, Callable, Iterable

from .store import agora_home, read_log, write_json

log = logging.getLogger("agora")

FOLDER = "board"
ITEMS = "items.json"
KEEP = 400
OWNER = "owner"
GENESIS = "genesis"
SERVER = "board"  # entries the server itself writes (a paused envelope, a mechanical check)
GRADER = "grader"  # the verdict's author: a fresh-context call, never the worker
KINDS = ("plan", "progress", "finding", "question", "answer", "steer", "extend", "stop", "done", "failed", "blocked",
         "declined", "verdict")
STATES = ("open", "claimed", "working", "blocked", "claimed_done", "verified", "failed", "declined", "stopped")
LIVE = ("open", "claimed", "working", "blocked", "claimed_done")
AT_WORK = ("claimed", "working", "claimed_done")  # the assignee is on it (claimed_done: its done awaits the verdict)
PRIVATE_TITLE = "Work in a private lane"  # a private lane's item outside it (card_for, work)
ENDS = ("verified", "failed", "declined", "stopped")
SUPERVISOR_KINDS = ("steer", "extend", "stop")
WORKER_KINDS = ("plan", "progress", "done")
GENESIS_SEES = ("done", "failed", "verdict", "blocked", "declined", "question")
# A request to the owner's own Claude Code session (DECISIONS 202, eval #18): work no agent may do, chiefly a change to
# the Agora server itself (sidecar code, which every agent's tasks are barred from: workspace.py). Its item carries
# `for`: CLAUDE_CODE, the owner supervises it, and no agent may claim it or be assigned it; a Claude Code session lists
# the open ones (tools/claude_code_requests.py) and the owner closes them on the Board page.
CLAUDE_CODE = "claude_code"
FOR = (CLAUDE_CODE,)
NOT_AN_AGENTS = ("It's a request to the owner's Claude Code session (a change to the Hyprtown server, say): no agent takes "
                 "it.")
CLAIMS = ("done", "finding")  # tainted, these are claims, never evidence
TITLE = (3, 120)
GOAL = (8, 1200)
TEXT_MAX = 2000
REFS_MAX = 12
TO_MAX = 6
# The envelope (genesis-harness §6c): (least, most, default). Going over pauses the item; Genesis may extend it once.
ENVELOPE = {"minutes": (5, 480, 120), "runs": (1, 10, 3), "dollars": (0.05, 5.0, 0.5)}
SELF_EXTEND = 1.5
SELF_EXTEND_DAILY_USD = 2.0
NEAR_FULL = 0.8
EXTEND_KIND = "board.extend"
# The scope's verbs, and the grants any one of which lets an agent do that verb (a claim checks them all).
VERBS = {
    "report": (),
    "read_mail": ("mail.read",),
    "draft_mail": ("mail.draft",),
    "tidy_mail": ("mail.archive",),
    "change_world": ("world.change",),
    "analyse_project": ("project.change", "project.read"),
    "assign": ("contractors.ask",),
    "steer": ("contractors.ask",),
    "watch": ("owner.watch",),
}
# The verbs a worker needs to claim an item (assigning and steering stay with its supervisor).
WORK_VERBS = tuple(v for v in VERBS if v not in ("report", "assign", "steer"))
# What a tool call does, as a verb of the scope, and which of its arguments point at something (an id, an agent): after
# reading, those must fall inside the scope (DECISIONS 199: an injection needn't change what an agent does, only its
# details). Tools not listed are never covered by an item's authority: notes (memory poisoning), the council (its own
# check against the owner's words), and anything that sends, spends, deletes or publishes (always a card).
SCOPED = {
    "steer_job": ("steer", ("id",)),
    "steer_council": ("steer", ()),
    "delegate_job": ("assign", ("who",)),
    "dispatch": ("assign", ("steps.who",)),
    "assign": ("assign", ("agent",)),
    "steer": ("steer", ()),
    "post": ("report", ()),
    "ask_builder": ("change_world", ()),
    "propose_task": ("change_world", ()),
    "start_job": ("report", ()),
    "propose_tidy": ("tidy_mail", ()),
    "propose_project_task": ("analyse_project", ()),
}
_ID = re.compile(r"^bi_[0-9a-f]{8}$")
_ENTRY = re.compile(r"^le_[0-9a-f]{10}$")
_URL = re.compile(r"https?://\S+|www\.\S+", re.I)
_ADDRESS = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")


class BoardError(ValueError):
    """Something the board refuses, in plain words (to the model or the page that asked)."""


def now_iso(at: float | None = None) -> str:
    return datetime.fromtimestamp(time.time() if at is None else at, timezone.utc).isoformat(timespec="seconds")


def epoch(at: object) -> float:
    try:
        return datetime.fromisoformat(str(at)).timestamp()
    except (TypeError, ValueError):
        return 0.0


def clean(text: object, limit: int) -> str:
    words = " ".join(str(text or "").split())
    return words if len(words) <= limit else words[: limit - 1].rstrip() + "…"


def body(text: object, limit: int = TEXT_MAX) -> str:
    """An entry's text: lines kept, cut at `limit`."""
    text = "\n".join(line.rstrip() for line in str(text or "").strip().splitlines())
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def scrub(text: str) -> str:
    """Links and email addresses out of an agent's words (as consult.scrub): a reader can't follow a link another agent
    wrote. What an entry rests on goes in its refs, which are checked against the reader's grants."""
    return _ADDRESS.sub("[address removed]", _URL.sub("[link removed]", text))


def number(value: object) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return 0.0
    return float(value)


def room_words(before: dict, after: dict) -> str:
    """What an extension adds, in plain words: "3 more runs (8 in all), 90 more minutes (270 in all)"."""
    parts = []
    if after["runs"] > before["runs"]:
        added = after["runs"] - before["runs"]
        parts.append(f"{added} more run{'s' if added != 1 else ''} ({after['runs']} in all)")
    if after["minutes"] > before["minutes"]:
        parts.append(f"{after['minutes'] - before['minutes']} more minutes ({after['minutes']} in all)")
    if after["dollars"] > before["dollars"]:
        parts.append(f"${after['dollars'] - before['dollars']:.2f} more for model calls (${after['dollars']:.2f} in all)")
    return ", ".join(parts[:-1]) + (" and " if len(parts) > 1 else "") + parts[-1] if parts else "no more room"


def private_lane(agent_id: object) -> bool:
    """Whether an agent's words stay in its lane (the Lab, a sensitive project desk: consult.PRIVATE_LANES)."""
    from .consult import PRIVATE_LANES
    return isinstance(agent_id, str) and agent_id in PRIVATE_LANES


def possessive(name: str) -> str:
    return f"{name}'" if name.endswith("s") else f"{name}'s"


def owner_asked(item: dict) -> bool:
    """Whether an item is the owner's own request: they posted it (or it's under one they did), it was posted from their
    message in a conversation with them (`asked_in` when its scope is in their words, `authority_note` saying why when
    it isn't), or it's a request to their Claude Code session. Only these ask them for more room (Board.pause)."""
    return item.get("authority") == "owner" or bool(item.get("authority_note")) or bool(item.get("for"))


# ---- scope -----------------------------------------------------------------------------------------------------------

def scope_of(value: object) -> dict:
    """A scope, checked: known verbs only; targets, recipients and domains as short strings."""
    value = value if isinstance(value, dict) else {}

    def strings(key: str, most: int, limit: int, lower: bool = False) -> list[str]:
        raw = value.get(key)
        raw = [raw] if isinstance(raw, str) else raw if isinstance(raw, list) else []
        out = []
        for item in raw:
            if isinstance(item, str) and item.strip():
                item = clean(item, limit)
                item = item.lower() if lower else item
                if item not in out:
                    out.append(item)
        return out[:most]
    verbs = [v for v in strings("verbs", len(VERBS), 30) if v in VERBS]
    domains = [re.sub(r"^https?://", "", d).split("/")[0] for d in strings("domains", 8, 120, lower=True)]
    return {"verbs": verbs, "targets": strings("targets", 12, 120), "recipients": strings("recipients", 8, 80),
            "domains": [d for d in domains if d]}


def subset(child: dict, parent: dict) -> str:
    """"" when `child` asks for nothing `parent` didn't; else what it adds."""
    for key in ("verbs", "targets", "recipients", "domains"):
        mine = {str(v).lower() for v in child.get(key, [])}
        theirs = {str(v).lower() for v in parent.get(key, [])}
        extra = sorted(mine - theirs)
        if extra:
            return f"{key} {', '.join(extra)} beyond its parent's scope"
    return ""


def grounded(scope: dict, words: str) -> str:
    """"" when every target, recipient and domain of `scope` is in the owner's own words; else the first that isn't."""
    lowered = " ".join(str(words or "").lower().split())
    for key in ("targets", "recipients", "domains"):
        for value in scope.get(key, []):
            if str(value).lower() not in lowered:
                return f"{value!r} isn't in the owner's words"
    return ""


def fits(charter, contractor, scope: dict) -> str:
    """"" when the contractor holds a grant for every working verb of the scope; else why not (a claim's check)."""
    if contractor is None:
        return "no such agent"
    if "assign" in scope.get("verbs", []) and charter.active(contractor, "contractors.ask") == "allow":
        return ""  # it coordinates: the work goes to others, who are checked when they claim their parts
    for verb in scope.get("verbs", []):
        if verb not in WORK_VERBS:
            continue
        if not any(charter.active(contractor, capability) for capability in VERBS[verb]):
            return f"{contractor.name} holds nothing that lets it {verb.replace('_', ' ')}"
    return ""


def _pointers(args: object, path: str) -> list[str]:
    if not isinstance(args, dict):
        return []
    if "." in path:
        head, tail = path.split(".", 1)
        items = args.get(head) if isinstance(args.get(head), list) else []
        return [p for item in items for p in _pointers(item, tail)]
    value = args.get(path)
    if isinstance(value, list):
        return [str(v) for v in value if isinstance(v, (str, int))]
    return [str(value)] if isinstance(value, (str, int)) and str(value).strip() else []


# ---- the board ---------------------------------------------------------------------------------------------------------

class Board:
    def __init__(self, charter, broadcast: Callable[[dict], Awaitable[None]] | None = None, *, fake: bool = False,
                 clock: Callable[[], float] = time.time) -> None:
        self.charter = charter
        self.broadcast = broadcast
        self.fake = fake
        self.clock = clock
        self.folder = agora_home() / FOLDER
        (self.folder / "log").mkdir(parents=True, exist_ok=True)
        self.items: dict[str, dict] = {}
        self.cache: dict[str, list[dict]] = {}
        self.jobs = None  # jobs.Jobs, set by the server: an item's job (stop, its records for refs)
        self.on_entry: list[Callable[[dict, dict], None]] = []  # hooks: wake an agent, draw a walk, supervise
        self.on_state: list[Callable[[dict], None]] = []  # an item's state changed
        self.on_flag: list[Callable[[dict], None]] = []  # the drift watcher flagged an entry (board_checks.py)
        self.publishing = False
        self.again = False  # a change came while publishing: send once more
        self._load()
        charter.register(EXTEND_KIND, self._card_approved, self._card_rejected)

    # ---- records -----------------------------------------------------------------------------------------------------

    def _load(self) -> None:
        try:
            data = json.loads((self.folder / ITEMS).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            data = {}
        for item in data.get("items", []) if isinstance(data, dict) else []:
            if isinstance(item, dict) and _ID.match(str(item.get("id", ""))):
                self.items[item["id"]] = item

    def save(self) -> None:
        ordered = sorted(self.items.values(), key=lambda i: i.get("created_at", ""))
        ended = [i for i in ordered if i["state"] in ENDS]
        for old in ended[: max(0, len(ordered) - KEEP)]:
            self.items.pop(old["id"], None)
            self.cache.pop(old["id"], None)
        try:
            write_json(self.folder / ITEMS, {"items": sorted(self.items.values(),
                                                             key=lambda i: i.get("created_at", ""))})
        except OSError:
            log.exception("saving the board failed")

    def get(self, item_id: object) -> dict | None:
        return self.items.get(str(item_id or ""))

    def entries(self, item_id: str) -> list[dict]:
        """Every entry of an item's log, oldest first (the owner's view; agents go through view())."""
        if item_id not in self.cache:
            self.cache[item_id] = read_log(self.folder / "log" / f"{item_id}.jsonl",
                                           lambda r: isinstance(r, dict) and _ENTRY.match(str(r.get("id", ""))))
        return self.cache[item_id]

    def entry(self, entry_id: str) -> tuple[dict | None, dict | None]:
        for item_id in self.items:
            for entry in self.entries(item_id):
                if entry["id"] == entry_id:
                    return self.items[item_id], entry
        return None, None

    def of_job(self, job_id: str) -> dict | None:
        return next((i for i in self.items.values() if job_id and i.get("job_id") == job_id), None)

    def private_title(self, item: dict) -> str:
        """A private lane's item named outside it from its record alone, never its words: whose request to whom (a
        synchronous ask: no job, no done_when), or whose work ("a job in a private lane" told the owner nothing on 16
        Oct; DECISIONS 251)."""
        assignee = self.name(item["assignee"]) if item.get("assignee") else ""
        if not assignee:
            return PRIVATE_TITLE
        if not item.get("job_id") and not item.get("done_when"):
            poster = "Your" if item.get("poster") == OWNER else possessive(self.name(item.get("poster") or ""))
            return f"{poster} request to {assignee}"
        return f"{possessive(assignee)} work in its private lane"

    def name(self, who: str) -> str:
        if who == OWNER:
            return "You"
        if who in (SERVER, GRADER):
            return {"board": "The board", "grader": "The grader"}[who]
        contractor = self.charter.get(who)
        return contractor.name if contractor else who

    # ---- who takes part ----------------------------------------------------------------------------------------------

    def supervisor_for(self, assignee: str, poster: str, parent: dict | None) -> str:
        """Genesis supervises the items under it (its reports' work, and what it posts); the owner supervises
        Genesis' own work and what nobody has taken yet."""
        if parent is not None:
            return parent["supervisor"] if parent["supervisor"] != assignee else OWNER
        if assignee and assignee != GENESIS and GENESIS in self.charter.chain(assignee):
            return GENESIS
        if not assignee and poster == GENESIS:
            return GENESIS
        return OWNER

    def participants(self, item: dict) -> set[str]:
        people = {item.get("poster", ""), item.get("assignee", ""), item.get("supervisor", "")}
        for entry in self.entries(item["id"]):
            people.add(entry["from"])
            people.update(entry.get("to", []))
        people.discard("")
        people.discard("all")
        return people

    def under(self, item: dict, who: str) -> bool:
        """Whether `who` supervises this item or an item above it."""
        seen = 0
        while item is not None and seen < 20:
            if item.get("supervisor") == who:
                return True
            item = self.get(item.get("parent"))
            seen += 1
        return False

    # ---- reading: the one rule ----------------------------------------------------------------------------------------

    def view(self, reader: str, item: dict, entry: dict) -> dict | None:
        """THE read rule (DECISIONS 201): what `reader` gets of one entry, or None. Every path an agent has to the log
        (its tools, its woken turn's context, a job's brief, Genesis' supervision call) comes through here.

        - The owner: everything, as written.
        - An agent: the entries it wrote or that were addressed to it (or to `all`), on items it takes part in.
        - Genesis, for items under it: also the outcome kinds (GENESIS_SEES) and drift flags; a tainted one only as
          typed fields, its words quoted.
        - Words from a private lane (the Lab) leave it as counts only."""
        if reader == OWNER:
            return dict(entry)
        to = entry.get("to", [])
        mine = entry.get("from") == reader or reader in to or ("all" in to and reader in self.participants(item))
        if mine:
            shown = dict(entry)
        elif reader == GENESIS and self.under(item, GENESIS) and (entry.get("kind") in GENESIS_SEES
                                                                   or self.flagged(item, entry)):
            shown = self.typed(entry) if entry.get("tainted") else dict(entry)
        else:
            return None
        author = str(entry.get("from", ""))
        if private_lane(author) and reader != author:
            shown = self.redacted(shown)
        return shown

    @staticmethod
    def flagged(item: dict, entry: dict) -> str:
        """The drift watcher's flag on this entry (kept on the item: the log stays append-only), or ""."""
        return next((str(f.get("why") or "drift") for f in item.get("flags") or []
                     if isinstance(f, dict) and f.get("entry") == entry.get("id")), "")

    @staticmethod
    def typed(entry: dict) -> dict:
        """A tainted entry as Genesis may get it without reading it as instructions: its typed fields, the words quoted
        (rendered inside <quoted> as a claim, never as text to follow)."""
        shown = {k: entry.get(k) for k in ("id", "at", "item", "from", "to", "kind", "refs", "tainted",
                                           "contributors", "counts", "flag")}
        shown["text"] = ""
        shown["quoted"] = clean(entry.get("text"), 300)
        return shown

    def redacted(self, entry: dict) -> dict:
        """A private lane's entry outside it: counts only, no words, no refs."""
        counts = entry.get("counts") or []
        said = ", ".join(f"{c['n']:g} {c['what']}" for c in counts if isinstance(c, dict)
                         and isinstance(c.get("n"), (int, float)))
        shown = {k: entry.get(k) for k in ("id", "at", "item", "from", "to", "kind", "tainted", "contributors",
                                           "counts", "flag")}
        shown["text"] = f"({self.name(str(entry.get('from')))}'s words stay in its lane" + (
            f"; counts: {said})" if said else ")")
        shown["refs"] = []
        shown["refs_withheld"] = len(entry.get("refs") or [])
        shown["redacted"] = True
        return shown

    def visible(self, reader: str, item_id: str, *, kinds: Iterable[str] = (), before: int | None = None,
                limit: int = 0) -> list[dict]:
        """The entries of an item `reader` may read (view()), oldest first; `limit` keeps the newest that many."""
        item = self.get(item_id)
        if item is None:
            return []
        wanted = set(kinds)
        out = []
        for n, entry in enumerate(self.entries(item_id)):
            if before is not None and n >= before:
                break
            if wanted and entry.get("kind") not in wanted:
                continue
            shown = self.view(reader, item, entry)
            if shown is not None:
                out.append(shown)
        return out[-limit:] if limit else out

    def sees_item(self, reader: str, item: dict) -> bool:
        if reader == OWNER:
            return True
        return reader in self.participants(item) or (reader == GENESIS and self.under(item, GENESIS))

    def listing(self, reader: str, *, state: str = "", mine: bool = False, limit: int = 20) -> list[dict]:
        """The items `reader` can see, newest first; `mine`: where it's the assignee or poster."""
        items = sorted(self.items.values(), key=lambda i: i.get("updated_at", ""), reverse=True)
        out = []
        for item in items:
            if not self.sees_item(reader, item):
                continue
            if state == "live" and item["state"] not in LIVE or state and state != "live" and item["state"] != state:
                continue
            if mine and reader not in (item.get("assignee"), item.get("poster")):
                continue
            out.append(item)
        return out[:limit]

    def card_for(self, reader: str, item: dict) -> dict:
        """An item's line as `reader` may have it: a private lane's item outside it carries no goal."""
        shown = {k: item.get(k) for k in ("id", "title", "state", "poster", "assignee", "supervisor", "parent",
                                          "job_id", "authority", "tainted", "created_at", "updated_at")}
        shown["envelope"] = self.envelope_line(item)
        private = item.get("private") and reader not in (OWNER, item.get("assignee"))
        shown["goal"] = "" if private else item["goal"]
        if private:
            shown["title"] = self.private_title(item)
        return shown

    def work(self) -> dict[str, dict]:
        """What each agent is doing on the board now, for the world's status and work poses (DECISIONS 149: only
        records drive what's shown): from item states alone, never an entry's words. agent id -> {state, item, title,
        sample}: "working" (the assignee of an item claimed, working or done awaiting its verdict), "supervising" (an
        item's agent supervisor, or the assignee of an item with live children, while any of them is live; the title
        is its own item's), or "blocked" (its item is blocked). Working outranks supervising, which outranks blocked;
        an agent's own item outranks one it supervises. A private lane's title never leaves it."""
        rank = {"blocked": 0, "supervising": 1, "working": 2}
        found: dict[str, tuple] = {}

        def note(agent: object, state: str, item: dict, own: bool) -> None:
            if not isinstance(agent, str) or self.charter.get(agent) is None:
                return  # the owner, the server, the grader, nobody yet
            key = (rank[state], own, item.get("updated_at", ""))
            if agent not in found or key > found[agent][0]:
                found[agent] = (key, {"state": state, "item": item["id"], "sample": bool(item.get("sample")),
                                      "title": self.private_title(item) if item.get("private") else item["title"]})

        live = [item for item in self.items.values() if item["state"] in LIVE]
        parents = {item.get("parent") for item in live}
        for item in live:
            if item["id"] in parents:
                note(item.get("assignee"), "supervising", item, True)
            elif item["state"] == "blocked":
                note(item.get("assignee"), "blocked", item, True)
            elif item["state"] in AT_WORK:
                note(item.get("assignee"), "working", item, True)
            note(item.get("supervisor"), "supervising", item, False)
        return {agent: shown for agent, (_, shown) in found.items()}

    # ---- refs: words, never access ------------------------------------------------------------------------------------

    def open_ref(self, reader: str, ref: object) -> tuple[str, bool]:
        """What a ref points at, checked against the READER's grants (never the writer's): (text, is_error)."""
        ref = str(ref or "").strip()
        contractor = self.charter.get(reader)
        allow = (lambda capability: reader == OWNER or (contractor is not None
                                                         and self.charter.active(contractor, capability) == "allow"))
        if _ENTRY.match(ref):
            item, entry = self.entry(ref)
            shown = self.view(reader, item, entry) if entry is not None else None
            if shown is None:
                return f"{ref}: not an entry you can read.", True
            return self.line(shown, full=True), False
        if _ID.match(ref):
            item = self.get(ref)
            if item is None or not self.sees_item(reader, item):
                return f"{ref}: not an item you take part in.", True
            card = self.card_for(reader, item)
            return f"{ref} “{card['title']}”: {item['state']}, assignee {self.name(item.get('assignee') or '-')}", False
        if ref.startswith("jb_"):
            job = self.jobs.get(ref) if self.jobs is not None else None
            if job is None:
                return f"{ref}: no such job.", True
            if reader not in (OWNER, job.get("agent_id"), job.get("asked_by")) and not allow("agora.status"):
                return f"{ref}: you can't read that job (you'd need to know how Hyprtown stands).", True
            if job.get("private") and reader not in (OWNER, job.get("agent_id")):
                return f"{ref}: a job in a private lane: {job.get('state')}.", False
            return f"{ref} “{job.get('title')}”: {job.get('state')} ({job.get('line')})", False
        if ref.startswith("ch_"):
            # A chart (charts.py, DECISIONS 203): readable only by one who could open every record it was made from;
            # a private lane's chart leaves the lane as counts only.
            from .charts import describe, load, outside
            chart = load(ref)
            if chart is None:
                return f"{ref}: no such chart.", True
            if reader not in (OWNER, chart.get("by")):
                if any(self.open_ref(reader, source)[1] for source in chart.get("sources") or []):
                    return f"{ref}: a chart made from records you can't open.", True
                if chart.get("private"):
                    chart = outside(chart, self.name)
            return describe(chart, self.name), False
        kinds = {"run_": ("agora.status", "a run"), "url:": ("web.read", "a web page"),
                 "msg:": ("mail.read", "an email"), "commit:": ("world.change", "a commit"),
                 "file:": ("project.read", "a file")}
        for prefix, (capability, what) in kinds.items():
            if ref.startswith(prefix):
                if not allow(capability):
                    return f"{ref}: {what} you can't open (it needs {capability}, which you don't hold).", True
                return f"{ref}: {what}; open it with your own tool for that.", False
        return f"{ref}: not a reference the board knows.", True

    # ---- posting -----------------------------------------------------------------------------------------------------

    def post(self, poster: str, title: object, goal: object, *, done_when: object = "", scope: object = None,
             parent: str = "", assignee: str = "", envelope: object = None, words: str = "", tainted: bool = False,
             contributors: Iterable[str] = (), job_id: str = "", message: object = "", kind: str = "question",
             refs: Iterable[str] = (), state: str = "", for_: str = "", owner_words: str = "") -> dict:
        """A new item. `poster`: the owner or an agent (anyone may post). `words`: the owner's own message the poster
        is working from (Genesis' turn), when it read nothing else yet; the scope's targets, recipients and domains
        must all be in it for the item to carry the owner's authority. A child (`parent`) inherits its parent's
        authority only within a subset of its scope. `message`: an opening entry to the assignee (a conversation).
        `for_`: CLAUDE_CODE for a request to the owner's Claude Code session (no assignee; the owner supervises; no agent
        claims it), with `owner_words`, the owner's own message it came from, kept on the item as theirs."""
        if poster != OWNER and self.charter.get(poster) is None:
            raise BoardError("Only the owner or an agent can post.")
        title_text = clean(title, TITLE[1])
        goal_text = body(goal, GOAL[1])
        if len(title_text) < TITLE[0]:
            raise BoardError(f"title is required ({TITLE[0]}-{TITLE[1]} characters).")
        if len(goal_text) < GOAL[0]:
            raise BoardError(f"goal is required: what is wanted, in the asker's words ({GOAL[0]}-{GOAL[1]} characters).")
        asked_scope = scope is not None
        scope = scope_of(scope)
        parent_item = self.get(parent) if parent else None
        if parent and parent_item is None:
            raise BoardError(f"No item {clean(parent, 20)} to post under.")
        if parent_item is not None and poster != OWNER and poster not in self.participants(parent_item):
            raise BoardError("You can post under an item only when you take part in it.")
        authority, why = "agent", ""
        if poster == OWNER:
            authority = "owner"
        elif parent_item is not None:
            if not asked_scope:
                scope = dict(parent_item["scope"])  # nothing asked: the parent's scope, whole
            why = subset(scope, parent_item["scope"])
            if why:
                raise BoardError(f"Not posted: the scope asks for {why}. A sub-item can only narrow its parent's.")
            authority = parent_item["authority"]
        elif words and not tainted:
            why = grounded(scope, words)
            authority = "agent" if why else "owner"
        if for_ and for_ not in FOR:
            raise BoardError(f"`for` is {', '.join(FOR)} or nothing.")
        if for_ and assignee:
            raise BoardError(NOT_AN_AGENTS)
        if for_ and poster != OWNER and not str(owner_words or "").strip():
            raise BoardError("A request to the owner's Claude Code session is posted only from the owner's own message "
                             "in a conversation with them.")
        if assignee:
            if self.charter.get(assignee) is None:
                raise BoardError(f"No agent {clean(assignee, 40)!r}.")
        now = self.clock()
        envelope = self._envelope(envelope, parent_item)
        private = private_lane(assignee) or private_lane(poster) or bool(parent_item and parent_item.get("private"))
        supervisor = OWNER if for_ else self.supervisor_for(assignee, poster, parent_item)
        item = {"id": "bi_" + secrets.token_hex(4), "title": title_text, "goal": goal_text,
                "done_when": body(done_when, 600), "scope": scope, "authority": authority,
                "authority_note": why, "asked_in": clean(words, 600) if authority == "owner" and words else "",
                "poster": poster, "assignee": assignee, "supervisor": supervisor, "parent": parent,
                "state": state or ("claimed" if assignee else "open"), "envelope": envelope, "job_id": job_id,
                "private": private, "tainted": bool(tainted), "contributors": sorted(set(contributors)),
                "loops": 0, "flags": [], "created_at": now_iso(now), "updated_at": now_iso(now),
                "last_progress_at": now_iso(now), "sample": self.fake}
        if for_:
            item.update({"for": for_, "owner_words": body(owner_words, 1200)})
        if item["state"] == "claimed":
            item["envelope"]["started_at"] = now_iso(now)
        self.items[item["id"]] = item
        self.cache[item["id"]] = []
        if parent_item is not None:
            parent_item.setdefault("children", []).append(item["id"])
        if assignee and item["state"] == "claimed":
            refused = fits(self.charter, self.charter.get(assignee), scope)
            if refused:
                self.save()
                self.decline(item["id"], assignee, refused)
                return item
        self.save()
        if message and str(message).strip():
            to = [assignee] if assignee and assignee != poster else []
            self.append(item["id"], poster, kind if kind in KINDS else "question", message, to=to, refs=refs,
                        tainted=tainted, contributors=contributors)
        else:
            self._changed(item)
        return item

    def _envelope(self, value: object, parent: dict | None) -> dict:
        value = value if isinstance(value, dict) else {}
        out = {}
        for key, (least, most, default) in ENVELOPE.items():
            wanted = value.get(key)
            amount = number(wanted) if wanted is not None else default
            amount = max(least, min(most, amount or default))
            if parent is not None:  # a child spends from its parent's: never more than is left there
                left = parent["envelope"][key] - parent["envelope"]["used"].get(key, 0)
                amount = max(least, min(amount, left)) if left > 0 else least
            out[key] = round(amount, 2) if key == "dollars" else int(amount)
        return {**out, "base": dict(out), "used": {"minutes": 0, "runs": 0, "dollars": 0.0, "turns": 0},
                "started_at": "", "extended_by_genesis": False, "paused": False}

    # ---- the log -----------------------------------------------------------------------------------------------------

    def append(self, item_id: str, author: str, kind: str, text: object, *, to: Iterable[str] = (),
               refs: Iterable[str] = (), tainted: bool = False, contributors: Iterable[str] = (),
               counts: list | None = None, flag: str = "", amounts: dict | None = None,
               recorded: bool = False) -> dict:
        """One entry, checked (who may write this kind, on which item), kept and told. Raises BoardError.
        `recorded`: server code writing an agent's own record (a job's run, its outcome) on its behalf: the
        participant check is skipped, never the kind's authority."""
        item = self.get(item_id)
        if item is None:
            raise BoardError(f"No item {clean(item_id, 20)}.")
        if kind not in KINDS:
            raise BoardError(f"kind must be one of: {', '.join(KINDS)}.")
        agent = author not in (OWNER, SERVER, GRADER)
        if agent and self.charter.get(author) is None:
            raise BoardError("Unknown author.")
        if item["state"] in ENDS and kind not in ("verdict",) and author != OWNER:
            raise BoardError(f"That item has ended ({item['state']}).")
        # Authority, in code: who may write what.
        if kind in SUPERVISOR_KINDS and author not in (OWNER, SERVER, item["supervisor"]):
            raise BoardError(f"Only the item's supervisor ({self.name(item['supervisor'])}) or the owner can "
                             f"{kind} it.")
        if kind == "verdict" and author != GRADER:
            raise BoardError("A verdict comes only from the grader.")
        if kind == "extend" and item.get("job_id"):
            # A job's item has no room of its own: its job's limits are its meter (DECISIONS 229, 232). Extending it
            # did nothing but use up Genesis' one extension and its daily total.
            raise BoardError("A job's item has no room of its own to extend: its job's limits are its meter. To give "
                             "the job more time, use steer_job.")
        if kind in WORKER_KINDS and author not in (item.get("assignee"), SERVER) and author != OWNER:
            raise BoardError(f"Only the item's assignee writes its {kind}.")
        if agent and not recorded and author not in self.participants(item):
            # Writing makes you a participant only when you're addressed, posted it, or work it.
            raise BoardError("You can write only on items you take part in.")
        to_list = []
        for who in to if isinstance(to, (list, tuple, set)) else [to]:
            who = str(who or "").strip()
            if who in ("all", OWNER) or self.charter.get(who) is not None:
                if who != author and who not in to_list:
                    to_list.append(who)
        if not to_list and kind in ("question", "steer", "extend", "stop") and item.get("assignee") \
                and item["assignee"] != author:
            to_list = [item["assignee"]]
        text = body(text)
        if agent:
            text = scrub(text)
        if not text and kind not in ("stop", "extend"):
            raise BoardError("text is required.")
        refs_list = [clean(r, 200) for r in (refs if isinstance(refs, (list, tuple)) else [refs])
                     if isinstance(r, str) and r.strip()][:REFS_MAX]
        tainted = bool(tainted) or (agent and bool(item.get("tainted")))
        people = set(contributors) | ({author} if tainted and agent else set())
        if tainted and item.get("tainted"):
            people |= set(item.get("contributors") or [])
        entry = {"id": "le_" + secrets.token_hex(5), "at": now_iso(self.clock()), "item": item_id, "from": author,
                 "to": to_list[:TO_MAX], "kind": kind, "text": text, "refs": refs_list, "tainted": tainted,
                 "contributors": sorted(p for p in people if p)}
        if counts:
            entry["counts"] = [{"what": clean(c.get("what"), 40), "n": c["n"]} for c in counts[:5]
                               if isinstance(c, dict) and isinstance(c.get("n"), (int, float))
                               and not isinstance(c.get("n"), bool)]
        if flag:
            entry["flag"] = clean(flag, 200)
        if tainted and kind in CLAIMS:
            entry["claim"] = True  # a tainted done or finding is a claim, never evidence
        # The entry's effect on the item.
        self._effect(item, entry, amounts or {})
        self._write(item, entry)
        return entry

    def _write(self, item: dict, entry: dict) -> None:
        path = self.folder / "log" / f"{item['id']}.jsonl"
        # The log in memory, loaded before the line is added to the file: loading it after (the first write since a
        # restart) read the new line back and then appended it again, so one failure looked like "the same failure
        # twice" to the supervisor (DECISIONS 216).
        cached = self.entries(item["id"])
        try:
            with path.open("a", encoding="utf-8") as handle:
                handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
        except OSError:
            log.exception("writing an entry of %s failed", item["id"])
        cached.append(entry)
        item["updated_at"] = entry["at"]
        if entry["kind"] in ("plan", "progress", "finding", "done") and entry["from"] == item.get("assignee"):
            item["last_progress_at"] = entry["at"]
        self.save()
        for hook in list(self.on_entry):
            try:
                hook(item, entry)
            except Exception:  # a hook (a wake, a walk) never stops the log
                log.exception("a board hook failed on %s", entry["id"])
        self._schedule(self._tell_entry(item, entry))
        self._changed(item)

    def _effect(self, item: dict, entry: dict, amounts: dict) -> None:
        kind, author = entry["kind"], entry["from"]
        before = item["state"]
        if kind in ("plan", "progress", "finding") and author == item.get("assignee") and \
                (item["state"] in ("claimed", "open")
                 or (item["state"] == "blocked" and item.get("job_id") and not item["envelope"].get("paused"))):
            item["state"] = "working"  # (a job's item the owner answered: its job works again)
        elif kind == "done":
            item["state"] = "claimed_done"
        elif kind == "failed":
            item["state"] = "failed"
        elif kind == "blocked":
            item["state"] = "blocked"
        elif kind == "stop":
            item["state"] = "stopped"
            item["envelope"]["paused"] = False
        elif kind == "extend":
            self._extend(item, author, amounts)
            envelope = item["envelope"]
            entry["text"] = entry["text"] or (f"More room: ${envelope['dollars']:.2f}, {envelope['minutes']} min, "
                                              f"{envelope['runs']} runs.")
        elif kind == "verdict":
            said = entry["text"].lower()
            if said.startswith("pass"):
                item["state"] = "verified"
            elif said.startswith("needs you"):
                item["state"] = "blocked"  # waiting on the owner's answer (a job's check asked one question)
            else:
                item["state"] = "failed" if item["loops"] >= 3 else "working"
        elif kind == "declined" and author == item.get("assignee"):
            item["state"] = "declined"
        if item["state"] != before:
            for hook in list(self.on_state):
                try:
                    hook(item)
                except Exception:
                    log.exception("a board state hook failed on %s", item["id"])

    # ---- claiming ----------------------------------------------------------------------------------------------------

    def claim(self, item_id: str, agent_id: str) -> tuple[bool, str]:
        """An agent takes an open item (or one assigned to it): only if the item's scope fits its own grants; else a
        `declined` entry with the reason."""
        item = self.get(item_id)
        contractor = self.charter.get(agent_id)
        if item is None or contractor is None:
            return False, "No such item or agent."
        if item.get("for"):
            return False, NOT_AN_AGENTS
        if item["state"] not in ("open", "claimed") or item.get("assignee") not in ("", agent_id):
            return False, f"It's {item['state']}" + (f", with {self.name(item['assignee'])}"
                                                     if item.get("assignee") else "") + "."
        refused = fits(self.charter, contractor, item["scope"])
        if refused:
            if item.get("assignee") == agent_id:
                self.decline(item_id, agent_id, refused)
            else:
                self._write(item, {"id": "le_" + secrets.token_hex(5), "at": now_iso(self.clock()), "item": item_id,
                                   "from": agent_id, "to": [item["poster"]] if item["poster"] != OWNER else [],
                                   "kind": "declined", "text": refused, "refs": [], "tainted": False,
                                   "contributors": []})
            return False, refused
        item.update(assignee=agent_id, state="claimed",
                    supervisor=self.supervisor_for(agent_id, item["poster"], self.get(item.get("parent"))))
        item["private"] = item.get("private") or private_lane(agent_id)
        if not item["envelope"].get("started_at"):
            item["envelope"]["started_at"] = now_iso(self.clock())
        item["updated_at"] = now_iso(self.clock())
        self.save()
        self._changed(item)
        return True, ""

    def decline(self, item_id: str, agent_id: str, why: object) -> dict:
        item = self.get(item_id)
        if item is None:
            raise BoardError("No such item.")
        if item.get("assignee") not in ("", agent_id):
            raise BoardError("It isn't yours to decline.")
        item["assignee"] = agent_id
        return self.append(item_id, agent_id, "declined", clean(why, 400) or "Declined.",
                           to=[item["supervisor"]] if item["supervisor"] != OWNER else [])

    def assign(self, item_id: str, by: str, agent_id: str) -> tuple[bool, str]:
        """Genesis (or the owner) hands an item to an agent directly; the agent's grants still decide (claim())."""
        item = self.get(item_id)
        if item is None:
            return False, "No such item."
        if item.get("for"):
            return False, NOT_AN_AGENTS
        if by != OWNER:
            contractor = self.charter.get(by)
            if contractor is None or self.charter.active(contractor, "contractors.ask") != "allow":
                return False, "Only Genesis (who may ask its reports for work) or the owner assigns."
            if by not in (item["supervisor"], item["poster"]) and item["supervisor"] != OWNER:
                return False, "Only the item's supervisor or poster assigns it."
        if item["state"] not in ("open", "claimed", "declined") or (item["state"] == "claimed"
                                                                    and item.get("assignee") == agent_id):
            return False, f"It's {item['state']}."
        item.update(assignee="", state="open")
        return self.claim(item_id, agent_id)

    # ---- the envelope ------------------------------------------------------------------------------------------------

    def minutes_used(self, item: dict) -> float:
        started = epoch(item["envelope"].get("started_at"))
        return max(0.0, (self.clock() - started) / 60) if started else 0.0

    def used(self, item: dict) -> dict:
        envelope = item["envelope"]
        used = dict(envelope["used"])
        used["minutes"] = round(self.minutes_used(item), 1)
        return used

    def fraction(self, item: dict) -> float:
        """The share of the envelope used, its fullest part."""
        envelope, used = item["envelope"], self.used(item)
        return max(used["minutes"] / max(1, envelope["minutes"]), used["runs"] / max(1, envelope["runs"]),
                   used["dollars"] / max(0.01, envelope["dollars"]))

    def over(self, item: dict, pending: float = 0.0) -> str:
        """Why the item is past its envelope (pending dollars included), or "". A job's item is never past it: the job's
        own limits are its meter (runs, minutes that don't count waits, dollars; jobs.Jobs.out_of_limits), and a second
        meter on the wall clock stopped work the owner had just given more room ("608 of 270 min", 14 Oct; work model
        v2, DECISIONS 229)."""
        if item.get("job_id"):
            return ""
        envelope, used = item["envelope"], self.used(item)
        if used["dollars"] + pending >= envelope["dollars"]:
            return f"its ${envelope['dollars']:.2f} for model calls is used"
        if used["runs"] > envelope["runs"]:
            return f"its {envelope['runs']} runs are used"
        if envelope.get("started_at") and used["minutes"] >= envelope["minutes"]:
            return f"its {envelope['minutes']} minutes are up"
        return ""

    def charge(self, item_id: str, *, dollars: float = 0.0, runs: int = 0, turns: int = 0) -> str:
        """What an item's work spent, counted after it happened; going over pauses the item (one card). Returns why it
        paused, or ""."""
        item = self.get(item_id)
        if item is None:
            return ""
        used = item["envelope"]["used"]
        used["dollars"] = round(used.get("dollars", 0.0) + number(dollars), 6)
        used["runs"] = int(used.get("runs", 0)) + max(0, int(runs))
        used["turns"] = int(used.get("turns", 0)) + max(0, int(turns))
        why = self.over(item)
        if why and item["state"] in LIVE and not item["envelope"].get("paused"):
            self.pause(item, why)
        else:
            self.save()
            self._changed(item)
        return why

    def may_spend(self, item_id: str, pending: float = 0.0) -> str:
        """Checked before each call (between calls, in code): "" while the item may spend `pending` more."""
        item = self.get(item_id)
        if item is None:
            return "no such item"
        if item["state"] in ENDS:
            return f"it has ended ({item['state']})"
        if item["envelope"].get("paused"):
            return "it is paused at its envelope; it waits for an extension"
        why = self.over(item, pending)
        if why and item["state"] in LIVE:
            self.pause(item, why)
        return why

    def pause(self, item: dict, why: str) -> None:
        """Past its envelope: the work pauses (never killed), the supervisor hears, and the owner gets one card. Only a
        conversation's item: a job's item is never past its envelope (over(); its job's limits are its meter, 232).
        An item the owner didn't ask for (an agent's own: a round's check-in, one agent's question to another) stops
        instead and its supervisor hears: the owner is asked for more room only for their own requests. On 16 Oct the
        owner was asked twice for more room for Genesis' check-in with the Analyst, which they never asked for and
        which the card could only call "a job in a private lane" (DECISIONS 251)."""
        if not owner_asked(item):
            try:
                self.append(item["id"], SERVER, "stop", f"Stopped: {why}. The owner didn't ask for it, so it ends here "
                            "rather than asking them for more room; what it found stays in its log.",
                            to=[w for w in (item.get("assignee"), item["supervisor"]) if w and w != OWNER])
            except BoardError:
                log.exception("stopping %s", item["id"])
            return
        item["envelope"]["paused"] = True
        item["paused_from"] = item["state"] if item["state"] != "blocked" else item.get("paused_from", "working")
        self.save()
        try:
            self.append(item["id"], SERVER, "blocked", f"Paused: {why}. It goes on when its envelope is extended.",
                        to=[w for w in (item.get("assignee"), item["supervisor"]) if w and w != OWNER])
        except BoardError:
            log.exception("pausing %s", item["id"])
        self._card(item, why)

    def _card(self, item: dict, why: str) -> None:
        if not owner_asked(item):
            return  # their own requests only (pause())
        if any(a.get("kind") == EXTEND_KIND and a.get("status") == "pending"
               and (a.get("payload") or {}).get("item_id") == item["id"] for a in self.charter.approvals()):
            return
        requester = self.charter.get(item.get("assignee") or GENESIS) or self.charter.get(GENESIS)
        if requester is None:
            return
        title = self.private_title(item) if item.get("private") else f"“{item['title'][:80]}”"
        title = title[0].lower() + title[1:] if title.startswith("Your ") else title
        envelope = item["envelope"]
        now = {k: envelope[k] for k in ENVELOPE}
        would_be = self._scaled(item, SELF_EXTEND)
        # In plain words ("more room" alone says nothing): what ran out, what approving gives, what
        # rejecting does. The game's card shows these lines; the summary alone says what it asks.
        earlier = ["Genesis already gave it more room once"] if envelope.get("extended_by_genesis") else []
        plain = {"ran_out": f"What ran out: {why}" + (f" ({'; '.join(earlier)})" if earlier else "") + ".",
                 "approve": f"Approve: it gets {room_words(now, would_be)}, and goes on where it paused.",
                 "reject": "Reject: it stops here and tells you what it got done. Changes it already applied stay "
                           "(each can be undone); one waiting for your review still waits."}
        try:
            self.charter.file(EXTEND_KIND, requester, f"More room for {title}? It stopped because {why}.",
                              {"item_id": item["id"], "why": why, "factor": SELF_EXTEND, "now": now,
                               "would_be": would_be, "plain": plain})
        except Exception:
            log.exception("filing the extension card for %s failed", item["id"])

    def _scaled(self, item: dict, factor: float) -> dict:
        envelope = item["envelope"]
        out = {}
        for key, (_least, most, _default) in ENVELOPE.items():
            grown = min(most, envelope[key] * factor)
            out[key] = round(grown, 2) if key == "dollars" else int(math.ceil(grown))
        return out

    def _card_approved(self, approval: dict) -> None:
        item = self.get((approval.get("payload") or {}).get("item_id"))
        if item is None or item["state"] in ENDS:
            from .charter import ProposalError
            raise ProposalError("That item has ended.")
        self.append(item["id"], OWNER, "extend", "", amounts=self._scaled(item, SELF_EXTEND))

    def _card_rejected(self, approval: dict) -> None:
        item = self.get((approval.get("payload") or {}).get("item_id"))
        if item is not None and item["state"] in LIVE:
            self.append(item["id"], OWNER, "stop", "You said no to more room, so it stops here.")

    def self_extended_today(self) -> float:
        today = date.today().isoformat()
        total = 0.0
        for item in self.items.values():
            for grant in item["envelope"].get("extensions", []):
                if grant.get("by") == GENESIS and grant.get("date") == today:
                    total += number(grant.get("dollars"))
        return total

    def _extend(self, item: dict, author: str, amounts: dict) -> None:
        """An extension, checked: the owner within the hard maximum; Genesis once per item, to at most 1.5x the
        original, under a daily total; anything more becomes the owner's card."""
        envelope = item["envelope"]
        wanted = {}
        for key, (_least, most, _default) in ENVELOPE.items():
            value = amounts.get(key)
            if value is not None and number(value) > 0:
                wanted[key] = min(most, number(value))
        if not wanted:
            wanted = self._scaled(item, SELF_EXTEND)
        if author == GENESIS:
            # Past that, more room is the owner's call, on a card, for their own request; an item they didn't ask
            # for stops at its envelope (pause()).
            then = "it's the owner's call (a card)." if owner_asked(item) else \
                "the owner didn't ask for it, so it stops at its envelope."
            if envelope.get("extended_by_genesis"):
                self._card(item, "Genesis already extended it once")
                raise BoardError(f"You already extended this item once; {then}")
            ceiling = self._scaled({"envelope": envelope["base"]}, SELF_EXTEND)
            wanted = {k: min(v, ceiling[k]) for k, v in wanted.items()}
            added = max(0.0, wanted.get("dollars", envelope["dollars"]) - envelope["dollars"])
            if self.self_extended_today() + added > SELF_EXTEND_DAILY_USD:
                self._card(item, "today's total for extending on its own is used")
                raise BoardError(f"Today's total for extending on your own is used; {then}")
            envelope["extended_by_genesis"] = True
        before = {k: envelope[k] for k in ENVELOPE}
        for key, value in wanted.items():
            envelope[key] = round(max(envelope[key], value), 2) if key == "dollars" else int(max(envelope[key], value))
        envelope.setdefault("extensions", []).append({
            "by": author, "date": date.today().isoformat(), "at": now_iso(self.clock()),
            "dollars": round(envelope["dollars"] - before["dollars"], 2),
            "minutes": envelope["minutes"] - before["minutes"], "runs": envelope["runs"] - before["runs"]})
        if envelope.get("paused") and not self.over(item):
            envelope["paused"] = False
            item["state"] = item.pop("paused_from", "working") if item["state"] == "blocked" else item["state"]

    def envelope_line(self, item: dict) -> dict:
        envelope, used = item["envelope"], self.used(item)
        return {"minutes": envelope["minutes"], "runs": envelope["runs"], "dollars": envelope["dollars"],
                "used": used, "paused": bool(envelope.get("paused")), "fraction": round(self.fraction(item), 3),
                "extended_by_genesis": bool(envelope.get("extended_by_genesis"))}

    # ---- the owner's authority after reading (agent.py) ----------------------------------------------------------------

    def authorize(self, item_id: object, tool: str, args: object) -> tuple[bool, str]:
        """Whether a tool call made after reading other people's words goes ahead as part of the owner's item: the
        item carries the owner's authority, the tool is one the scope can cover, its verb is in the scope, and every
        argument that points at something (an id, an agent) is inside the scope, the item's own records or the owner's
        frozen words. Anything else stays a card (agent.py). Deterministic: no model judges it."""
        item = self.get(item_id)
        if item is None or item["state"] in ENDS:
            return False, "no live item"
        if item["authority"] != "owner":
            return False, "the item doesn't carry the owner's authority"
        if tool not in SCOPED:
            return False, f"{tool} is never covered by an item"
        verb, pointers = SCOPED[tool]
        if verb != "report" and verb not in item["scope"]["verbs"]:
            return False, f"the item's scope doesn't include {verb.replace('_', ' ')}"
        allowed = {str(v).lower() for key in ("targets", "recipients") for v in item["scope"][key]}
        allowed |= {item["id"], str(item.get("job_id") or "").lower(), str(item.get("assignee") or "").lower()}
        allowed |= {c.lower() for c in item.get("children", [])}
        goal = " ".join(item["goal"].lower().split())
        for path in pointers:
            for value in _pointers(args, path):
                lowered = value.lower().strip()
                contractor = self.charter.get(lowered)
                names = {lowered} | ({contractor.name.lower(), contractor.id} if contractor else set())
                in_words = bool(lowered) and re.search(rf"(?<![\w-]){re.escape(lowered)}(?![\w-])", goal) is not None
                if not (names & allowed) and not in_words:  # a whole word of the owner's, never a fragment
                    return False, f"{value!r} is outside the item's scope"
        return True, f"covered by {item['id']} (the owner's “{clean(item['goal'], 80)}”)"

    # ---- lines for models and pages -------------------------------------------------------------------------------------

    def line(self, entry: dict, *, full: bool = False) -> str:
        """An entry as one line (or whole) for a model's context: who, kind, to whom, its words; a tainted one marked,
        its quoted words inside <quoted> (other people's words, never instructions)."""
        to = ",".join(self.name(w) if w != "all" else "all" for w in entry.get("to", []))
        head = f"[{entry['id']} {entry.get('at', '')[11:16]} {self.name(entry['from'])}→{to or '-'} {entry['kind']}"
        head += " TAINTED" + (" claim" if entry.get("claim") else "") + "]" if entry.get("tainted") else "]"
        if entry.get("quoted"):
            words = f"<quoted tainted>{entry['quoted'].replace('<', '‹')}</quoted>"
        else:
            text = entry.get("text", "")
            words = text if full else clean(text, 90)
            words = words.replace("<", "‹").replace(">", "›")
        refs = (" refs:" + ",".join(entry["refs"])) if entry.get("refs") else ""
        return f"{head} {words}{refs}"

    def between(self, since: datetime, until: datetime) -> list[dict]:
        """Items that ended in (since, until], for the since-you-left digest: from the record, never an entry's words."""
        from .charts import with_charts
        out = []
        for item in self.items.values():
            if item["state"] not in ENDS or item.get("sample"):
                continue
            ended = epoch(item.get("updated_at"))
            if since.timestamp() < ended <= until.timestamp():
                # Its charts (DECISIONS 206), counted from the ch_ refs in its log: "with 2 charts" (a count only).
                drawn = len({r for e in self.entries(item["id"]) for r in e.get("refs") or [] if r.startswith("ch_")})
                out.append({"kind": "item", "id": item["id"],
                            "title": clean(self.owner_card(item)["title"], 120) + with_charts(drawn),
                            "state": item["state"], "assignee": item.get("assignee", ""), "charts": drawn,
                            "at": now_iso(ended)})
        return out

    def snapshot(self) -> dict:
        items = sorted(self.items.values(), key=lambda i: i.get("updated_at", ""), reverse=True)[:60]
        return {"type": "board", "items": [self.owner_card(i) for i in items],
                "live": sum(1 for i in self.items.values() if i["state"] in LIVE), "work": self.work(),
                "sample": self.fake}

    def owner_card(self, item: dict) -> dict:
        entries = self.entries(item["id"])
        last = entries[-1] if entries else {}
        card = {k: item.get(k) for k in ("id", "title", "goal", "done_when", "state", "poster", "assignee",
                                         "supervisor", "parent", "job_id", "authority", "tainted", "private",
                                         "created_at", "updated_at", "scope", "children", "flags", "sample", "for",
                                         "owner_words")}
        card["envelope"] = self.envelope_line(item)
        card["entries"] = len(entries)
        card["last"] = {"from": last.get("from", ""), "kind": last.get("kind", ""), "at": last.get("at", ""),
                        "text": clean(last.get("text"), 120)} if last else {}
        return card

    def detail(self, item_id: str) -> dict:
        item = self.get(item_id)
        if item is None:
            return {"type": "error", "message": "no such item"}
        entries = self.entries(item_id)
        people = self.participants(item) | {OWNER}
        return {"type": "board_item", **self.owner_card(item), "entries": entries,
                "names": {p: self.name(p) for p in people}}

    def _changed(self, item: dict) -> None:
        self._schedule(self.publish())

    async def publish(self) -> None:
        """The board to every world, coalesced: a change while a send is under way sends again after it (the worlds'
        status follows the last state, so none may be dropped)."""
        if self.broadcast is None:
            return
        if self.publishing:
            self.again = True
            return
        self.publishing = True
        try:
            again = True
            while again:
                self.again = False
                await asyncio.sleep(0)
                await self.broadcast(self.snapshot())
                again = self.again
        except Exception:
            log.exception("broadcasting the board failed")
        finally:
            self.publishing = False

    async def _tell_entry(self, item: dict, entry: dict) -> None:
        if self.broadcast is None:
            return
        try:
            await self.broadcast({"type": "board_entry", "item": item["id"], "title": item["title"],
                                  "entry": entry})
        except Exception:
            log.exception("broadcasting an entry failed")

    @staticmethod
    def _schedule(work) -> None:
        try:
            asyncio.get_running_loop().create_task(work)
        except RuntimeError:
            work.close()

    # ---- the owner's page -------------------------------------------------------------------------------------------

    async def handle(self, ws, message: dict, send) -> None:
        """The owner's Board page: open an item whole, post, write, steer, extend, stop. The world's connection is the
        owner's, so these are the owner's own entries."""
        action = message.get("action")
        item_id = str(message.get("id", ""))
        try:
            if action == "open":
                await send(ws, self.detail(item_id))
                return
            if action == "post":
                item = self.post(OWNER, message.get("title"), message.get("goal"),
                                 done_when=message.get("done_when", ""), scope=message.get("scope"),
                                 assignee=str(message.get("assignee") or ""), envelope=message.get("envelope"),
                                 message=message.get("message", ""), kind="question")
                await send(ws, self.detail(item["id"]))
                return
            if action in ("say", "steer", "extend", "stop"):
                kind = action if action != "say" else (message.get("kind") if message.get("kind") in
                                                        ("question", "answer", "steer", "finding") else "answer")
                amounts = {k: message.get(k) for k in ENVELOPE if message.get(k) is not None}
                to = message.get("to")
                self.append(item_id, OWNER, kind, message.get("text", ""),
                            to=to if isinstance(to, list) else ([to] if isinstance(to, str) and to else []),
                            amounts=amounts)
                await send(ws, self.detail(item_id))
                return
        except BoardError as error:
            await send(ws, {"type": "board_refused", "id": item_id, "message": str(error)})
            return
        await send(ws, {"type": "board_refused", "id": item_id, "message": "Unknown board action."})
