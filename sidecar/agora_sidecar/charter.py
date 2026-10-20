"""Who each contractor is and what it may do.

Policy comes from data/charter.json, which only the user edits. Contractors that
Genesis drafts are written to AGORA_HOME/contractors.json only by `resolve()`,
which runs on the user's decision. No tool a model can call writes either file,
so no contractor can widen its own or anyone else's authority.

Approvals are generic: each kind has a handler that acts only when the user approves.
- contractor.create: Genesis' draft becomes a contractor (here).
- task.start: a contractor holding world.change begins a task (tasks.py).
- task.merge: the reviewed commit of a finished task is merged (tasks.py). The runtime files
  these itself when a task finishes; no model can, and the charter cannot make them automatic.
- mail.tidy: exactly the listed messages are archived and lists left (mail.py). Filed with file(),
  which never resolves anything itself, so a tidy-up always waits for the user.
- repo.publish / repo.sync: merged work is pushed to GitHub, or GitHub's newer commits merged in (publish.py).
  Filed with file() after a merge, so each always waits; withdraw() retires one that no longer applies.

The org chart ("org" in charter.json) says who reports to whom: each seed contractor names the
contractor it reports to, or "you", the user. Exactly one reports to the user, Genesis, which
must hold user.notify: only it contacts the user, and requests for help go up the chart to it.
Contractors that Genesis drafts report to whoever drafted them. The chart is validated when the
charter loads (an unknown id, a missing line or a cycle stops the server from starting) and,
like the rest of this file, only the user edits it. A line grants nothing: what a contractor may
do is its grants, and active() never reads the chart.

Trust levels (schema v2, DECISIONS 140). Each grant is a level, per contractor and capability:

    watch    only looks: a read capability works, nothing else does
    suggest  drafts and proposes: reads and drafts work; a request that would change something is filed as a
             suggestion, which nothing can carry out (approving one waits until the level is raised)
    ask      "Do with my OK": every use waits for the user's approval (today's "ask")
    tell     "Do and tell me": acts, then posts a report to the user (today's "allow", plus the report)
    deny     (or no entry) nothing

Each capability carries a `risk` (read, draft, change, outward, money, destructive) and `always_ask`, which outward,
money and destructive capabilities (sending, spending, publishing, deleting) must have: no level lifts it past asking.
resolve_level() is the one table from (level, capability) to a Decision; the loader turns each contractor's levels into
the modes every call site already reads through active() ("allow", "ask", or "suggest"), so a v1 charter (allow -> tell,
ask -> ask) behaves exactly as before. Each contractor also has a daily budget (usd_per_day, tasks_per_day), checked
where spending happens (budget_check(), budgets.py).

data/charter.json holds the defaults and which capabilities each contractor may hold at all; only the owner edits it.
The owner changes levels and budgets from the world's Permissions page: the server writes them to
AGORA_HOME/permissions.json through set_permissions(), only for the authenticated world ("you") after an explicit
confirmation, and logs each change (who, when, old -> new) in AGORA_HOME/permissions_log.jsonl. No tool a model can call
reaches set_permissions(), so no contractor can raise its own or anyone else's level.
"""
from __future__ import annotations

import json
import logging
import os
import re
import secrets
from dataclasses import dataclass, field, replace
from datetime import datetime, timezone
from pathlib import Path

from typing import Callable

from . import budgets, reports
from .store import REPO_ROOT, agora_home, write_json

CHARTER_PATH = REPO_ROOT / "data" / "charter.json"
SEED_PATH = REPO_ROOT / "data" / "world_seed.json"
PERSONA_DIR = REPO_ROOT / "data" / "personas"

# What active() returns: the mode each call site reads. "suggest" files requests as suggestions nothing carries out.
MODES = ("allow", "ask", "suggest")
SCHEMA_VERSION = 2
# The trust levels, lowest first, and "deny" (the same as no grant).
LEVELS = ("watch", "suggest", "ask", "tell")
DENY = "deny"
RISKS = ("read", "draft", "change", "outward", "money", "destructive")
# Sending, spending, publishing and deleting always ask, whatever the level (the owner's rule).
ALWAYS_ASK_RISKS = ("outward", "money", "destructive")
# Acting at "tell" on these posts a report to the user (reports.py). Reads and drafts change nothing, so they don't.
REPORTED_RISKS = ("change",)
# Asking before each use isn't built for reads and drafts (a read with "ask" reads nothing): the owner's page doesn't
# offer it for them, and set_permissions() refuses it. A charter file may still say "ask" (it then does nothing).
ASK_BUILT_RISKS = ("change", "outward", "money", "destructive")
# A v1 charter's modes as levels: behaviour stays exactly as it was.
V1_LEVELS = {"allow": "tell", "ask": "ask", "deny": DENY}
# The risk of each capability a v1 charter could name (it had none); one this doesn't know is a change, which keeps a v1
# grant's behaviour (allow acts, ask asks) and reports what it does.
V1_RISKS = {"memory.notebook": "draft", "contractors.create": "change", "world.change": "change", "agora.status": "read",
            "user.notify": "draft", "mail.read": "read", "mail.tidy": "outward", "genesis.ask": "draft",
            "contractors.ask": "draft", "github.publish": "outward", "mail.brief": "read", "contractors.talk": "read",
            "world.explain": "draft"}
# The daily budget's fields and their ranges; None means no daily limit.
BUDGET_FIELDS = {"usd_per_day": (0.0, 500.0), "tasks_per_day": (0, 50)}
# The owner's own settings (the Permissions page) and the log of every change to them, in AGORA_HOME.
PERMISSIONS = "permissions.json"
PERMISSIONS_LOG = "permissions_log.jsonl"
CREATE = "contractors.create"
CHANGE = "world.change"
# Read-only structure of the whole agora for Genesis (roster.py): never conversations or notebooks.
STATUS = "agora.status"
# Messages to the user's phone (relay.py); only the right hand may hold it at the top of the chart.
NOTIFY = "user.notify"
# Ask Genesis, up the org chart, for help (questions.py).
ASK = "genesis.ask"
# Genesis asks a contractor that reports to it to propose work, as that contractor's own request.
DELEGATE = "contractors.ask"
# The runtime asks the user to publish merged work to GitHub; always waits, whatever the mode.
PUBLISH = "github.publish"
# Genesis reads today's important mail headers (senders' names, subjects, times) from the mail desk (mail.py); a turn
# that did can't write its notebook or file work any more (agent.py's per-turn guard, DECISIONS 53).
MAIL_BRIEF = "mail.brief"
# Genesis asks a contractor that reports to it a question; that contractor answers with its read-only tools only
# (consult.py). A turn that asked can't write its notebook or file work any more (DECISIONS 56).
TALK = "contractors.talk"
# The org chart's root (the user) and the one contractor that reports to the user and speaks to them.
ROOT = "you"
RIGHT_HAND = "genesis"
# Reading with "ask" would mean asking the user before every read, which isn't built: these act only on "allow".
# Asking Genesis and asking contractors for work are requests in themselves; each still waits where it must.
ALLOW_ONLY = (STATUS, ASK, DELEGATE, MAIL_BRIEF, TALK)
MAX_PENDING_PER_REQUESTER = 3
# Requests the server may retire once they no longer apply (withdraw()); never a decision, and no handler runs. The
# publish cards when their commits moved or a newer one replaced them (publish.py); "more room" for a board item that
# ended, and a change waiting for review that git says certainly no longer merges (stale_cards.py); a step's start card
# when its job ended (jobs.Jobs.drop_step). Never a change that can still go in, or anything else the owner decides
# (DECISIONS 259).
WITHDRAWABLE = ("repo.publish", "repo.sync", "board.extend", "task.merge", "task.start", "lab.start")
# The capability behind each kind of request: its level decides whether the request is a suggestion and whether
# approving it may act (resolve()).
# mail.tidy is the kind tidy-ups were filed as before archiving and leaving lists were split (DECISIONS 168): one still
# waiting is decided under the stricter of the two, leaving lists, which always asks.
KIND_CAPABILITY = {"contractor.create": CREATE, "task.start": CHANGE, "task.merge": CHANGE,
                   "mail.tidy": "mail.unsubscribe", "mail.archive": "mail.archive", "mail.unsubscribe": "mail.unsubscribe",
                   "lab.start": "project.change", "lab.merge": "project.change",
                   "repo.publish": PUBLISH, "repo.sync": PUBLISH}
# project.add (projects.py, DECISIONS 176) has no capability on purpose: it grants write access to another of the owner's
# repositories, so it is filed with file(), which never resolves on its own, and no level decides it; only the owner's
# press in Approvals carries it out.
# A job (jobs.py, DECISIONS 159): the owner's one approval for a goal, its plan and its limits. Its capability is the one
# its engine works under (the payload's, checked against the agent's grants when it is filed); "" for a job that only
# reads with the agent's own "allow" grants.
JOB = "job.start"
# The steps a job's approval may cover (cover()): a run of the job's own engine, never a merge, never anything outward.
COVERABLE = {"task.start": CHANGE, "lab.start": "project.change"}
# A job's approval covers runs for at most its limits' minutes after the owner's decision, plus this grace (seconds).
COVER_GRACE = 600
# A job across agents (jobs.py, DECISIONS 169) lists its steps; each step is its agent's own job.start, which the job's
# one approval may cover (cover()) only exactly as listed. The capability a step's job works under, by its engine
# ("look" only reads, with the agent's own grants at "allow").
STEP_ENGINES = {"lab": "project.change", "task": CHANGE, "look": ""}
JOB_MOST_STEPS = 4
JOB_MOST_RUNS = 5
JOB_MOST_MINUTES = 480
# Autonomy presets on the Permissions page (DECISIONS 168): one press sets every level an agent holds, only within what
# the charter lets it hold, by the capability's risk. Watch: it only looks. Assist: reads and drafts on its own, changes
# ask. Trusted: changes too, at Do and tell me. Whatever the preset, what always asks (sending, spending, publishing,
# deleting, a new helper) asks, and Genesis' line to your phone keeps its level (the chart needs it).
PRESETS = ("watch", "assist", "trusted")
PRESET_FIXED = ("user.notify",)
# What one task may spend on API calls. The contractor may ask for less or more, up to the maximum;
# the user sees the amount on the approval before anything starts.
DEFAULT_TASK_BUDGET = float(os.environ.get("AGORA_TASK_BUDGET_USD", "5"))
MAX_TASK_BUDGET = float(os.environ.get("AGORA_TASK_BUDGET_MAX", "20"))
CREATED_ACCENTS = ["b98f73", "8fa38e", "a595b8", "b7a06a", "7f9aab", "b58788", "98a878"]
_NAME = re.compile(r"^[A-Za-z][A-Za-z' -]{0,31}$")


class ProposalError(ValueError):
    """A draft the charter refuses. The message is shown to the proposing model."""


class RetryLater(Exception):
    """An approval that can't take effect yet (e.g. uncommitted changes); it stays pending."""


class NotTheOwner(PermissionError):
    """Only the user may change levels and budgets; anyone else's attempt is refused and nothing is written."""


@dataclass(frozen=True)
class Decision:
    """What a level lets a contractor do with one capability: "act", "ask" (the user approves each use), "suggest"
    (filed for the user to read; nothing carries it out) or "refuse". `report`: acting posts a report to the user.
    `job`: it acts only because a live job's approval granted it for that job's life (Charter.job_grant)."""
    outcome: str
    report: bool = False
    job: str = ""

    @property
    def mode(self) -> str | None:
        """The mode active() returns for it: what every call site reads."""
        return {"act": "allow", "ask": "ask", "suggest": "suggest"}.get(self.outcome)


def capability_risk(capability: dict) -> tuple[str, bool]:
    """A capability's risk and whether it always asks (an outward, money or destructive one always does)."""
    risk = capability.get("risk") if capability.get("risk") in RISKS else "change"
    return risk, bool(capability.get("always_ask")) or risk in ALWAYS_ASK_RISKS


def resolve_level(level: str | None, capability: dict) -> Decision:
    """The one table from a trust level to what the contractor may do with this capability.

    watch:   reads act; everything else is refused.
    suggest: reads and drafts act; a change (or anything that always asks) is only suggested.
    ask:     every use waits for the user's approval.
    tell:    reads and drafts act; a change acts and is reported; anything that always asks still asks."""
    risk, always = capability_risk(capability)
    if level not in LEVELS:
        return Decision("refuse")
    if always:
        return Decision({"watch": "refuse", "suggest": "suggest"}.get(level, "ask"))
    if level == "watch":
        return Decision("act" if risk == "read" else "refuse")
    if level == "ask":
        return Decision("ask")
    if risk in ("read", "draft"):
        return Decision("act")
    if level == "suggest":
        return Decision("suggest")
    return Decision("act", report=risk in REPORTED_RISKS)


def preset_level(preset: str, capability: dict) -> str:
    """The level a preset gives one capability. watch: "watch" for everything (reads act, nothing else does);
    assist: reads and drafts at Do and tell me, everything else at Do with my OK; trusted: everything at Do and tell me
    except what always asks, which stays at Do with my OK."""
    risk, always = capability_risk(capability)
    if preset == "watch":
        return "watch"
    if always:
        return "ask"
    if preset == "assist" and risk not in ("read", "draft"):
        return "ask"
    return "tell"


def migrate_v1(policy: dict) -> dict:
    """A v1 charter as v2, behaviour unchanged: allow -> tell, ask -> ask; each capability gets its known risk (a change
    if unknown), always_ask for an outward one, and its label as its plain line; no budgets (no daily limits)."""
    if policy.get("schema_version", 1) != 1:
        return policy
    capabilities = []
    for capability in policy.get("capabilities", []):
        risk = V1_RISKS.get(capability.get("id"), "change")
        capabilities.append({"plain": capability.get("label", ""), **capability, "risk": risk,
                             "always_ask": risk in ALWAYS_ASK_RISKS})
    grants = {}
    for contractor_id, held in (policy.get("grants") or {}).items():
        if not isinstance(held, dict):
            raise ValueError(f"charter.json grants for {contractor_id} must be an object")
        for capability_id, mode in held.items():
            if mode not in V1_LEVELS:
                raise ValueError(f"charter.json: mode for {contractor_id}/{capability_id} must be allow or ask")
        # A v1 "allow" on one that always asks (publishing, tidying mail) already waited for the user every time
        # (Charter.file()); as v2 it says so: ask.
        grants[contractor_id] = {
            capability_id: ("ask" if V1_LEVELS[mode] == "tell"
                            and V1_RISKS.get(capability_id, "change") in ALWAYS_ASK_RISKS else V1_LEVELS[mode])
            for capability_id, mode in held.items()}
    return {**policy, "schema_version": SCHEMA_VERSION, "capabilities": capabilities, "grants": grants, "budgets": {}}


def level_of(value: object) -> str | None:
    """A stored grant as a level: a v2 level as it is, a v1 mode translated; None for anything else."""
    if value in LEVELS or value == DENY:
        return value
    return V1_LEVELS.get(value) if isinstance(value, str) else None


def check_budget(value: object, where: str) -> dict:
    """A budget's fields, checked: each a number in range or None (no limit); a missing field is None."""
    if not isinstance(value, dict) or set(value) - set(BUDGET_FIELDS):
        raise ValueError(f"{where}: a budget has only {', '.join(BUDGET_FIELDS)}")
    budget = {}
    for name, (low, high) in BUDGET_FIELDS.items():
        amount = value.get(name)
        if amount is not None and (isinstance(amount, bool) or not isinstance(amount, (int, float))
                                   or not low <= amount <= high
                                   or (isinstance(low, int) and not float(amount).is_integer())):
            raise ValueError(f"{where}: {name} must be between {low} and {high}, or null for no limit")
        budget[name] = None if amount is None else (int(amount) if isinstance(low, int) else round(float(amount), 2))
    return budget


# A created agent homed in a building of its own (DECISIONS 187) has a slot from here up: it takes no plot of the commons.
HOMED_SLOTS = 100
# How many agents may live in one building: a council chamber's members.
MAX_PER_BUILDING = 12


def _home_of(record: dict) -> str:
    """A created agent's home place: the building the registry gives it (a lower-case name, checked when it was
    drafted and approved), else "commons"."""
    home = record.get("home")
    return home if isinstance(home, str) and re.fullmatch(r"[a-z][a-z0-9_]{0,47}", home) else "commons"


@dataclass(frozen=True)
class Contractor:
    id: str
    name: str
    role: str
    description: str
    persona: str
    accent: str
    home_place_id: str
    origin: str  # "seed" or "created"
    grants: dict[str, str] = field(default_factory=dict)  # capability id -> mode
    style: str = ""
    slot: int = -1
    created_by: str | None = None
    approved_at: str | None = None
    reports_to: str = ""  # a contractor id or ROOT, from the org chart; grants nothing
    # Trust levels (capability id -> watch, suggest, ask or tell), from which `grants` is made at load: the levels say
    # what the owner chose, the grants what each call site enforces. `held` is what the charter lets it hold at all
    # (charter.json or the approved draft): the owner's page sets levels only within it.
    levels: dict[str, str] = field(default_factory=dict)
    held: tuple[str, ...] = ()
    # The daily budget: {"usd_per_day": float | None, "tasks_per_day": int | None}; None is no limit. A project desk's
    # agent (`desk`, its registry entry's id) has none of its own: its entry's limits are the one number (budgets.py).
    budget: dict = field(default_factory=dict)
    desk: str = ""

    def holds(self, capability: str) -> str | None:
        return self.grants.get(capability)


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def slug(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


def _read(path: Path, default):
    if not path.exists():
        return default
    return json.loads(path.read_text(encoding="utf-8"))


class Charter:
    # A job's one approval covers the steps it lists for other agents (cover(), DECISIONS 169); jobs.py reads this to
    # say so on the card, and files each step on its own card where it is absent.
    COVERS_LISTED_STEPS = True

    def __init__(self) -> None:
        home = agora_home()
        self.registry_path = home / "contractors.json"
        self.approvals_path = home / "approvals.json"
        self.permissions_path = home / PERMISSIONS
        self.permissions_log = home / PERMISSIONS_LOG
        # kind -> (on approve, on reject). Handlers raise ProposalError (fails) or RetryLater (stays pending).
        self.handlers: dict[str, tuple[Callable[[dict], None], Callable[[dict], None] | None]] = {
            "contractor.create": (self._create, None)}
        # Set by the task runner: describes a failed task's saved work for another task to continue,
        # or raises ProposalError. Without it no task can continue another.
        self.saved_work: Callable[[Contractor, str], dict] | None = None
        # Set by the job desk (jobs.py): whether a job (jb_…) is still working. Without it a job's grant lasts its time
        # limit (job_grant).
        self.job_alive: Callable[[str], bool] | None = None
        # Told of every approval as it is filed or decided (the phone relay, relay.py). They only watch.
        self.observers: list[Callable[[dict], None]] = []
        self.reload()

    def register(self, kind: str, on_approve: Callable[[dict], None], on_reject: Callable[[dict], None] | None = None) -> None:
        self.handlers[kind] = (on_approve, on_reject)

    def watch(self, observer: Callable[[dict], None]) -> None:
        self.observers.append(observer)

    def _tell(self, approval: dict) -> None:
        for observer in self.observers:
            try:
                observer(approval)
            except Exception:  # watching never stands in the way of a request or a decision
                logging.getLogger("agora").exception("an approval observer failed")

    # ---- loading -------------------------------------------------------------

    def reload(self) -> None:
        """Reads the charter, the seed and the registry. All or nothing: a charter that fails its checks (a GitHub
        merge can change it under a running server) leaves the one in memory as it was."""
        names = ("capabilities", "delegation", "places", "org", "contractors", "source_version")
        kept = {name: self.__dict__[name] for name in names if name in self.__dict__}
        try:
            self._load()
        except Exception:
            for name in names:
                self.__dict__.pop(name, None)
            self.__dict__.update(kept)
            raise
        budgets.configure({cid: (c.name, c.budget) for cid, c in self.contractors.items()},
                          {cid: c.desk for cid, c in self.contractors.items() if c.desk})

    def _load(self) -> None:
        raw = json.loads(CHARTER_PATH.read_text(encoding="utf-8"))
        version = raw.get("schema_version", 1)
        if version not in (1, SCHEMA_VERSION):
            raise ValueError(f"charter.json schema_version {version!r} isn't one this server reads (1 or 2)")
        policy = migrate_v1(raw)  # a v1 charter as v2, behaviour unchanged
        self.source_version: int = version
        self.capabilities: dict[str, dict] = {c["id"]: c for c in policy["capabilities"]}
        self._check_capabilities()
        self.delegation: dict[str, dict] = policy.get("delegation", {})
        seed = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        self.places: dict[str, dict] = {place["id"]: place for place in seed["places"]}
        defaults = self._check_budgets(policy.get("budgets", {}), seed)
        owner = self._owner_settings()
        contractors: dict[str, Contractor] = {}
        for record in seed["contractors"]:
            persona_path = PERSONA_DIR / f"{record['id']}.md"
            if not persona_path.exists():
                continue  # Without a persona a seed contractor is scenery, not an agent.
            levels = policy["grants"].get(record["id"], {})
            self._check_grants(record["id"], levels)
            contractors[record["id"]] = self._with_levels(Contractor(
                id=record["id"], name=record["name"], role=record["role"],
                description=record["description"],
                persona=persona_path.read_text(encoding="utf-8").strip(),
                accent=record["accent"], home_place_id=record["home_place_id"],
                style=record.get("style", ""), origin="seed"), levels, defaults.get(record["id"], {}), owner)
        for record in _read(self.registry_path, []):
            # A capability later removed from the charter silently lapses. Drafts approved under v1 say "allow".
            levels = {k: level_of(v) for k, v in record["grants"].items()
                      if k in self.capabilities and level_of(v) and level_of(v) != DENY}
            if record.get("desk"):
                # A desk's agent also holds the conversation verbs other agents have (projects.DESK_TALK, DECISIONS
                # 227): watches, coming to find the owner, asking Genesis and, unless its data is sensitive, charts of
                # its own project's files. None leaves the machine; the owner lowers each on the Permissions page.
                from .projects import talk_levels
                for capability, level in talk_levels(record["id"]).items():
                    if capability in self.capabilities:
                        levels.setdefault(capability, level)
            # A project desk's agent (projects.py, DECISIONS 176): its daily runs and dollars live only in its registry
            # entry (budgets.py reads them there at each check, DECISIONS 216); an older record's copy is ignored.
            desk = str(record.get("desk") or "")
            try:
                budget = check_budget(record["budget"], f"contractors.json {record['id']}") \
                    if record.get("budget") and not desk else {}
            except ValueError:
                logging.getLogger("agora").warning("contractors.json: ignored the budget for %s", record["id"])
                budget = {}
            contractors[record["id"]] = self._with_levels(Contractor(
                id=record["id"], name=record["name"], role=record["role"],
                description=record["description"], persona=record["persona"],
                accent=record["accent"], home_place_id=_home_of(record), origin="created",
                slot=record["slot"], created_by=record["created_by"],
                approved_at=record["approved_at"], desk=desk), levels, budget, owner)
        self.org = self._check_org(policy.get("org", {}), seed, contractors)
        self.contractors = {cid: replace(c, reports_to=self.org[cid]) for cid, c in contractors.items()}

    def _with_levels(self, contractor: Contractor, levels: dict[str, str], budget: dict, owner: dict) -> Contractor:
        """The contractor with its levels (the charter's, then the owner's within what it may hold), the grants they
        make (resolve_level(), the modes active() returns) and its daily budget (the charter's, then the owner's)."""
        held = tuple(capability for capability, level in levels.items() if level != DENY)
        effective = {capability: levels[capability] for capability in held}
        for capability, level in owner["levels"].get(contractor.id, {}).items():
            if capability not in held:
                continue  # the owner's page sets levels only on what the charter lets it hold
            if level == DENY:
                effective.pop(capability, None)
            else:
                effective[capability] = level
        grants = {}
        for capability, level in effective.items():
            mode = resolve_level(level, self.capabilities[capability]).mode
            if mode:
                grants[capability] = mode
        limits = {name: None for name in BUDGET_FIELDS}
        limits.update(budget)
        if not contractor.desk:  # a desk agent's limits are its entry's alone (budgets.py)
            limits.update(owner["budgets"].get(contractor.id, {}))
        return replace(contractor, levels=effective, held=held, grants=grants, budget=limits)

    def _check_capabilities(self) -> None:
        for capability_id, capability in self.capabilities.items():
            for key in ("label", "plain", "summary"):
                if not isinstance(capability.get(key), str):
                    raise ValueError(f"charter.json: {capability_id} needs a {key}")
            if capability.get("risk") not in RISKS:
                raise ValueError(f"charter.json: risk for {capability_id} must be one of {RISKS}")
            if not isinstance(capability.get("always_ask"), bool):
                raise ValueError(f"charter.json: {capability_id} needs always_ask (true or false)")
            if capability["risk"] in ALWAYS_ASK_RISKS and not capability["always_ask"]:
                raise ValueError(f"charter.json: {capability_id} is {capability['risk']}, so it must always ask")

    @staticmethod
    def _check_budgets(value: object, seed: dict) -> dict[str, dict]:
        if not isinstance(value, dict):
            raise ValueError("charter.json budgets must map contractor ids to budgets")
        seed_ids = {record["id"] for record in seed["contractors"]}
        out = {}
        for contractor_id, budget in value.items():
            if contractor_id not in seed_ids:
                raise ValueError(f"charter.json budgets: unknown contractor {contractor_id!r}")
            out[contractor_id] = check_budget(budget, f"charter.json budgets for {contractor_id}")
        return out

    def _owner_settings(self) -> dict:
        """The owner's levels and budgets from the Permissions page (AGORA_HOME/permissions.json), each entry checked:
        one that doesn't check out is left out (and logged), never guessed at. The file is the server's own, written only
        by set_permissions(); a missing or unreadable one means the charter's defaults."""
        out: dict = {"levels": {}, "budgets": {}}
        try:
            raw = json.loads(self.permissions_path.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return out
        except (OSError, ValueError):
            logging.getLogger("agora").warning("%s can't be read; using the charter's levels", self.permissions_path)
            return out
        raw = raw if isinstance(raw, dict) else {}
        for contractor_id, levels in (raw.get("levels") if isinstance(raw.get("levels"), dict) else {}).items():
            for capability_id, level in (levels if isinstance(levels, dict) else {}).items():
                capability = self.capabilities.get(capability_id)
                if capability is None or not self._settable(capability, level):
                    logging.getLogger("agora").warning("permissions.json: ignored %s/%s = %r", contractor_id,
                                                       capability_id, level)
                    continue
                out["levels"].setdefault(contractor_id, {})[capability_id] = level
        for contractor_id, budget in (raw.get("budgets") if isinstance(raw.get("budgets"), dict) else {}).items():
            try:
                checked = check_budget({k: v for k, v in budget.items()} if isinstance(budget, dict) else None,
                                       "permissions.json")
            except ValueError:
                logging.getLogger("agora").warning("permissions.json: ignored the budget for %s", contractor_id)
                continue
            out["budgets"][contractor_id] = {k: checked[k] for k in budget}
        return out

    @staticmethod
    def _settable(capability: dict, level: object) -> bool:
        """Whether the owner's page may set this level: a level or deny; never tell where it always asks; never ask
        where asking first isn't built (reads and drafts)."""
        risk, always = capability_risk(capability)
        if level == DENY:
            return True
        if level not in LEVELS or (always and level == "tell"):
            return False
        return not (level == "ask" and risk not in ASK_BUILT_RISKS)

    @staticmethod
    def _check_org(org: object, seed: dict, contractors: dict[str, "Contractor"]) -> dict[str, str]:
        """The chart's lines (contractor id -> who it reports to), validated; raises ValueError at startup."""
        if not isinstance(org, dict) or not all(isinstance(k, str) and isinstance(v, str) for k, v in org.items()):
            raise ValueError("charter.json org must map contractor ids to who they report to")
        seed_ids = {record["id"] for record in seed["contractors"]}
        for contractor_id in org:
            if contractor_id not in seed_ids:
                raise ValueError(f"charter.json org: unknown contractor {contractor_id!r}")
        lines: dict[str, str] = {}
        for contractor_id, contractor in contractors.items():
            if contractor.origin == "seed":
                if contractor_id not in org:
                    raise ValueError(f"charter.json org: {contractor_id} reports to no one")
                lines[contractor_id] = org[contractor_id]
            else:
                lines[contractor_id] = (contractor.created_by if contractor.created_by in contractors
                                        else RIGHT_HAND)
        for contractor_id, manager in lines.items():
            if manager != ROOT and manager not in contractors:
                raise ValueError(f"charter.json org: {contractor_id} reports to unknown {manager!r}")
        top = [contractor_id for contractor_id, manager in lines.items() if manager == ROOT]
        if top != [RIGHT_HAND]:
            raise ValueError(f"charter.json org: exactly one contractor, {RIGHT_HAND}, must report to {ROOT!r} "
                             f"(found {top})")
        if not contractors[RIGHT_HAND].holds(NOTIFY):
            raise ValueError(f"charter.json org: {RIGHT_HAND} reports to you, so it must hold {NOTIFY}")
        for contractor_id in lines:
            current, steps = contractor_id, 0
            while current != ROOT:
                current, steps = lines[current], steps + 1
                if steps > len(lines) + 1:
                    raise ValueError(f"charter.json org: {contractor_id}'s line never reaches you (a cycle)")
        return lines

    def _check_grants(self, contractor_id: str, levels: dict) -> None:
        for capability, level in levels.items():
            if capability not in self.capabilities:
                raise ValueError(f"charter.json grants unknown capability {capability!r} to {contractor_id}")
            if level not in LEVELS and level != DENY:
                raise ValueError(f"charter.json: the level for {contractor_id}/{capability} must be one of "
                                 f"{LEVELS + (DENY,)}")
            if level == "tell" and capability_risk(self.capabilities[capability])[1]:
                raise ValueError(f"charter.json: {capability} always asks, so {contractor_id} can't hold it at tell")

    def get(self, contractor_id: str) -> Contractor | None:
        return self.contractors.get(contractor_id)

    def reports_to(self, contractor_id: str) -> str | None:
        """Who a contractor reports to (a contractor id or ROOT); None for an unknown id."""
        return self.org.get(contractor_id)

    def chain(self, contractor_id: str) -> list[str]:
        """The ids above a contractor, from its manager up to and including ROOT; [] for an unknown id."""
        chain, current = [], self.org.get(contractor_id)
        while current is not None:
            chain.append(current)
            current = None if current == ROOT else self.org.get(current)
        return chain

    def reports(self, contractor_id: str) -> list[str]:
        """Direct reports, in charter order (seed contractors, then created ones)."""
        return [cid for cid in self.contractors if self.org.get(cid) == contractor_id]

    def benches(self, contractor: Contractor) -> int:
        """Workbenches at a contractor's home place: where its helpers can work."""
        return int(self.places.get(contractor.home_place_id, {}).get("workbenches", 0))

    def active(self, contractor: Contractor, capability: str) -> str | None:
        """The mode only if the capability is granted and actually built."""
        mode = contractor.holds(capability)
        if mode and self.capabilities[capability]["status"] == "active":
            return mode
        return None

    def grantable_by(self, contractor: Contractor) -> list[str]:
        if not self.active(contractor, CREATE):
            return []
        allowed = self.delegation.get(CREATE, {}).get("may_grant", [])
        return [c for c in allowed if c in self.capabilities and self.capabilities[c]["status"] == "active"]

    # ---- trust levels and budgets --------------------------------------------

    def decide(self, contractor: Contractor, capability_id: str, job: str = "") -> Decision:
        """What the contractor may do with a capability now, from the mode active() enforces: act (and whether to
        report it), ask, suggest or refuse. One that always asks never acts on its own, whatever the mode says.
        `job`: the job (jb_…) this use is a step of; a capability held at Do with my OK that the job's approved card
        listed as its one extra grant acts for the job's life (job_grant), and is reported."""
        capability = self.capabilities.get(capability_id)
        mode = self.active(contractor, capability_id) if capability else None
        outcome = {"allow": "act", "ask": "ask", "suggest": "suggest"}.get(mode or "", "refuse")
        risk, always = capability_risk(capability or {})
        if always and outcome == "act":
            outcome = "ask"
        if outcome == "ask" and job and not always and self.job_grant(contractor, capability_id, job):
            return Decision("act", report=risk in REPORTED_RISKS, job=job)
        return Decision(outcome, report=outcome == "act" and risk in REPORTED_RISKS)

    # ---- job-scoped grants (DECISIONS 168) ----------------------------------------------------------------------------

    def grantable_for_job(self, contractor: Contractor, capability_id: object) -> str:
        """" when a job's card may list this capability as its one extra grant: one the contractor holds, built, at Do
        with my OK now, that doesn't always ask; else why not, in plain words."""
        capability = self.capabilities.get(capability_id) if isinstance(capability_id, str) else None
        if capability is None or capability.get("status") != "active" or capability_id not in contractor.held:
            return f"{contractor.name} doesn't hold {capability_id!r}, so a job can't grant it."
        if capability_risk(capability)[1]:
            return f"“{capability['label']}” always asks you first; a job can't change that."
        if contractor.levels.get(capability_id) != "ask":
            return (f"“{capability['label']}” isn't at Do with my OK for {contractor.name}, so there is nothing for a "
                    "job to grant.")
        return ""

    @staticmethod
    def _job_limits(payload: dict) -> tuple[int, float]:
        """A job's runs and minutes, as cover() and job_grant() count them (clamped to the most a job may have)."""
        limits = payload.get("limits") if isinstance(payload.get("limits"), dict) else {}
        runs, minutes = limits.get("runs"), limits.get("minutes")
        runs = min(runs, JOB_MOST_RUNS) if isinstance(runs, int) and not isinstance(runs, bool) and runs > 0 else 1
        minutes = (min(minutes, JOB_MOST_MINUTES) if isinstance(minutes, (int, float)) and not isinstance(minutes, bool)
                   and minutes > 0 else 60)
        return runs, minutes

    def job_grant(self, contractor: Contractor, capability_id: str, job_id: str) -> str:
        """The approval id of the live job that grants this contractor `capability_id` for its life, else "". Live:
        the owner (or the charter) approved that job.start, its card listed exactly this capability as its grant, the
        capability is still held at Do with my OK (not lowered, not always asking), the job's time limit since the
        decision (plus COVER_GRACE) hasn't passed and, where the job desk says, the job is still working."""
        if not job_id or self.grantable_for_job(contractor, capability_id):
            return ""
        for approval in reversed(self.approvals()):
            payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
            if (approval.get("kind") != JOB or approval.get("status") != "approved"
                    or approval.get("requested_by") != contractor.id or payload.get("job_id") != job_id):
                continue
            if payload.get("grant") != capability_id:
                return ""
            _, minutes = self._job_limits(payload)
            try:
                decided = datetime.fromisoformat(approval.get("decided_at", ""))
            except (TypeError, ValueError):
                return ""
            if (datetime.now(timezone.utc) - decided).total_seconds() > minutes * 60 + COVER_GRACE:
                return ""
            if self.job_alive is not None and not self.job_alive(job_id):
                return ""
            return approval["id"]
        return ""

    def step_job(self, approval_id: object) -> str:
        """The job (jb_…) a step's own approval (a task.start or lab.start a job filed) belongs to; "" for none."""
        approval = next((a for a in self.approvals() if a.get("id") == approval_id), None) if approval_id else None
        payload = approval.get("payload") if approval and isinstance(approval.get("payload"), dict) else {}
        job = payload.get("job")
        return job if isinstance(job, str) else ""

    # ---- autonomy presets (DECISIONS 168) -----------------------------------------------------------------------------

    def preset_levels(self, contractor: Contractor) -> dict[str, dict[str, str]]:
        """Each preset's levels for this contractor: only the capabilities the charter lets it hold, built ones, and
        never Genesis' phone line (PRESET_FIXED). The Permissions page stages these; set_permissions() checks them."""
        out: dict[str, dict[str, str]] = {}
        for preset in PRESETS:
            levels = {}
            for capability_id in contractor.held:
                capability = self.capabilities.get(capability_id)
                if capability is None or capability.get("status") != "active" or capability_id in PRESET_FIXED:
                    continue
                levels[capability_id] = preset_level(preset, capability)
            out[preset] = levels
        return out

    def preset_of(self, contractor: Contractor) -> str:
        """The preset its levels match now, or "" (a mix the owner chose)."""
        for preset, levels in reversed(self.preset_levels(contractor).items()):
            if all(contractor.levels.get(capability, DENY) == level for capability, level in levels.items()):
                return preset
        return ""

    def budget_check(self, contractor_id: str, kind: str = "usd", pending: float = 0.0) -> str:
        """" while the contractor may spend more today; else why not, in plain words (its daily budget is reached).
        kind: "usd" (a model call) or "task" (a task starting: both its count and the day's spend)."""
        return budgets.refusal(contractor_id, kind, pending)

    def check_permissions(self, changes: object) -> list[dict]:
        """The owner's changes from the Permissions page, checked against the charter as loaded and returned with what
        each replaces: {"contractor_id", "capability", "label", "old", "new"} for a level, {"contractor_id", "budget",
        "old", "new"} for a budget field. Unchanged entries are left out. Raises ValueError, in words for the page."""
        if not isinstance(changes, list) or not changes or len(changes) > 200:
            raise ValueError("Nothing to change.")
        out: list[dict] = []
        for change in changes:
            if not isinstance(change, dict):
                raise ValueError("Each change names a contractor and a level or a budget.")
            contractor = self.get(str(change.get("contractor_id", "")))
            if contractor is None:
                raise ValueError(f"There's no contractor {change.get('contractor_id')!r}.")
            if "capability" in change:
                capability_id, level = str(change["capability"]), change.get("level")
                capability = self.capabilities.get(capability_id)
                if capability is None or capability_id not in contractor.held:
                    raise ValueError(f"{contractor.name} can't hold {capability_id!r}: only the charter itself "
                                     "(data/charter.json) gives a contractor a new kind of permission.")
                risk, always = capability_risk(capability)
                if always and level == "tell":
                    raise ValueError(f"“{capability['label']}” always asks you first: no level can lift that.")
                if level == "ask" and risk not in ASK_BUILT_RISKS:
                    raise ValueError(f"Asking first before each use isn't built for “{capability['label']}”.")
                if not self._settable(capability, level):
                    raise ValueError(f"{level!r} isn't a level.")
                old = contractor.levels.get(capability_id, DENY)
                if old != level:
                    out.append({"contractor_id": contractor.id, "capability": capability_id,
                                "label": capability["label"], "old": old, "new": level})
            elif isinstance(change.get("budget"), dict):
                if contractor.desk:
                    raise ValueError(f"{contractor.name}'s daily runs and dollars are set in one place: "
                                     f"{budgets.where(contractor.id)} (and limits.usd_per_day beside it).")
                merged = {**contractor.budget, **change["budget"]}
                checked = check_budget(merged, f"{contractor.name}'s budget")
                for name in change["budget"]:
                    if checked[name] != contractor.budget.get(name):
                        out.append({"contractor_id": contractor.id, "budget": name,
                                    "old": contractor.budget.get(name), "new": checked[name]})
            else:
                raise ValueError("Each change names a contractor and a level or a budget.")
        return out

    @staticmethod
    def as_request(checked: list[dict]) -> list[dict]:
        """check_permissions()'s answer as changes to ask for again (the confirmation applies exactly the preview)."""
        return [{"contractor_id": c["contractor_id"], "capability": c["capability"], "level": c["new"]}
                if "capability" in c else {"contractor_id": c["contractor_id"], "budget": {c["budget"]: c["new"]}}
                for c in checked]

    def set_permissions(self, changes: object, by: str, via: str = "world") -> list[dict]:
        """The owner's changes, applied: written to AGORA_HOME/permissions.json, the charter reloaded with them, and each
        logged (who, when, old -> new) in permissions_log.jsonl. Only the user may: `by` is who decided, and the server
        passes "you" only for the authenticated world's confirmed request; no tool a model can call reaches this.
        All or nothing: if the charter doesn't load with them (Genesis must keep messaging your phone, say), the file is
        put back and nothing changes."""
        if by != ROOT:
            raise NotTheOwner(f"Only you can change levels and budgets ({by!r} tried).")
        checked = self.check_permissions(changes)
        if not checked:
            return []
        try:
            before = self.permissions_path.read_text(encoding="utf-8")
        except FileNotFoundError:
            before = None
        stored = _read(self.permissions_path, {}) if before is not None else {}
        stored = stored if isinstance(stored, dict) else {}
        levels = stored.setdefault("levels", {})
        limits = stored.setdefault("budgets", {})
        for change in checked:
            if "capability" in change:
                levels.setdefault(change["contractor_id"], {})[change["capability"]] = change["new"]
            else:
                limits.setdefault(change["contractor_id"], {})[change["budget"]] = change["new"]
        write_json(self.permissions_path, stored)
        try:
            self.reload()
        except Exception as error:
            if before is None:
                self.permissions_path.unlink(missing_ok=True)
            else:
                self.permissions_path.write_text(before, encoding="utf-8")
            raise ValueError(f"Not changed: {error}") from None
        at = now()
        with self.permissions_log.open("a", encoding="utf-8") as handle:
            for change in checked:
                handle.write(json.dumps({"at": at, "by": by, "via": via, **change}, ensure_ascii=False) + "\n")
        return checked

    def permissions_history(self, limit: int = 20) -> list[dict]:
        """The latest changes to levels and budgets, newest first, from the log."""
        try:
            lines = self.permissions_log.read_text(encoding="utf-8").splitlines()
        except OSError:
            return []
        out = []
        for line in reversed(lines):
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if isinstance(entry, dict):
                out.append(entry)
            if len(out) >= limit:
                break
        return out

    # ---- approvals -----------------------------------------------------------

    def approvals(self) -> list[dict]:
        return _read(self.approvals_path, [])

    @staticmethod
    def _capability_of(approval: dict) -> str | None:
        """The capability behind a request: its kind's, or a job's own (its payload's, checked when it was filed)."""
        if approval.get("kind") == JOB:
            payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
            return str(payload.get("capability") or "") or None
        return KIND_CAPABILITY.get(approval.get("kind", ""))

    def _filed(self, kind: str, requester: Contractor, summary: str, payload: dict,
               approvals: list[dict] | None = None, after_reading: bool = False) -> dict:
        """A new request, saved and told to the observers. At "suggest" for its capability it is marked a suggestion:
        the user reads it, and approving it waits until they raise the level (resolve()). `after_reading`: filed in a
        turn that had read other people's words (agent.py's taint, DECISIONS 53/167): its payload says so, so the card
        does, and the callers here never let such a request act on its own."""
        approvals = self.approvals() if approvals is None else approvals
        if after_reading:
            payload = {**payload, "after_reading": True}
        approval = {"id": "apr_" + secrets.token_hex(4), "kind": kind, "requested_by": requester.id,
                    "requested_at": now(), "status": "pending", "summary": summary, "payload": payload}
        capability = self._capability_of(approval)
        if capability and self.decide(requester, capability).outcome == "suggest":
            approval["suggestion"] = True
        approvals.append(approval)
        write_json(self.approvals_path, approvals)
        self._tell(approval)
        return approval

    def propose_contractor(self, requester: Contractor, draft: dict, tainted: bool = False) -> dict:
        mode = self.active(requester, CREATE)
        if not mode:
            raise ProposalError(f"{requester.name} does not hold {CREATE}.")
        payload = self._validate_draft(requester, draft)
        approvals = self.approvals()
        # Only drafts count here: other kinds (tasks, merges, tidy-ups) have payloads of their own shape.
        drafts = [a for a in approvals if a["status"] == "pending" and a["kind"] == "contractor.create"]
        if sum(a["requested_by"] == requester.id for a in drafts) >= MAX_PENDING_PER_REQUESTER:
            raise ProposalError("Too many proposals are already waiting for the user. Wait for decisions first.")
        if any(a["payload"].get("id") == payload["id"] for a in drafts):
            raise ProposalError(f"A proposal for {payload['name']} is already waiting.")
        approval = self._filed("contractor.create", requester, f"Create {payload['name']}, {payload['role']}"
                               + (f", living in {payload['home']}" if payload.get("home") else ""),
                               payload, approvals, after_reading=tainted)
        if self.decide(requester, CREATE).outcome == "act" and not tainted:  # "Do and tell me": it acts, and is told
            return self.resolve(approval["id"], "approve", decided_by="charter")
        return approval

    def _validate_draft(self, requester: Contractor, draft: object) -> dict:
        if not isinstance(draft, dict):
            raise ProposalError("The draft must be an object.")
        name = draft.get("name")
        if not isinstance(name, str) or not _NAME.match(name.strip()):
            raise ProposalError("name must be 1-32 letters, spaces, hyphens or apostrophes, starting with a letter.")
        name = " ".join(name.split())
        contractor_id = slug(name)
        if contractor_id in self.contractors or contractor_id in ("commons", "you", "user"):
            raise ProposalError(f"A contractor called {name} already exists.")
        fields = {}
        for key, limit in (("role", 80), ("description", 240), ("persona", 2000), ("reason", 400)):
            value = draft.get(key)
            if not isinstance(value, str) or not value.strip() or len(value) > limit:
                raise ProposalError(f"{key} is required and must be at most {limit} characters.")
            fields[key] = value.strip()
        requested = draft.get("capabilities")
        if not isinstance(requested, list) or not all(isinstance(c, str) for c in requested):
            raise ProposalError("capabilities must be a list of capability ids.")
        allowed = self.grantable_by(requester)
        beyond = sorted(set(requested) - set(allowed))
        if beyond:
            raise ProposalError(f"You may only grant {allowed}; not {beyond}.")
        home = self._check_home(draft.get("home"), contractor_id)
        return {"id": contractor_id, "name": name, **fields, "capabilities": sorted(set(requested)),
                **({"home": home} if home else {})}

    def _check_home(self, home: object, contractor_id: str) -> str:
        """A drafted agent's home in a building the Mason made (DECISIONS 187), or "" for a plot of the commons. Only a
        building already in the owner's world: its model in the checkout's assets/nordic/mason/ and its place in
        scripts/nordic/layout.gd's BUILDINGS; never a founding building; at most
        MAX_PER_BUILDING agents to a building. A home grants
        nothing: it is where the body stands (a council chamber houses several, each at its own seat)."""
        if home in (None, "", "commons"):
            return ""
        if not isinstance(home, str) or not re.fullmatch(r"[a-z][a-z0-9_]{0,47}", home):
            raise ProposalError("home must be the name of a building the Mason made (lower-case, e.g. "
                                "philosophy_chamber), or left out for a plot of the commons.")
        from .workspace import MASON_ART, repo_root
        repo = repo_root()
        layout = repo / "scripts" / "nordic" / "layout.gd"
        try:
            placed = re.search(rf'^\s*"{home}"\s*:\s*\{{\s*"at"', layout.read_text(encoding="utf-8"), re.M)
        except OSError:
            placed = None
        model = repo / MASON_ART / f"{home}.glb"
        if not placed or model.is_symlink() or not model.is_file():
            raise ProposalError(f"There is no building called {home} in the world yet: the Mason builds it first, and "
                                "it must be merged (its model in assets/nordic/mason/ and its place in the layout).")
        living = [r for r in _read(self.registry_path, []) if r.get("home") == home and r.get("id") != contractor_id]
        if len(living) >= MAX_PER_BUILDING:
            raise ProposalError(f"{home} already houses {len(living)} agents, the most one building takes.")
        return home

    def propose_task(self, requester: Contractor, draft: object, tainted: bool = False) -> dict:
        """A task.start from the contractor itself. At Do and tell me it starts and the owner is told, except from a
        turn that read other people's words (`tainted`): then it is filed marked after_reading and waits for them."""
        mode = self.active(requester, CHANGE)
        if not mode:
            raise ProposalError(f"{requester.name} does not hold {CHANGE}.")
        payload = self._task_payload(requester, draft)
        approval = self._filed("task.start", requester, f"Start work: {payload['title']}", payload,
                               after_reading=tainted)
        return self._acts_if_told(approval, requester, CHANGE, tainted)

    def propose_step(self, kind: str, requester: Contractor, summary: str, payload: dict, tainted: bool = False) -> dict:
        """A request of a registered kind that, like a task, follows the requester's level for its capability
        (KIND_CAPABILITY): at Do and tell me it acts at once and the owner is told; otherwise it waits (or is a
        suggestion). Never on its own from a turn that read other people's words (`tainted`), and never for a capability
        that always asks (decide() says "ask" for those)."""
        capability = KIND_CAPABILITY.get(kind)
        if capability is None or not self.active(requester, capability):
            raise ProposalError(f"{requester.name} does not hold {capability or kind}.")
        approval = self._filed(kind, requester, summary, payload, after_reading=tainted)
        return self._acts_if_told(approval, requester, capability, tainted)

    def _acts_if_told(self, approval: dict, requester: Contractor, capability: str, tainted: bool) -> dict:
        if self.decide(requester, capability).outcome == "act" and not tainted:  # "Do and tell me": acts, is told
            return self.resolve(approval["id"], "approve", decided_by="charter")
        return approval

    def _task_payload(self, requester: Contractor, draft: object) -> dict:
        """A task.start's payload from a draft: title, brief, budget and the saved work it continues, checked."""
        if not isinstance(draft, dict):
            raise ProposalError("The task must be an object.")
        title, brief = draft.get("title"), draft.get("brief")
        if not isinstance(title, str) or not 3 <= len(title.strip()) <= 80:
            raise ProposalError("title is required: 3-80 characters.")
        if not isinstance(brief, str) or not 20 <= len(brief.strip()) <= 4000:
            raise ProposalError("brief is required: 20-4000 characters saying what to change and how to tell it worked.")
        budget = draft.get("budget_usd", DEFAULT_TASK_BUDGET)
        if isinstance(budget, bool) or not isinstance(budget, (int, float)) or not 0.5 <= budget <= MAX_TASK_BUDGET:
            raise ProposalError(f"budget_usd must be between 0.5 and {MAX_TASK_BUDGET:g}.")
        if any(a["status"] == "pending" and a["kind"] == "task.start" and a["requested_by"] == requester.id
               for a in self.approvals()):
            raise ProposalError("A task you proposed is already waiting for the user. Wait for that decision first.")
        payload = {"title": " ".join(title.split()), "brief": brief.strip(), "budget_usd": round(float(budget), 2)}
        continues = draft.get("continues")
        if continues not in (None, ""):
            if not isinstance(continues, str) or self.saved_work is None:
                raise ProposalError("continues must be the id of one of your earlier tasks that stopped with saved work.")
            payload["continues"] = self.saved_work(requester, continues.strip())
        return payload

    def request_task_for(self, asker: Contractor, target: Contractor, draft: object, tainted: bool = False) -> dict:
        """Genesis asks a contractor that reports to it to start work for the user (chief of staff, DECISIONS 168).
        Filed as the target's own task.start with asked_by in the payload; it follows the target's own level for the
        work, as if it had asked itself (at Do and tell me it starts and the owner is told; at Do with my OK it waits;
        at Suggest it is a suggestion), never on its own from a turn of the asker's that read other people's words, and
        counts against the target's one waiting task."""
        refused = self.may_delegate(asker, target)
        if refused:
            raise ProposalError(refused)
        if not self.active(target, CHANGE):
            raise ProposalError(f"{target.name} does not hold {CHANGE}.")
        if isinstance(draft, dict) and draft.get("continues") not in (None, ""):
            raise ProposalError(f"Only {target.name} can continue its own saved work.")
        try:
            payload = self._task_payload(target, draft)
        except ProposalError as error:
            if "already waiting" in str(error):
                raise ProposalError(f"A task {target.name} proposed is already waiting for the user. Wait for that "
                                    "decision first.") from None
            raise
        payload["asked_by"] = asker.id
        approval = self._filed("task.start", target, f"Start work: {payload['title']} (asked by {asker.name})", payload,
                               after_reading=tainted)
        return self._acts_if_told(approval, target, CHANGE, tainted)

    def may_delegate(self, asker: Contractor | None, target: Contractor | None) -> str:
        """" when `asker` may ask `target` for work (contractors.ask as "allow", and `target` reports to it); else why
        not. Checked when filing and again when approving (tasks.py, jobs.py)."""
        if asker is None or self.active(asker, DELEGATE) != "allow":
            return f"{asker.name if asker else 'That agent'} may not ask contractors for work ({DELEGATE})."
        if target is None or self.reports_to(target.id) != asker.id:
            return f"{target.name if target else 'That contractor'} doesn't report to {asker.name}."
        return ""

    def propose_job(self, requester: Contractor, summary: str, payload: dict, capability: str,
                    tainted: bool = False) -> dict:
        """A job's one approval (jobs.py, DECISIONS 159). `capability` is what its engine works under ("" for a job that
        only reads with the requester's own "allow" grants). At Do and tell me for it (or a reading job) it starts on
        its own and the owner is told, except from a turn that read other people's words (`tainted`) and never for a
        capability that always asks; at Suggest it is a suggestion; otherwise it waits for the owner."""
        if not isinstance(payload, dict) or not isinstance(payload.get("job_id"), str):
            raise ProposalError("A job needs its record's id.")
        if capability:
            if capability not in self.capabilities or not self.active(requester, capability):
                raise ProposalError(f"{requester.name} does not hold {capability}.")
            outcome = self.decide(requester, capability).outcome
        else:
            outcome = "act"  # reads only, with grants already at "allow"
        if outcome == "refuse":
            raise ProposalError(f"{requester.name} may not do this.")
        if any(a["status"] == "pending" and a["kind"] == JOB and a["requested_by"] == requester.id
               for a in self.approvals()):
            raise ProposalError("A job you proposed is already waiting for the owner. Wait for that decision first.")
        if payload.get("grant") not in (None, ""):  # one extra capability for the job's life (job_grant)
            refused = self.grantable_for_job(requester, payload["grant"])
            if refused:
                raise ProposalError(refused)
        if payload.get("asked_by"):  # filed for a report by its manager (contractors.ask)
            refused = self.may_delegate(self.get(str(payload["asked_by"])), requester)
            if refused:
                raise ProposalError(refused)
        approval = self._filed(JOB, requester, summary, {**payload, "capability": capability}, after_reading=tainted)
        if outcome == "act" and not tainted:
            return self.resolve(approval["id"], "approve", decided_by="charter")
        return approval

    def cover(self, step_id: str, job_approval_id: str) -> dict:
        """A job's run under the job's one approval (DECISIONS 159): the step is approved, decided by the job, only
        when all of these hold; otherwise it is returned as it is and waits for the owner like any request.
        - the job's approval is a job.start the owner (or the charter, at Do and tell me) approved;
        - the step is pending, of a COVERABLE kind (a run of the job's own engine: never a merge, nothing outward), filed
          by the same agent for this job, under the same capability;
        - that capability is still held at Do with my OK or Do and tell me (not Suggest), and isn't one that always asks;
        - the job has covered fewer runs than its limit (besides this step: one it covered before, whose run couldn't
          start yet, is offered again by the job's retries, jobs.py), and its time limit since the decision hasn't
          passed.
        A job across agents (DECISIONS 169) covers its listed steps instead (_cover_listed_step)."""
        approvals = self.approvals()
        step = next((a for a in approvals if a["id"] == step_id), None)
        job = next((a for a in approvals if a["id"] == job_approval_id), None)
        if step is None:
            raise KeyError(step_id)
        if job is None or job.get("kind") != JOB or job.get("status") != "approved":
            return step
        if step.get("kind") == JOB:
            return self._cover_listed_step(step, job, approvals)
        payload = step.get("payload") if isinstance(step.get("payload"), dict) else {}
        job_payload = job.get("payload") if isinstance(job.get("payload"), dict) else {}
        capability = COVERABLE.get(step.get("kind", ""))
        requester = self.get(step.get("requested_by", ""))
        if (step.get("status") != "pending" or capability is None or requester is None
                or step.get("requested_by") != job.get("requested_by")
                or payload.get("job") != job_payload.get("job_id") or job_payload.get("capability") != capability
                or self.decide(requester, capability).outcome not in ("ask", "act")
                or capability_risk(self.capabilities.get(capability, {}))[1]):
            return step
        runs, minutes = self._job_limits(job_payload)
        if sum(a.get("covered_by") == job["id"] and a["id"] != step_id for a in approvals) >= runs:
            return step
        try:
            decided = datetime.fromisoformat(job.get("decided_at", ""))
        except (TypeError, ValueError):
            return step
        if (datetime.now(timezone.utc) - decided).total_seconds() > minutes * 60 + COVER_GRACE:
            return step
        step["covered_by"] = job["id"]
        write_json(self.approvals_path, approvals)
        return self.resolve(step_id, "approve", decided_by=f"job {job['id']}")

    def _cover_listed_step(self, step: dict, job: dict, approvals: list[dict]) -> dict:
        """One step of a job across agents (jobs.py, DECISIONS 169) under the job's one approval: the step's own
        job.start is approved, decided by the job, only when all of these hold; otherwise it is returned as it is and
        waits for the owner on its own card, like any request.
        - the job's card listed steps (at most JOB_MOST_STEPS), and this request names that job and its approval and a
          step number on it;
        - it was filed by exactly the listed step's agent, for exactly its purpose (the step job's goal), engine and
          limits, under the capability that engine works under (STEP_ENGINES), with no extra grant, not after reading
          other people's words, not asked by anyone else and not marked as a step the card didn't list;
        - that agent's grant for the capability is at Do with my OK or Do and tell me (not Suggest) and isn't one that
          always asks (a step that only reads needs nothing more);
        - the job hasn't covered that step before, and its time limit since the decision (plus COVER_GRACE) hasn't
          passed.
        Never anything that sends, spends, deletes or publishes, and never a merge: those are other kinds, never JOB."""
        payload = step.get("payload") if isinstance(step.get("payload"), dict) else {}
        job_payload = job.get("payload") if isinstance(job.get("payload"), dict) else {}
        parent = payload.get("parent") if isinstance(payload.get("parent"), dict) else {}
        listed = job_payload.get("steps")
        n = parent.get("step")
        if (step.get("status") != "pending" or not isinstance(listed, list) or not 1 <= len(listed) <= JOB_MOST_STEPS
                or isinstance(n, bool) or not isinstance(n, int) or not 1 <= n <= len(listed)
                or parent.get("job_id") != job_payload.get("job_id") or parent.get("approval_id") != job["id"]):
            return step
        entry = listed[n - 1] if isinstance(listed[n - 1], dict) else {}
        requester = self.get(step.get("requested_by", ""))
        engine = payload.get("engine")
        capability = payload.get("capability") or ""
        if (requester is None or entry.get("n") != n or entry.get("agent") != requester.id
                or not isinstance(entry.get("purpose"), str) or payload.get("goal") != entry["purpose"]
                or engine != entry.get("engine") or engine not in STEP_ENGINES
                or capability != STEP_ENGINES[engine] or payload.get("limits") != entry.get("limits")
                or payload.get("grant") or payload.get("after_reading") or payload.get("asked_by")
                or payload.get("unlisted")):
            return step
        if capability and (capability not in self.capabilities
                           or self.decide(requester, capability).outcome not in ("ask", "act")
                           or capability_risk(self.capabilities[capability])[1]):
            return step
        if any(a.get("covered_by") == job["id"] and a["id"] != step["id"] and a.get("kind") == JOB
               and ((a.get("payload") or {}).get("parent") or {}).get("step") == n for a in approvals):
            return step
        _, minutes = self._job_limits(job_payload)
        try:
            decided = datetime.fromisoformat(job.get("decided_at", ""))
        except (TypeError, ValueError):
            return step
        if (datetime.now(timezone.utc) - decided).total_seconds() > minutes * 60 + COVER_GRACE:
            return step
        step["covered_by"] = job["id"]
        write_json(self.approvals_path, approvals)
        return self.resolve(step["id"], "approve", decided_by=f"job {job['id']}")

    def request_merge(self, requester: Contractor, payload: dict) -> dict:
        """Filed by the runtime when a task finishes. Always waits for the user, whatever the grant says."""
        return self._filed("task.merge", requester, f"Merge {requester.name}'s change: {payload['title']}", payload)

    def file(self, kind: str, requester: Contractor, summary: str, payload: dict) -> dict:
        """A request the runtime files for a registered kind (mail.tidy, repo.publish, repo.sync). Whatever the
        charter's mode, it waits for the user: nothing here resolves it."""
        return self._filed(kind, requester, summary, payload)

    def withdraw(self, approval_id: str, reason: str) -> dict:
        """Retires a runtime-filed request that became moot (publish.py: a newer one replaced it, or main and GitHub
        moved; stale_cards.py and a job's end: its subject ended). Not a decision: no handler runs, and only a pending
        request of a WITHDRAWABLE kind can be withdrawn. No tool or world message reaches this; only server code calls
        it (the Publisher, StaleCards, Jobs.drop_step), each on its own record."""
        approvals = self.approvals()
        approval = next((a for a in approvals if a["id"] == approval_id), None)
        if approval is None:
            raise KeyError(approval_id)
        if approval["kind"] not in WITHDRAWABLE:
            raise ValueError(f"a {approval['kind']} request can't be withdrawn")
        if approval["status"] != "pending":
            raise ValueError("only a waiting request can be withdrawn")
        approval.update(status="failed", withdrawn=True, error=str(reason)[:300], decided_at=now(),
                        decided_by="Hyprtown")
        write_json(self.approvals_path, approvals)
        self._tell(approval)
        return approval

    def record_outcome(self, approval_id: str, outcome: dict) -> dict | None:
        """What an approved request did, recorded as it happens by a handler that works after the decision."""
        approvals = self.approvals()
        approval = next((a for a in approvals if a["id"] == approval_id), None)
        if approval is None:
            return None
        approval["outcome"] = outcome
        write_json(self.approvals_path, approvals)
        return approval

    def resolve(self, approval_id: str, decision: str, decided_by: str = "you", option: str = "") -> dict:
        """`option`: a second way to approve that the server put on the card itself (its payload's `options`, e.g. a
        desk merge's "allow_sites", DECISIONS 222). Only the owner's own press carries one (decided_by "you…"): the
        charter and a job's cover never do."""
        if decision not in ("approve", "reject"):
            raise ValueError("decision must be approve or reject")
        approvals = self.approvals()
        approval = next((a for a in approvals if a["id"] == approval_id), None)
        if approval is None:
            raise KeyError(approval_id)
        if approval["status"] != "pending":
            return approval  # Idempotent: a repeated click changes nothing.
        if option:
            payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
            if decision != "approve" or not decided_by.startswith("you") or option not in (payload.get("options") or ()):
                raise ValueError("that isn't one of this request's ways to approve")
            approval["option"] = option
        on_approve, on_reject = self.handlers.get(approval["kind"], (None, None))
        approval["decided_at"] = now()
        approval["decided_by"] = decided_by
        if decision == "reject":
            approval["status"] = "rejected"
            if on_reject:
                try:
                    on_reject(approval)
                except Exception as error:  # Rejecting always succeeds; tidying up is best effort.
                    approval["cleanup_error"] = str(error)
        elif on_approve is None:
            approval["status"] = "failed"
            approval["error"] = f"Nothing in this server can act on a {approval['kind']} approval."
        elif self._only_suggested(approval):
            # Suggest: nothing is carried out. The request stays, so approving it works once the level is raised.
            del approval["decided_at"], approval["decided_by"]
            approval.pop("option", None)
            requester = self.get(approval["requested_by"])
            label = self.capabilities[self._capability_of(approval)]["label"]
            approval["error"] = (f"{requester.name if requester else 'It'} may only suggest this (“{label}” is set to "
                                 "Suggest). To let it go ahead, raise that to Do with my OK on the Permissions page, "
                                 "then approve again.")
        else:
            try:
                on_approve(approval)
                approval["status"] = "approved"
                approval.pop("error", None)  # a reason from an earlier "not yet" no longer applies
            except RetryLater as error:
                # Not yet: the request stays waiting, with the reason, for the user to try again.
                del approval["decided_at"], approval["decided_by"]
                approval.pop("option", None)
                approval["error"] = str(error)
            except ProposalError as error:
                # The world changed since the request (e.g. the charter narrowed); nothing happens.
                approval["status"] = "failed"
                approval["error"] = str(error)
        if decided_by == "charter" and approval["status"] == "approved":
            approval["report_id"] = self._report(approval)  # "Do and tell me": it acted, so the user is told
        write_json(self.approvals_path, approvals)
        self._tell(approval)
        return approval

    def _only_suggested(self, approval: dict) -> bool:
        """Whether the requester may only suggest this kind of request now (its level is Suggest)."""
        capability = self._capability_of(approval)
        requester = self.get(approval.get("requested_by", ""))
        return bool(capability and requester and self.decide(requester, capability).outcome == "suggest")

    def _report(self, approval: dict) -> str:
        """The report for an act the charter let a contractor take on its own, in plain words from the record: to the
        user's inbox, the "while you were away" digest and the contractor's chat (reports.py). Returns its id."""
        requester = self.get(approval["requested_by"])
        name = requester.name if requester else approval["requested_by"]
        capability = self._capability_of(approval) or ""
        label = self.capabilities.get(capability, {}).get("label", capability or "its reading")
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        why = f"you set “{label}” to Do and tell me"
        asker = self.get(str(payload.get("asked_by") or "")) if payload.get("asked_by") else None
        asked = f", asked by {asker.name}," if asker else ""
        if approval["kind"] == "task.start":
            text = (f"{name} started “{payload.get('title', '')}” on its own{asked} ({why}), with a budget of "
                    f"${float(payload.get('budget_usd') or 0):.2f}. Applying the change follows “Applies its small "
                    "world changes”; Stop is on the Work tab.")
        elif approval["kind"] == JOB and payload.get("steps"):  # a job across agents (jobs.py, DECISIONS 169)
            text = (f"{name} started the job “{payload.get('title', '')}” across {len(payload['steps'])} steps on its "
                    "own: each step's agent may do its part on its own (its level is Do and tell me). Each step runs "
                    "as that agent's own job; you can stop it on the Jobs board.")
        elif approval["kind"] == JOB:
            text = (f"{name} started the job “{payload.get('title', '')}” on its own{asked} ("
                    + (why if capability else "it only reads, with what you let it read on its own")
                    + "). It runs to an outcome within its limits; you can stop it on the Jobs board.")
        elif approval["kind"] == "contractor.create":
            text = f"{name} created {payload.get('name', 'a contractor')}, {payload.get('role', '')}, on its own ({why})."
        else:
            text = f"{name} went ahead on its own ({why}): {approval['summary']}."
        try:
            return reports.post(approval["requested_by"], capability, text, approval_id=approval["id"])
        except OSError:  # a report that couldn't be written never undoes the act; the approval still records it
            logging.getLogger("agora").exception("posting a report failed")
            return ""

    def _create(self, approval: dict) -> None:
        payload = approval["payload"]
        requester = self.get(approval["requested_by"])
        if requester is None:
            raise ProposalError("The contractor that proposed this no longer exists.")
        if not self.active(requester, CREATE):
            raise ProposalError(f"{requester.name} no longer holds {CREATE}.")
        # Re-check against the charter as it is now, with the exact approved payload.
        self._validate_draft(requester, {**payload})
        registry = _read(self.registry_path, [])
        # A plot of the commons each (slot n stands on the n-th free plot), except an agent homed in a building of its
        # own (DECISIONS 187): it takes no plot, and its slot counts from HOMED_SLOTS (its accent's place).
        home = payload.get("home", "")
        used = {r["slot"] for r in registry}
        first = HOMED_SLOTS if home else 0
        slot = next(i for i in range(first, first + len(registry) + 1) if i not in used)
        registry.append({
            "id": payload["id"], "name": payload["name"], "role": payload["role"],
            "description": payload["description"], "persona": payload["persona"],
            "grants": {c: "tell" for c in payload["capabilities"]},  # levels (v1 wrote "allow")
            "accent": CREATED_ACCENTS[slot % len(CREATED_ACCENTS)], "slot": slot,
            "created_by": requester.id, "approval_id": approval["id"], "approved_at": approval["decided_at"],
            **({"home": home} if home else {}),
        })
        write_json(self.registry_path, registry)
        self.reload()

    def add_desk_agent(self, record: dict) -> Contractor:
        """A project desk's agent (projects.ProjectAdds._approve, DECISIONS 176), called only as the owner's approval of
        a project.add card is carried out: appended to the created contractors with exactly the levels and budget the
        card showed, reporting to Genesis. Only the desk capabilities are taken (projects.DESK_GRANTS)."""
        from .projects import DESK_GRANTS
        if record["id"] in self.contractors or record["id"] in ("commons", ROOT, "user"):
            raise ProposalError(f"There's already a contractor called {record['id']}.")
        levels = {c: level for c, level in record["grants"].items()
                  if c in DESK_GRANTS and c in self.capabilities and level in LEVELS}
        registry = _read(self.registry_path, [])
        used = {r["slot"] for r in registry}
        slot = next(i for i in range(len(registry) + 1) if i not in used)
        registry.append({
            "id": record["id"], "name": record["name"], "role": record["role"],
            "description": record["description"], "persona": record["persona"], "grants": levels,
            "accent": CREATED_ACCENTS[slot % len(CREATED_ACCENTS)], "slot": slot, "created_by": RIGHT_HAND,
            "approval_id": record.get("approval_id", ""), "approved_at": now(),
            "budget": check_budget(record.get("budget") or {}, "a desk's budget"), "desk": record.get("desk", ""),
        })
        write_json(self.registry_path, registry)
        self.reload()
        return self.contractors[record["id"]]

    # ---- views ---------------------------------------------------------------

    def snapshot(self) -> dict:
        """Everything the world needs to draw the charter; the same data enforcement uses."""
        return {
            # v2: each contractor's levels, what it may hold and its budget; grants stay the modes enforced
            # ("allow", "ask", "suggest"), so a world that reads only those keeps working.
            "schema_version": SCHEMA_VERSION, "charter_file_version": self.source_version,
            "levels": list(LEVELS), "always_ask_risks": list(ALWAYS_ASK_RISKS),
            "ask_built_risks": list(ASK_BUILT_RISKS),
            "capabilities": list(self.capabilities.values()),
            "delegation": self.delegation,
            "org": {"root": ROOT, "right_hand": RIGHT_HAND, "lines": dict(self.org)},
            "contractors": [{
                "id": c.id, "name": c.name, "role": c.role, "description": c.description,
                "accent": c.accent, "home_place_id": c.home_place_id, "origin": c.origin,
                "style": c.style, "slot": c.slot, "created_by": c.created_by,
                "approved_at": c.approved_at, "grants": c.grants, "reports_to": c.reports_to,
                "levels": c.levels, "held": list(c.held), "budget": budgets.limits(c.id) if c.desk else c.budget,
                # Where a desk agent's budget is set instead of the Permissions page (DECISIONS 216).
                **({"budget_set_in": budgets.where(c.id)} if c.desk else {}),
                # The Permissions page's autonomy presets (DECISIONS 168): each preset's levels, and the one in use.
                "presets": self.preset_levels(c), "preset": self.preset_of(c),
            } for c in self.contractors.values()],
            "preset_names": list(PRESETS),
        }

    def approvals_snapshot(self, limit: int = 20) -> dict:
        """The newest `limit` approvals plus every waiting one, newest first: a busy day of auto-decided
        cards must never push a card the owner still has to decide out of the list (DECISIONS 220)."""
        items = self.approvals()
        cut = max(0, len(items) - limit)
        kept = [a for a in items[:cut] if a["status"] == "pending"] + items[cut:]
        return {
            "pending": sum(a["status"] == "pending" for a in items),
            "items": list(reversed(kept)),
        }
