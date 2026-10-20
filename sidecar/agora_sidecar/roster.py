"""What Genesis knows of the whole agora: its structure, never its conversations.

The status is read from four records and nothing else:
- the charter: each contractor's name, role, description, home, origin and grants (not its persona);
- the run snapshots (runs.py): what each run is doing or how it ended, its lead, helpers and spend;
- the approvals: who asks the user for what, by their one-line summaries (never a payload: a brief, a draft);
- the spend ledgers: what conversations and tasks cost today.

`Roster.facts()` is the only code here that reads them. It copies a whitelist of fields into the small records
below and cuts every piece of free text to a fixed length, so nothing after it has a field that could hold a
transcript, a notebook, or a plan, diff or report beyond its title and one summary line. Nothing here opens
a contractor's own folder (store.py), where its conversation and notebook live.

Genesis reads it through the agora_status tool and a one-line summary in its context, both only with the charter's
agora.status. Nothing here calls a model or runs in the background.
"""
from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import date, datetime

from . import oversight, spend
from .charter import ALLOW_ONLY, ROOT, Charter, Contractor

SUMMARY = 160  # a report's summary line, why a request waits
DESCRIPTION = 200  # a contractor's description from the directory, with it in focus
DETAIL = 300  # why a run failed, with one contractor or run in focus
BRIEFLY = 110  # each of those in the overview, which stays a few hundred tokens
RECENT = 10  # finished runs in the overview
MINE = 5  # finished runs of the contractor in focus
REPORTS = 3  # the latest report summaries of a run
WAITING = 6  # waiting requests listed in the context line, each with its id and where it can be decided
# The world's words for the same states (scripts/ui/records.gd), so Genesis and the panels agree.
HELPER_WORDS = {"arriving": "on the way", "thinking": "thinking", "working": "working", "waiting": "waiting",
                "needs_you": "needs the user", "done": "done", "failed": "failed", "returning": "delivering",
                "gone": "finished"}
RUN_WORDS = {"running": "in progress", "completed": "finished", "cancelled": "cancelled",
             "interrupted": "interrupted", "failed": "failed"}
MERGE_WORDS = {"merged": "merged", "rejected": "rejected by the user", "failed": "could not be merged"}
EVERYONE = ("", "everyone", "everybody", "agora", "hyprtown", "all", "things", "it")  # a focus that means the whole agora


# ---- the records Genesis may see ------------------------------------------------------------------------------

@dataclass(frozen=True)
class Member:
    """A contractor, as the charter describes it."""
    id: str
    name: str
    role: str
    description: str
    home: str
    origin: str  # "founding", or who created it and when
    grants: tuple[str, ...]  # "Create contractors (asks the user first)"
    chat_today: str  # what conversations with it cost today, "" if none
    reports_to: str = ""  # "the user", or its manager's name (the org chart: a line grants nothing)


@dataclass(frozen=True)
class Helper:
    label: str
    state: str
    detail: str


@dataclass(frozen=True)
class Work:
    """One run, as its events left it."""
    id: str
    by: str  # the contractor's id
    title: str
    sample: bool  # scripted by the server: no agent did it
    state: str  # in progress, ready for the user's review, merged, failed, ...
    running: bool
    reviewing: bool  # finished, and its change waits for the user's review
    started: str
    finished: str
    updated: str
    lead: str
    helpers: tuple[Helper, ...]
    spent: str  # "$0.42 of $5.00"; "" for a sample
    detail: str  # why it failed, or what became of it
    reports: tuple[str, ...]  # the latest helper reports' titles and summary lines, oldest first
    checks: str
    change: str  # the summary of the change under review, and its size

    @property
    def current(self) -> bool:
        return self.running or self.reviewing


@dataclass(frozen=True)
class Request:
    """An approval waiting for the user."""
    by: str
    summary: str
    since: str
    waiting: str  # why it can't take effect yet, if it can't
    id: str = ""
    kind: str = ""  # its approval kind ("lab.merge", "board.extend", ...)
    age: str = ""  # how long it has waited: "3 h 10 min"
    where: str = ""  # where the owner can decide it: the world, the phone's buttons, a desktop confirmation (where_words)


@dataclass(frozen=True)
class Asked:
    """A question up the chart that isn't closed (questions.py). The text is the asker's words."""
    by: str
    text: str
    status: str  # "open" | "with_genesis" | "with_you"
    since: str


@dataclass(frozen=True)
class Facts:
    at: datetime
    members: tuple[Member, ...]
    work: tuple[Work, ...] | None  # newest first; None: this server keeps no runs
    requests: tuple[Request, ...]
    spend: str
    questions: tuple[Asked, ...] = ()  # oldest first

    def name(self, contractor_id: str) -> str:
        return next((m.name for m in self.members if m.id == contractor_id), contractor_id or "someone")


# ---- reading the records: the only place they are touched ---------------------------------------------------

def short(value: object, limit: int = SUMMARY) -> str:
    """Free text as one line of at most `limit` characters: whole sentences if they fill a third of it, else cut at
    a word, with an ellipsis."""
    if not isinstance(value, str):
        return ""
    text = " ".join(value.split())
    if len(text) <= limit:
        return text
    cut = text[: limit - 1]
    sentence = cut.rfind(". ")
    if sentence > limit // 3:
        return cut[: sentence + 1]
    space = cut.rfind(" ")
    if space > limit // 2:
        cut = cut[:space]
    return cut.rstrip(" ,;:.") + "…"


def moment(value: object) -> datetime | None:
    """A server time (UTC, ISO 8601) in local time."""
    if not isinstance(value, str) or not value:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed.astimezone() if parsed.tzinfo else None


def day_words(day: date, at: datetime) -> str:
    days = (at.date() - day).days
    if days <= 0:
        return "today"
    if days == 1:
        return "yesterday"
    return f"{day:%b} {day.day}" + (f" {day.year}" if day.year != at.year else "")


def when(value: object, at: datetime) -> str:
    """As people say it, in local time: "today 10:09", "yesterday 18:31", "Sep 28"."""
    local = moment(value)
    if local is None:
        return "at an unknown time"
    words = day_words(local.date(), at)
    return f"{words} {local:%H:%M}" if words in ("today", "yesterday") else words


def dollars(value: object) -> float:
    try:
        return float(value or 0)
    except (TypeError, ValueError):
        return 0.0


def plural(count: int, word: str, many: str = "") -> str:
    return f"{count} {word if count == 1 else many or word + 's'}"


def grant_words(charter: Charter, capability_id: str, mode: str) -> str:
    capability = charter.capabilities.get(capability_id, {})
    label = capability.get("label", capability_id)
    if capability.get("status") != "active":
        return f"{label} (granted, not built yet)"
    if capability_id in ALLOW_ONLY and mode != "allow":
        return f"{label} (set to ask, which isn't built, so unused)"
    how = {"allow": "on its own", "suggest": "may only suggest"}.get(mode, "asks the user first")
    return f"{label} ({how})"


def member(contractor: Contractor, charter: Charter, at: datetime) -> Member:
    place = charter.places.get(contractor.home_place_id, {})
    home = place.get("name") or ("the plaza" if contractor.home_place_id == "commons" else contractor.home_place_id)
    if place.get("workbenches"):
        home += f" ({plural(int(place['workbenches']), 'workbench', 'workbenches')})"
    origin = "founding"
    if contractor.origin == "created":
        creator = charter.get(contractor.created_by or "")
        origin = f"created by {creator.name if creator else contractor.created_by or 'someone'}"
        if contractor.approved_at:
            origin += f", approved {when(contractor.approved_at, at)}"
    today = spend.today(contractor.id)
    chat = f"${dollars(today['usd']):.2f} over {plural(int(today['turns']), 'turn')}" if today["turns"] else ""
    grants = tuple(grant_words(charter, capability, mode) for capability, mode in contractor.grants.items())
    manager = charter.reports_to(contractor.id) or ""
    boss = charter.get(manager)
    reports_to = "the user" if manager == ROOT else boss.name if boss else manager
    return Member(id=contractor.id, name=contractor.name, role=short(contractor.role, 80),
                  description=short(contractor.description, DESCRIPTION), home=home, origin=origin, grants=grants,
                  chat_today=chat, reports_to=reports_to)


def work(run: dict, at: datetime, cards: frozenset[str] = frozenset()) -> Work:
    """`cards`: the runs whose change has a merge card waiting for the owner."""
    status = str(run.get("status", ""))
    from .projects import LAB_PROJECT, entry as desk_entry, private_agent  # not at the top: projects.py reads the charter's files
    lab_run = run.get("source") == "lab" and run.get("project") in (None, "", LAB_PROJECT)
    desk = desk_entry(run.get("project")) if run.get("source") == "lab" and not lab_run else None
    if run.get("source") == "lab" and (lab_run or desk is None or (desk.get("readable") or {}).get("sensitive")
                                       or private_agent(run.get("contractor_id"))):
        # The Project Lab's tasks (lab_tasks.py): findings can name real people, so Genesis sees only
        # that the Lab lead is working and how it stands, never on what (plans/agent-comms.md's sensitivity note).
        # A desk whose data the owner marked sensitive (projects.py, DECISIONS 176) the same way, named by its project,
        # never its title; so is a desk this server no longer knows. Any other desk's runs read like the Mason's: title,
        # state, checks and change (jobs.private_work draws the same line).
        title = ("a task on the data project (its details stay in the Lab)" if lab_run else
                 f"a task on {desk['name'] if desk else run.get('project')} (its details stay at its desk)")
        return Work(id=str(run.get("id", "")), by=str(run.get("contractor_id", "")),
                    title=title, sample=False,
                    state=RUN_WORDS.get(status, status or "unknown"), running=status == "running", reviewing=False,
                    started=when(run.get("started_at"), at),
                    finished=when(run.get("finished_at"), at) if run.get("finished_at") else "",
                    updated=when(run.get("updated_at"), at), lead="", helpers=(), spent="", detail="", reports=(),
                    checks="", change="")
    task = run.get("source") in ("task", "lab")  # a desk's own runs, past the private ones above
    merge = run.get("merge") if isinstance(run.get("merge"), dict) else {}
    review = run.get("review") if isinstance(run.get("review"), dict) else {}
    state, detail, reviewing = RUN_WORDS.get(status, status or "unknown"), run.get("detail", ""), False
    applying = False
    if task and merge:  # what became of the change, as the world says it (records.gd run_status)
        state = MERGE_WORDS.get(merge.get("status"), str(merge.get("status", "unknown")))
        detail = merge.get("detail", "")
    elif task and review and status in ("completed", "interrupted") and (run.get("id") in cards or status != "completed"):
        state, detail, reviewing = "ready for the user's review", "", True
    elif task and review and status == "completed":
        # Its change is going in on its own (automerge.py: pictures, then the merge) with no card for the owner: still
        # under way, never "ready for the user's review" (16 Oct: Genesis said a job was done and waiting on the owner
        # while it was still being applied).
        state, detail, applying = "going in on its own (before-and-after pictures, then the merge)", "", True
    usage = run.get("usage") if isinstance(run.get("usage"), dict) else {}
    spent = ""
    if task and (usage.get("engine") or run.get("engine")) == "claude_code":
        # The owner's own Claude Code: no API credit spent; its turns count against their subscription.
        turns = int(dollars(usage.get("turns")))
        estimate = dollars(usage.get("estimate_usd"))
        spent = (f"not billed per token (Claude Code on your subscription, {plural(turns, 'turn')}"
                 + (f"; about ${estimate:.2f} at API prices, an estimate, not a charge)" if estimate else ")"))
    elif task:
        limit = dollars(usage.get("limit_usd", run.get("budget_usd")))
        spent = f"${dollars(usage.get('spent_usd')):.2f}" + (f" of ${limit:.2f}" if limit else "")
    lead = ""
    if status == "running":
        lead = str(run.get("lead_state", "")) + (f" ({short(run.get('lead_detail'), 80)})"
                                                 if run.get("lead_detail") else "")
    helpers = tuple(Helper(short(helper.get("label"), 24), HELPER_WORDS.get(helper.get("state"), "unknown"),
                           short(helper.get("detail"), 80))
                    for helper in run.get("helpers", []) if isinstance(helper, dict))
    reports = tuple(f"{short(item.get('title'), 40)}: {short(item.get('body'))}" for item in run.get("artifacts", [])
                    if isinstance(item, dict) and item.get("kind") == "report")[-REPORTS:]
    verdict = review.get("checks") if isinstance(review.get("checks"), dict) else {}
    checks = ("passed" if verdict.get("passed") else "failed") if verdict else ""
    if verdict.get("fake"):
        checks += " (offline stand-ins, not the real bake, smoke test and walk probe)"
    change = ""
    if review:
        stat = review.get("stat") if isinstance(review.get("stat"), dict) else {}
        change = f"{short(review.get('summary'))} ({plural(len(stat.get('files') or []), 'file')} changed)"
    return Work(id=str(run.get("id", "")), by=str(run.get("contractor_id", "")), title=short(run.get("title"), 80),
                sample=run.get("source") == "sample", state=state, running=status == "running" or applying, reviewing=reviewing,
                started=when(run.get("started_at"), at),
                finished=when(run.get("finished_at"), at) if run.get("finished_at") else "",
                updated=when(run.get("updated_at"), at), lead=lead, helpers=helpers, spent=spent,
                detail=short(detail, DETAIL), reports=reports, checks=checks, change=change)


def age_words(value: object, at: datetime) -> str:
    """How long ago, in a few words: "12 min", "3 h 10 min", "2 days"."""
    local = moment(value)
    if local is None:
        return "an unknown time"
    minutes = max(0, int((at - local).total_seconds() // 60))
    if minutes < 60:
        return f"{minutes} min"
    if minutes < 48 * 60:
        return f"{minutes // 60} h" + (f" {minutes % 60} min" if minutes % 60 else "")
    return plural(minutes // (24 * 60), "day")


def where_words(stakes: str = "", confirm: dict | None = None, *, paired: bool = False, phone_decides: bool = False,
                sent: dict | None = None, at: datetime | None = None, key: str = "") -> str:
    """Where the owner can decide a waiting request, from the server's own records: the world's Approvals page; a
    desktop confirmation when approving it hands over authority (outside.approval_stakes: `stakes` says why; `confirm`
    is outside.Confirmations.waiting(), an open one; `key`, the confirm key's name once it is set up, DECISIONS 272);
    the phone's buttons for the kinds the relay may decide (relay.Relay.decidable), `sent` being the relay's record of
    the message, if one went."""
    at = at or datetime.now().astimezone()
    if stakes:
        words = (f"Approve in the world (Work) only opens a confirmation outside the game, because {stakes}: a "
                 + (f"desktop notification the owner confirms with {key}" if key else "desktop notification")
                 + ", or a page in the owner's own browser")
        if confirm:
            words += (f"; one is open now, until {when(confirm.get('expires_at'), at)}"
                      + (f" ({short(confirm.get('how'), 120)})" if confirm.get("how") else ""))
    else:
        words = "in the world (Work, or the asker's nameplate)"
    if not paired:
        return words + "; no phone is paired"
    went = bool(sent and sent.get("message_id"))
    if phone_decides:
        return words + "; or the phone's buttons" + (f" (sent {when(sent.get('sent_at'), at)})" if went else
                                                     " (not sent yet: it goes when the owner is away)")
    return words + "; the phone can't decide this kind" + (
        f" (it was announced there without buttons, {when(sent.get('sent_at'), at)})" if went else "")


def request(approval: dict, at: datetime, where=None) -> Request:
    by = str(approval.get("requested_by", ""))
    kind = str(approval.get("kind", ""))
    summary = short(approval.get("summary"), 120)
    from .jobs import private_work, project_words  # not at the top: jobs.py imports the agent, which imports this
    if private_work(by, "lab"):
        # The Lab's and a sensitive desk's requests: counts and states only outside their lane (jobs.PRIVATE).
        summary = f"a {kind or 'request'} on {project_words(by)} (its details stay at its desk)"
    try:
        place = where(approval) if where is not None else ""
    except Exception:  # what waits matters more than where; say it is unknown
        logging.getLogger("agora").exception("working out where a request can be decided failed")
        place = ""
    return Request(by=by, summary=summary, since=when(approval.get("requested_at"), at),
                   waiting=short(approval.get("error")), id=str(approval.get("id", "")), kind=kind,
                   age=age_words(approval.get("requested_at"), at), where=place)


def spend_line(runs: list[dict] | None, at: datetime) -> str:
    chat = spend.today("")
    words = (f"Spent today at list prices: conversations ${dollars(chat['all_usd']):.2f} over "
             f"{plural(int(chat['all_turns']), 'turn')}, ")
    if runs is None:
        words += "tasks unknown, "
    else:
        tasks = sum(dollars((run.get("usage") or {}).get("spent_usd")) for run in runs
                    if run.get("source") == "task" and (moment(run.get("started_at")) or at).date() == at.date())
        words += f"tasks ${tasks:.2f}, "
    genesis_usd = dollars(oversight.today()["spent"].get("oversight"))  # check-ins and questions (oversight.py)
    return words + f"Genesis' check-ins and questions ${genesis_usd:.2f}."


class Roster:
    """The agora's records, read for Genesis. It keeps the live objects and reads them only in facts()."""

    def __init__(self, charter: Charter, runs=None, questions=None) -> None:
        self.questions = questions  # questions.Questions: the ones not closed
        self.charter = charter
        self.runs = runs  # runs.Runs: its snapshots
        # (approval) -> where_words(): where the owner can decide it, set by the server (it knows the phone's and the
        # desktop's channels); without it, a request says only that it waits.
        self.where = None

    def facts(self, at: datetime | None = None) -> Facts:
        at = at or datetime.now().astimezone()
        charter = self.charter
        runs = None
        if self.runs is not None:
            # Newest first; runs started in the same second keep the order they began in.
            began = [run for run in self.runs.snapshots.values() if run.get("id") and run.get("status")]
            order = sorted(range(len(began)), key=lambda i: (str(began[i].get("started_at", "")), i), reverse=True)
            runs = [began[i] for i in order]
        # The runs whose change waits for the owner on a merge card: only those are "ready for the user's review".
        cards = frozenset(str((a.get("payload") or {}).get("run_id") or "") for a in charter.approvals()
                          if a.get("status") == "pending" and a.get("kind") in ("task.merge", "lab.merge"))
        return Facts(at=at, members=tuple(member(c, charter, at) for c in charter.contractors.values()),
                     work=None if runs is None else tuple(work(run, at, cards) for run in runs),
                     requests=tuple(request(a, at, self.where) for a in charter.approvals()
                                    if a.get("status") == "pending"),
                     spend=spend_line(runs, at),
                     questions=self._asked(at))

    def _asked(self, at: datetime) -> tuple[Asked, ...]:
        if self.questions is None:
            return ()
        return tuple(Asked(by=str(q.get("asker", "")), text=short(q.get("text"), 160), status=str(q.get("status")),
                           since=when(q.get("asked_at"), at))
                     for q in self.questions.items if q.get("status") in ("open", "with_genesis", "with_you"))

    def read(self, focus: object = "") -> tuple[str, bool]:
        """The agora_status tool: the overview, or one contractor or run in more detail. Returns (text, found)."""
        facts = self.facts()
        focus = focus if isinstance(focus, str) else ""
        key = " ".join(focus.split()).lower().removeprefix("the ")
        if key in EVERYONE:
            return overview(facts), True
        for m in facts.members:
            if key in (m.id, m.name.lower()):
                return member_view(facts, m), True
        for w in facts.work or ():
            if key == w.id.lower():
                return "\n".join(run_lines(facts, w)), True
        runs = ", ".join(w.id for w in (facts.work or ())[:5]) or "none"
        return (f"Nothing in Hyprtown is called “{short(focus, 60)}”. Contractors: "
                f"{', '.join(m.name for m in facts.members)}. Recent runs: {runs}.", False)

    def line(self) -> str:
        """One line for Genesis' context each turn: enough to answer in passing, and to know when to look."""
        return summary_line(self.facts())


# ---- saying it: these see only the records above ------------------------------------------------------------

def member_line(m: Member, brief: bool) -> str:
    named = m.name if m.id == m.name.lower() else f"{m.name} ({m.id})"
    description = short(m.description, BRIEFLY) if brief else m.description
    line = f"; reports to {m.reports_to}" if m.reports_to else ""
    return (f"{named}, {m.role}{line}; {m.origin}; home: {m.home}. {description} "
            f"May: {'; '.join(m.grants) or 'nothing beyond conversation'}.")


def helpers_text(helpers: tuple[Helper, ...], all_of_them: bool) -> str:
    shown = [h for h in helpers if all_of_them or h.state != "finished"]
    words = [f"{h.label} {h.state}" + (f" ({h.detail})" if h.detail and h.state != "finished" else "") for h in shown]
    if len(shown) < len(helpers):
        words.append(f"{len(helpers) - len(shown)} finished")
    return "; ".join(words) or "none yet"


def sample_note(w: Work) -> str:
    return " (a scripted sample)" if w.sample else ""


def now_line(facts: Facts, w: Work) -> str:
    who = facts.name(w.by)
    if w.reviewing:
        return f"{who}'s “{w.title}” ({w.id}) is finished and ready for the user's review."
    words = (f"{who}: “{w.title}” ({w.id}){sample_note(w)}, in progress since {w.started}; "
             f"lead {w.lead or 'unknown'}; helpers: {helpers_text(w.helpers, False)}")
    return words + (f"; {w.spent} spent." if w.spent else ".")


def outcome_line(facts: Facts, w: Work, brief: bool) -> str:
    """A finished run in a line. Briefly, a merge, a rejection or a sample says enough by itself; a failure says
    why."""
    detail = short(w.detail, BRIEFLY if brief else DETAIL)
    if brief and (w.sample or w.state in ("merged", "rejected by the user")):
        detail = ""
    return (f"{w.finished or w.started}: {facts.name(w.by)}'s “{w.title}” ({w.id}){sample_note(w)} {w.state}"
            + (f": {detail}" if detail else "") + ("" if detail.endswith((".", "…")) else "."))


def request_line(facts: Facts, r: Request, who: bool) -> str:
    return ((f"{facts.name(r.by)} asks: " if who else "") + f"{r.summary} ({r.since}"
            + (f", {r.id}, {r.kind}, waiting {r.age}" if r.id else "") + ")"
            + (f"; waiting because: {r.waiting}" if r.waiting else "")
            + (f"; decided: {r.where}" if r.where else ""))


def overview(facts: Facts) -> str:
    lines = [f"Hyprtown at {facts.at:%H:%M}, from the Hyprtown server's records: structure and summaries only, no "
             "conversations, notebooks or full reports.", "", "Contractors:"]
    lines += [f"- {member_line(m, True)}" for m in facts.members]
    lines.append("")
    if facts.work is None:
        lines.append("Work: unknown (this Hyprtown server keeps no run log).")
    else:
        current = [w for w in facts.work if w.current]
        lines.append("Work now:" if current else "Work now: nothing is running and no change waits for review.")
        lines += [f"- {now_line(facts, w)}" for w in current]
        done = [w for w in facts.work if not w.current][:RECENT]
        if done:
            lines += ["", "Recent outcomes, newest first:"] + [f"- {outcome_line(facts, w, True)}" for w in done]
    lines.append("")
    if facts.requests:
        lines.append(f"Waiting for the user's decision ({len(facts.requests)}):")
        lines += [f"- {request_line(facts, r, True)}" for r in facts.requests]
    else:
        lines.append("Waiting for the user's decision: nothing.")
    if facts.questions:
        lines.append("Questions up the chart:")
        lines += [f"- {facts.name(q.by)} asks: {q.text} ("
                  + ("waiting for the user" if q.status == "with_you" else "with you, Genesis") + f"; {q.since})"
                  for q in facts.questions]
    lines += ["", facts.spend]
    return "\n".join(lines)


def run_lines(facts: Facts, w: Work) -> list[str]:
    kind = "scripted sample" if w.sample else "task"
    lines = [f"“{w.title}” ({w.id}), {facts.name(w.by)}'s {kind}, started {w.started}: {w.state}"
             + (f" (last event {w.updated})." if w.running else ".")]
    if w.sample:
        lines.append("A scripted sample: no agent did this work and nothing in the repository changed.")
    if w.running:
        lines.append(f"Lead: {w.lead or 'unknown'}.")
    if w.helpers:
        lines.append(f"Helpers: {helpers_text(w.helpers, True)}.")
    if w.spent:
        lines.append(f"Spent: {w.spent}.")
    if w.reports:
        lines.append("Latest reports: " + " | ".join(w.reports))
    if w.checks:
        lines.append(f"Checks: {w.checks}.")
    if w.change:
        lines.append(f"The change: {w.change}.")
    if w.detail and not w.running:
        lines.append(f"What became of it: {w.detail}")
    return lines


def member_view(facts: Facts, m: Member) -> str:
    lines = [member_line(m, False)]
    if m.chat_today:
        lines.append(f"Conversations with {m.name} today cost {m.chat_today}; what was said is private to them.")
    if facts.work is None:
        lines.append("Work: unknown (this Hyprtown server keeps no run log).")
    else:
        mine = [w for w in facts.work if w.by == m.id]
        for w in mine:
            if w.current:
                lines += ["", "Now:"] + run_lines(facts, w)
        if not mine:
            lines.append("No runs recorded.")
        elif not any(w.current for w in mine):
            lines.append("Now: nothing in progress.")
        done = [w for w in mine if not w.current][:MINE]
        if done:
            lines += ["", "Recent outcomes, newest first:"] + [f"- {outcome_line(facts, w, False)}" for w in done]
    asks = [r for r in facts.requests if r.by == m.id]
    if asks:
        lines += ["", "Waiting for the user's decision:"] + [f"- {request_line(facts, r, False)}" for r in asks]
    return "\n".join(lines)


def summary_line(facts: Facts) -> str:
    parts = []
    if facts.work is None:
        parts.append("what is running is unknown here")
    else:
        running = [w for w in facts.work if w.running]
        parts += [f"{facts.name(w.by)} is working on “{w.title}”{sample_note(w)}"
                  + (f" ({w.spent} spent)" if w.spent else "") for w in running[:3]]
        if not running:
            parts.append("nothing is running")
    count = len(facts.requests)
    parts.append(f"{plural(count, 'request')} wait{'s' if count == 1 else ''} for the user (listed below)" if count
                 else "nothing waits for the user")
    asked = sum(1 for q in facts.questions if q.status == "with_you")
    if asked:
        parts[-1] += f", {plural(asked, 'question')} waiting for the user"
    latest = next((w for w in facts.work or () if not w.running), None)
    if latest:
        parts.append(f"latest outcome: {facts.name(latest.by)}'s “{latest.title}”{sample_note(latest)}, "
                     f"{latest.state}")
    line = "Hyprtown now: " + "; ".join(parts) + ". More with agora_status."
    if facts.requests:
        # Each card by its id, kind, age and where it can be decided (an id the owner can name, a channel that works),
        # so Genesis never calls a waiting card resolved or sends the owner to a button that can't decide it.
        shown = facts.requests[:WAITING]
        line += ("\nWaiting for the user's decision, as of this turn (read agora_status again before saying one was "
                 "decided or why a press did nothing):\n" + "\n".join(f"- {request_line(facts, r, True)}" for r in shown)
                 + (f"\n- and {len(facts.requests) - len(shown)} more (agora_status)"
                    if len(facts.requests) > len(shown) else ""))
    return line
