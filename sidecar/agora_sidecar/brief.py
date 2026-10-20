"""The morning brief: once a day, at a time the user picks, Genesis texts where things stand. A part of the phone line
(relay.py), so it goes only to the paired chat, in Genesis' name, under the same pairing and hourly rules.

What it says comes from the records alone, filled into fixed words: no model is called and nothing costs anything.
- the requests waiting for the user (who asks, and the request's summary as the approvals page shows it);
- how many questions wait for the user's answer, and who asked (never a question's text);
- what couldn't run since the last brief, first: Claude Code, the Agora server off, the plan's limit (away.py's
  health, the same records the coming-back page reads);
- the jobs that changed since the last brief, one per request, its status and repeat attempts folded, as the
  coming-back page groups them (away.job_rows(); a private lane's without its title); then the tasks of no job that
  started, finished, merged or stopped;
- today's important mail: senders and subjects only, made unclickable where they hold an unknown link (defang());
  or that the mail desk couldn't read the inbox, and why;
- how far the repository is ahead of or behind GitHub, as of the last check (when publish.py is there and checked),
  after how many commits the Mason's settled merges published on their own since the last brief (DECISIONS 272);
- what was spent since the last brief.
A source that isn't there is left out; one that failed says so. No line is invented.

When (relay.json "brief": {"on", "at": "HH:MM"} in local time, default on at 08:00; the world's Phone section):
- once a local day, at or after `at`, whether or not a world is open (a brief is not a notice);
- inside quiet hours it waits for their end (unless the user is texting Genesis right then: relay.hushed());
- a Mac asleep at `at` sends it at the first check after waking, until the deadline (noon, or `at` + 2 h for a time of
  10:00 or later); after that the day is skipped, and the record says why ("late", "quiet", "unpaired" or "off");
- a delivery that didn't go stays due, so the next check tries again;
- the day it went (or was skipped) is kept in telegram.json under "brief", so a restart never sends it twice.
"""
from __future__ import annotations

import logging
from datetime import date, datetime, time as clock_time, timedelta, timezone
from typing import Callable

from . import away as away_records
from .relay import _CLOCK, defang, esc, minutes, money, one_line

log = logging.getLogger("agora")

DEFAULT = {"on": True, "at": "08:00"}
NOON = clock_time(12, 0)
LATE_FROM = clock_time(10, 0)  # a brief set at this time or later may catch up for two hours instead of until noon
CATCH_UP = timedelta(hours=2)
MAX_WINDOW = timedelta(days=3)
MAX_CHARS = 3900  # Telegram's limit is 4096
RETRY = 60.0  # seconds before a brief that didn't go is set out and tried again
LISTED = 3
SKIPS = ("late", "quiet", "unpaired", "off")


def settings_of(value: object) -> dict:
    """relay.json's "brief", normalized: {"on": bool, "at": "HH:MM"}."""
    value = value if isinstance(value, dict) else {}
    on, at = value.get("on"), value.get("at")
    return {"on": on if isinstance(on, bool) else DEFAULT["on"],
            "at": at if isinstance(at, str) and _CLOCK.fullmatch(at) else DEFAULT["at"]}


def changed(current: dict, change: object) -> dict:
    """The world's {"on"?, "at"?} applied to the current settings; anything else is ignored."""
    result = settings_of(current)
    if isinstance(change, dict):
        if isinstance(change.get("on"), bool):
            result["on"] = change["on"]
        if isinstance(change.get("at"), str) and _CLOCK.fullmatch(change["at"]):
            result["at"] = change["at"]
    return result


def deadline_of(at: clock_time) -> clock_time:
    """Until when a brief that hasn't gone (a sleeping Mac, quiet hours) still goes that day."""
    if at < LATE_FROM:
        return NOON
    later = at.hour * 60 + at.minute + CATCH_UP.seconds // 60
    return clock_time(later // 60, later % 60) if later < 24 * 60 else clock_time.max  # the day's end, not past it


def in_quiet(hours: dict | None, minute: int) -> bool:
    if not hours:
        return False
    start, end = minutes(hours["start"]), minutes(hours["end"])
    return start <= minute < end if start < end else (minute >= start or minute < end)


def day_name(when: date, today: date) -> str:
    """"today", "yesterday", or "Tuesday 29 Sep"."""
    if when == today:
        return "today"
    if when == today - timedelta(days=1):
        return "yesterday"
    return f"{when:%A} {when.day} {when:%b}"


def quote(text: object, limit: int) -> str:
    """A title or subject in quotation marks: bounded, escaped, unknown links unclickable."""
    return f"“{defang(one_line(text, limit))}”"


def plural(count: int, word: str) -> str:
    return f"{count} {word}{'' if count == 1 else 's'}"


# A job's one status (jobs.status_of) as the brief says it.
JOB_WORDS = {"needs_you": "needs you", "working": "working", "checking": "being checked", "paused": "paused",
             "queued": "queued", "done": "done", "check_failed": "didn't pass its check", "failed": "didn't finish",
             "stopped": "stopped"}


def clock_of(at: object) -> str:
    when = away_records.parse(at)
    return when.astimezone().strftime("%H:%M") if when else ""


def health_words(entry: dict) -> str:
    """One thing that couldn't run, with when: "Claude Code 02:10–03:05 (sign in again: claude auth login)"."""
    start, end = clock_of(entry.get("from")), clock_of(entry.get("to"))
    if entry.get("now"):
        span = f"since {start}" if start else "now"
        if end:
            span += f", until {end}"
    else:
        span = f"{start}–{end}" if start and end and start != end else (f"at {start}" if start else "")
    kind = entry.get("kind")
    if kind == "claude_code":
        back = clock_of(entry.get("back"))
        fix = " (sign in again: claude auth login)" if "Sign in" in str(entry.get("clears", "")) else ""
        return f"Claude Code {span}{fix}".strip() + (f", ran again at {back}" if back else "")
    if kind == "server_off":
        return f"the Hyprtown server was off {span}".strip()
    if kind == "paused":
        return f"the computer slept {span}".strip()
    if kind == "plan_limit":
        return f"work waited on your Claude plan's limit {span}".strip()
    return ""


class Brief:
    """The morning brief, a relay part (key "brief", order 50). `repo_status` and `waiting_questions` are callables
    the server hands in (publish.py's and questions.py's, when those are there); `clock` gives seconds like the
    relay's (local time is read from it)."""
    key = "brief"
    order = 50

    def __init__(self, relay, *, runs, charter, mail, away=None,
                 repo_status: Callable[[], dict | None] | None = None,
                 waiting_questions: Callable[[], list] | None = None,
                 jobs: Callable[[], list] | None = None,
                 clock: Callable[[], float] | None = None) -> None:
        self.relay = relay
        self.runs = runs
        self.charter = charter
        self.mail = mail  # mail.MailDesk
        self.away = away  # away.Away: the gaps when the server was off
        self.repo_status = repo_status or (lambda: None)
        self.waiting_questions = waiting_questions or (lambda: [])
        self.jobs = jobs or (lambda: [])  # jobs.json's records (jobs.Jobs.items)
        self.clock = clock or relay.clock
        self.last_date = ""
        self.last_at = ""
        self.skipped = ""
        self.sending = False
        self.retry_at = 0.0  # after a delivery that didn't go (relay clock seconds)
        self.unsure = ""  # a day whose brief may have gone though its sending failed: never risk a second one

    # ---- the part ----------------------------------------------------------------------------------------------------

    def settings(self) -> dict:
        return settings_of(self.relay.settings.get("brief"))

    def load(self, saved: dict) -> None:
        day, at, skipped = saved.get("last_date"), saved.get("last_at"), saved.get("skipped")
        self.last_date = day if isinstance(day, str) and len(day) == 10 else ""
        self.last_at = at if isinstance(at, str) and away_records.parse(at) else ""
        self.skipped = skipped if skipped in SKIPS else ""

    def dump(self) -> dict:
        return {"last_date": self.last_date, "last_at": self.last_at, "skipped": self.skipped}

    def snapshot(self) -> dict:
        return {**self.settings(), "last_date": self.last_date, "skipped": self.skipped}

    async def run(self) -> None:
        return

    async def on_message(self, message: dict, text: str) -> bool:
        return False

    async def on_press(self, query: dict, data: str, callback_id: str) -> bool:
        return False

    def forget_chat(self) -> None:
        return  # what was sent stays sent: a new pairing doesn't make today's brief due again

    # ---- when --------------------------------------------------------------------------------------------------------

    def local_now(self) -> datetime:
        return datetime.fromtimestamp(self.clock())

    def due(self, now_local: datetime) -> str:
        """"send", "wait" (quiet hours, or no phone to send to yet), "skip" (past the deadline) or "" (not today, or
        not yet). Pure apart from the relay's state; tests drive it with a clock."""
        settings = self.settings()
        if not settings["on"] or now_local.date().isoformat() in (self.last_date, self.unsure):
            return ""
        at = datetime.strptime(settings["at"], "%H:%M").time()
        moment = now_local.time()
        if moment < at:
            return ""
        if moment >= deadline_of(at):
            return "skip"
        if self.relay.hushed() or not self.relay.can_send():
            return "wait"
        return "send"

    def skip_reason(self) -> str:
        if self.relay.messenger() is None:
            return "off"
        if self.relay.chat is None or self.relay.bot is None:
            return "unpaired"
        at = datetime.strptime(self.settings()["at"], "%H:%M").time()
        end = deadline_of(at)
        hours = self.relay.settings.get("quiet_hours")
        window = range(at.hour * 60 + at.minute, end.hour * 60 + end.minute + (1 if end.second or end.microsecond else 0))
        return "quiet" if window and all(in_quiet(hours, minute) for minute in window) else "late"

    async def tick(self) -> None:
        if self.sending:
            return
        now_local = self.local_now()
        verdict = self.due(now_local)
        today = now_local.date().isoformat()
        if verdict == "skip":
            self.last_date, self.skipped = today, self.skip_reason()
            log.info("phone: no morning brief today (%s)", self.skipped)
            self.relay.save()
        elif verdict == "send" and self.clock() >= self.retry_at:
            self.sending = True
            try:
                text = self.compose(now_local)
                try:
                    went = await self.relay.deliver(text, "Morning brief")
                except Exception:
                    # Telegram may have taken it before this failed (the record not written): never twice a day.
                    self.unsure = today
                    raise
                if not went:
                    self.retry_at = self.clock() + RETRY  # stays due; the reason is the relay's `problem`
                    return
                self.last_date, self.skipped = today, ""
                self.last_at = away_records.iso(now_local.astimezone(timezone.utc))
                log.info("phone: the morning brief went")
                self.relay.save()
            finally:
                self.sending = False

    # ---- what it says ------------------------------------------------------------------------------------------------

    def window(self, now_local: datetime) -> tuple[datetime, datetime]:
        until = now_local.astimezone(timezone.utc).replace(microsecond=0)
        since = away_records.parse(self.last_at) or until - timedelta(hours=24)
        return max(since, until - MAX_WINDOW), until

    def since_words(self, now_local: datetime) -> str:
        """What the window starts from, in words: the last brief, unless that was longer ago than the window."""
        last = away_records.parse(self.last_at)
        if last is None:
            return "this time yesterday"
        since, _ = self.window(now_local)
        return "the last brief" if since <= last else "three days ago"

    def compose(self, now_local: datetime | None = None) -> str:
        """The brief, from records: every value escaped and bounded, the whole within MAX_CHARS."""
        now_local = now_local or self.local_now()
        since, until = self.window(now_local)
        today = now_local.date()
        approvals = [a for a in self.charter.approvals() if isinstance(a, dict)]
        lines = [line for line in (
            self._safely(self.health_line, since, until),
            self._safely(self.waiting_line, approvals),
            self._safely(self.questions_line),
            *self._safely(self.work_lines, since, until, approvals, default=[]),
            self._safely(self.mail_line, today),
            self._safely(self.repo_line, today, since, until),
            self._safely(self.spend_line, since, until, approvals, self.since_words(now_local)),
        ) if line]
        if not lines:
            lines = [f"Nothing new since {self.since_words(now_local)}."]
        head = "<b>Good morning. Here's where things stand:</b>"
        tail = self.relay.signature()
        kept: list[str] = []
        room = MAX_CHARS - len(head) - len(tail) - 2
        for line in lines:
            if len(line) + 1 > room:
                kept.append("… and more in Hyprtown.")
                break
            kept.append(line)
            room -= len(line) + 1
        return "\n".join([head, *kept, tail])

    def _safely(self, part: Callable, *args, default=""):
        """A source that fails is left out, never the reason the brief doesn't go."""
        try:
            return part(*args)
        except Exception:
            log.exception("phone: a line of the morning brief failed (%s)", part.__name__)
            return default

    def name(self, contractor_id: object) -> str:
        return self.relay.name(str(contractor_id or ""))

    def waiting_line(self, approvals: list[dict]) -> str:
        pending = [a for a in approvals if a.get("status") == "pending"]
        if not pending:
            return ""
        shown = [f"{esc(self.name(a.get('requested_by')))}: {defang(one_line(a.get('summary', ''), 80))}"
                 for a in pending[:LISTED]]
        more = f" · +{len(pending) - LISTED} more" if len(pending) > LISTED else ""
        return f"Waiting for you: {len(pending)} — " + " · ".join(shown) + more

    def questions_line(self) -> str:
        waiting = [q for q in (self.waiting_questions() or []) if isinstance(q, dict)]
        if not waiting:
            return ""
        askers = list(dict.fromkeys(self.name(q.get("asker")) for q in waiting))
        return (f"Questions waiting for your answer: {len(waiting)} (from {esc(', '.join(askers))}; answer in the "
                "town or on the question's message)")

    def health_line(self, since: datetime, until: datetime) -> str:
        """What couldn't run in the window, and for how long (the phone is left out: this brief reached it)."""
        if self.away is None:
            return ""
        entries = away_records.gap_health(self.away.presence.gaps_between(since, until)) + self.away.health(since, until)
        said = [words for words in map(health_words, entries) if words]
        return "Couldn't run: " + " · ".join(said) if said else ""

    def job_line(self, rows: list[dict]) -> str:
        """One entry per request: who, what (a private lane's without its words), where it stands, and how many tries."""
        from .jobs import private_step_words, project_words
        if not rows:
            return ""
        shown = []
        for row in rows[:LISTED + 2]:
            what = quote(row.get("title"), 60)
            if row.get("steps"):  # a job across agents with a private step: named by that step, as jobs.py does
                what = f"a job across agents with {esc(private_step_words(row['steps']))}"
            elif row.get("private"):
                what = f"a job on {esc(project_words(row['agent_id']))}"
            tries = f" ({row['tries']} tries)" if row.get("tries", 1) > 1 else ""
            state = JOB_WORDS.get(str((row.get("status") or {}).get("state", "")), "changed")
            shown.append(f"{esc(self.name(row.get('agent_id')))}: {what} {state}{tries}")
        more = f" · +{len(rows) - len(shown)} more" if len(rows) > len(shown) else ""
        return f"Jobs: {len(rows)} — " + " · ".join(shown) + more

    def work_lines(self, since: datetime, until: datetime, approvals: list[dict]) -> list[str]:
        rows, owner = away_records.job_rows(self.jobs(), since, until)
        # A job's runs are told with its job; the runs of no job as before.
        items = [item for item in away_records.run_items(list(self.runs.snapshots.values()), self.runs.folder, since,
                                                        until) if item.get("id") not in owner]
        reviewing = {str((a.get("payload") or {}).get("run_id", "")) for a in approvals
                     if a.get("kind") == "task.merge" and a.get("status") == "pending" and isinstance(a.get("payload"), dict)}
        by_who: dict[str, dict[str, list[str]]] = {}
        for item in items:
            groups = by_who.setdefault(item.get("contractor_id", ""), {})
            title = quote(item.get("title", ""), 60)
            if item.get("merge") == "merged":
                groups.setdefault("merged", []).append(title)
            elif item.get("ended") in ("failed", "interrupted", "cancelled"):
                groups.setdefault("stopped", []).append(title)
            elif item.get("review") or item.get("id") in reviewing:
                waiting = " (waiting for your review)" if item.get("id") in reviewing else ""
                groups.setdefault("finished", []).append(title + waiting)
            elif item.get("ended") == "completed":
                groups.setdefault("ended", []).append(title)
            elif item.get("status") == "running":
                groups.setdefault("working", []).append(title)
        lines = []
        for who, groups in by_who.items():
            said = []
            for key, words in (("finished", "finished"), ("merged", "merged"), ("working", "working on"),
                               ("ended", "finished without a change")):
                titles = groups.get(key, [])
                if titles:
                    listed = ", ".join(titles[:LISTED]) + (f" +{len(titles) - LISTED} more" if len(titles) > LISTED else "")
                    said.append(f"{words} {listed}")
            if groups.get("stopped"):
                said.append(f"{len(groups['stopped'])} stopped")
            if said:
                lines.append(f"{esc(self.name(who))}: " + "; ".join(said))
        return [line for line in [self.job_line(rows)] if line] + lines

    def mail_line(self, today: date) -> str:
        if self.mail is None:
            return ""
        status = self.mail.status()
        state = status.get("state")
        if state in ("off", "not_set_up"):
            return ""
        if state in ("no_password", "failed") or status.get("paused"):
            detail = one_line(status.get("detail") or "the last check failed", 160)
            return f"Mail: not read ({esc(detail)})"
        checked = away_records.parse(status.get("checked_at"))
        if state not in ("ready", "checking", "tidying") or checked is None:
            return ""
        checked = checked.astimezone()
        sample = " (a made-up sample mailbox)" if status.get("sample") else ""
        if checked.date() != today:
            return f"Mail: not read yet today (last read {day_name(checked.date(), today)} {checked:%H:%M}){sample}."
        important = []
        for record in self.mail.inbox(2):
            received = away_records.parse(record.get("received_at"))
            if record.get("category") == "important" and received and received.astimezone().date() == today:
                important.append(record)
        if not important:
            return f"Mail: nothing important today, as of {checked:%H:%M}{sample}."
        shown = [f"{defang(one_line(r.get('from') or r.get('address') or 'someone', 40))} "
                 f"({defang(one_line(r.get('subject') or '(no subject)', 60))})" for r in important[:LISTED]]
        more = f" · +{len(important) - LISTED} more" if len(important) > LISTED else ""
        return f"Mail: {len(important)} important today{sample} — " + " · ".join(shown) + more

    def repo_line(self, today: date, since: datetime | None = None, until: datetime | None = None) -> str:
        status = self.repo_status()
        if not isinstance(status, dict) or status.get("state") != "ready" or not status.get("fetched_at"):
            return ""
        # What the Mason's settled merges published on their own in the window (publish.py's records, DECISIONS 272).
        published = 0
        for push in (status.get("published") or []) if since is not None and until is not None else []:
            at = away_records.parse(push.get("at")) if isinstance(push, dict) else None
            if at is not None and since <= at < until and isinstance(push.get("commits"), int):
                published += push["commits"]
        own = f"{plural(published, 'commit')} published on their own; " if published else ""
        ahead, behind = status.get("ahead"), status.get("behind")
        if not (isinstance(ahead, int) and isinstance(behind, int)):
            return ""
        branch = esc(one_line(status.get("branch") or "main", 40))
        if ahead and behind:
            words = f"{branch} and GitHub have both moved on ({plural(ahead, 'commit')} here, {plural(behind, 'commit')} there)"
        elif ahead:
            words = f"{branch} is {plural(ahead, 'commit')} ahead of GitHub (not published)"
        elif behind:
            words = f"GitHub is {plural(behind, 'commit')} ahead of your {branch}"
        else:
            words = f"{branch} matches GitHub"
        at = away_records.parse(status.get("fetched_at"))
        at = at.astimezone() if at else None
        day = "" if at is None or at.date() == today else day_name(at.date(), today) + " "
        when = f", as of {day}{at:%H:%M}" if at else ""
        sample = " (offline test)" if status.get("sample") else ""
        # A later check that couldn't reach GitHub leaves the last fetch's view: say that it is the last one known.
        failed = "; GitHub couldn't be reached since" if status.get("fetch_error") else ""
        return f"GitHub: {own}{words}{when}{failed}{sample}"

    def spend_line(self, since: datetime, until: datetime, approvals: list[dict], since_words: str) -> str:
        gaps = self.away.presence.gaps_between(since, until) if self.away is not None else []
        digest = away_records.digest(since, until, list(self.runs.snapshots.values()), self.runs.folder, approvals,
                                     gaps)
        spend = digest.get("spend") if digest else None
        if not isinstance(spend, dict) or not spend.get("usd"):
            return ""
        parts = [(label, spend.get(key)) for label, key in (("tasks", "tasks_usd"), ("conversations", "chat_usd"),
                                                            ("Genesis", "genesis_usd"))]
        shown = [f"{label} {money(value)}" for label, value in parts
                 if isinstance(value, (int, float)) and not isinstance(value, bool) and value >= 0.005]
        return f"Spent since {since_words}: {money(spend['usd'])}" + (f" ({', '.join(shown)})" if shown else "")
