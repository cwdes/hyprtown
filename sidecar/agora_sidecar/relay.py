"""Genesis messages your phone: what needs you reaches you on Telegram while you're away from the world, and you can
approve or reject from there, merges included.

The hierarchy: contractors don't message the user. They ask (approvals) or report (notices), and Genesis, the holder
of user.notify, passes it on. What is sent is decided here, in code, never by a model:
- Messages are fixed templates filled from the Agora server's records, in Genesis' name, with no model call: who asks
  for what, the budget, the files a change touches with their counts, check results, cost, the "after" picture.
  Never a diff, code, a conversation or a notebook. Text a model wrote (a contractor's question, Genesis'
  notes, Genesis' replies to your texts) appears only where DECISIONS allow it, through quoted()/defang(): labelled as
  written by the model, escaped, with unknown links made unclickable.
- Only while the charter grants Genesis user.notify as "allow"; "ask" sends nothing (asking you before each message
  to you isn't a thing). The relay speaks only for Genesis, whoever else holds the capability.
- Only to the one chat that paired with a one-time code shown in the world: a private chat, matched by chat and user,
  stored in AGORA_HOME/telegram.json.
- Only while you are away: no world connected, or no input in it for `away_after_minutes` (default 10). While you are
  there, nothing goes to the phone; the couriers bring it in the world as before. Optional quiet hours hold everything
  but urgent notices until they end. At most MAX_PER_HOUR messages an hour, whatever asks.

Deciding from the phone: each message with buttons carries the approval's id and a random nonce kept here. A press is
acted on only if it comes from the paired chat and user, the nonce is that message's current one (each works once),
and the approval is still pending with exactly the payload the message showed. It then goes through
charter.resolve(), the path the world uses, decided_by "you (phone)", so every check still runs: a merge still
re-validates the exact commit and the paths it touches. The message then says what happened; a decision made
elsewhere edits it and its buttons stop working. A request that replaces one the phone already had (publish.py's
request on newer commits, the same thing asked again) goes without a sound or a buzz (DECISIONS 259), and the old
message says it was replaced. Everything else Telegram delivers (other chats, other messages) is
ignored and logged without its content. Desk work is decided here too (DECISIONS 221): a desk's run start and change,
More room and a new project desk; the press is itself the confirmation outside the game (outside.py). When the owner
asks for a waiting request on the phone, Genesis may have it sent again (resend(): Genesis names only the request; the
words are compose()'s, the buttons fresh, the old message's dead).

Every approval passes through on its own (Charter.watch). Other modules flag something for the user with notify().

Parts (Relay.add_part) extend the line: questions, texting Genesis, the morning brief. They speak only on Genesis'
line, through deliver(), under the same pairing, presence, quiet-hours and hourly rules; they hear only the paired
chat and user (a text the relay's own commands don't take, a button press that isn't an approval's); their state is
kept in telegram.json under their key; and their background work runs in a task of its own (run()), never inside the
poll loop, so a slow part never holds up a button press.

The phone-active window: while the user is texting Genesis from the phone (phone_text_at, phone_active_until; set by
the texting part, and by a decision pressed on the phone, whose result may follow), they count as away even with a
world open but idle, and quiet hours don't hold what they asked for (hushed()). Input in the world after their last
text ends it.
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import html
import json
import logging
import math
import os
import re
import secrets
import time
from collections import deque
from datetime import datetime, timezone
from pathlib import Path
from typing import Awaitable, Callable, Protocol
from urllib.parse import urlsplit

from . import claude_code, projects, vault
from .charter import RIGHT_HAND, Charter, Contractor, now
from .runs import speed
from .store import agora_home
from .telegram import (MAX_PHOTO, TOKEN, Bot, FakeTelegram, TelegramError, UrlTransport, keychain_token,
                       store_command)

log = logging.getLogger("agora")

NOTIFY = "user.notify"
MESSENGER = RIGHT_HAND  # who speaks to the phone: pinned in code to the top of the org chart (charter.py)
PHONE = "you (phone)"  # decided_by, for a decision made from the phone
SETTINGS_FILE = "relay.json"
STATE_FILE = "telegram.json"
AWAY_AFTER = 10  # minutes without input in the world before Genesis messages the phone
AWAY_RANGE = (1, 240)
PAIR_SECONDS = 600
PAIR_TRIES = 5
CODE_LETTERS = "ACDEFHJKMNPRTUVWXY3479"  # nothing that reads two ways on a phone (0/O, 1/I, 5/S, 8/B)
POLL_WAIT = 10  # seconds a long poll waits for Telegram: short, so a connection that went quiet costs little
# Seconds past its wait before a long poll is given up and a fresh one asked (see poll_once): a backstop, longer than
# the request's own read limit (telegram.LONG_POLL_GRACE), which ends first. Giving up sooner left that request open
# at Telegram, and the next poll was refused with 409 as a second reader of the bot.
STALLED_AFTER = 10.0
BUSY_AFTER = 3.0  # seconds the server's event loop may be held up before the log says so (_lag)
# Seconds of failed polls in a row before the log says reading Telegram is failing (DECISIONS 271): a long poll whose
# connection went quiet fails once (and the next, refused while Telegram still holds it, a second time), then works;
# that was 11,372 of 18,025 lines in the server's log by 18 Oct. One line when it starts failing, one when it works.
FAILING_AFTER = 60.0
TICK = 15.0  # seconds between checks (presence, quiet hours), besides the ones events start
MAX_PER_HOUR = 30
# Of those, the last RESERVE are kept for what can't wait (requests, questions, notices): chat replies to the user's
# texts stop at MAX_PER_HOUR - RESERVE, so a burst of long replies never holds an approval for an hour.
RESERVE = 10
KEEP_HELD = 20
# The phone-active window (see the module docstring): opened by a text to Genesis or a decision pressed on the phone.
ACTIVE_SECONDS = 20 * 60
KEEP_RECORDS = 60
HELP_EVERY = 600.0
LINK_HOSTS = ("mail.google.com", "github.com")
# Approvals the phone can decide, with the approve button's words: their message shows what deciding needs.
# Other kinds are announced, to be decided in the world.
# A job (DECISIONS 159) is decided from the phone too (DECISIONS 168): its message shows the goal, the plan, what it may
# do on its own and its limits, made from the record; the Lab's shows none of its words (jobs.PRIVATE).
# Desk work (DECISIONS 221: approval cards can come to the phone, to be decided there): a desk's
# run start (lab.start) and change (lab.merge), More room for a board job (board.extend) and a new project desk with its
# agent (project.add, project.new). The Lab's and a sensitive desk's say counts only (projects.private_request). A press
# here is itself the confirmation outside the game (outside.py): the phone is a channel the game can't reach.
DECIDABLE = {"task.start": "Approve and start", "task.merge": "Merge", "contractor.create": "Create",
             "repo.publish": "Publish", "repo.sync": "Merge GitHub's changes", "mail.tidy": "Tidy up",
             "mail.archive": "Archive", "mail.unsubscribe": "Leave the lists", "job.start": "Approve the job",
             "genesis.act": "Do it", "lab.start": "Approve and start", "lab.merge": "Merge",
             "board.extend": "Give it more room", "project.add": "Add the project", "project.new": "Start the project"}
REJECT_WORDS = {"board.extend": "Stop it"}  # the reject button's words where "Reject" would say less
# Genesis' send_to_phone what=approval (reach.py) with no id sends at most this many waiting requests again.
RESEND_MOST = 5
# genesis.act (reach.py, DECISIONS 197): something the owner asked Genesis for in a turn that had read other people's
# words, which Genesis may not do on its own then (agent.REFUSED_AFTER_READING): one press does exactly what the card
# shows, as the owner's own request.
ACT = "genesis.act"
_ID = r"apr_[0-9a-f]{4,32}"
_DATA = re.compile(rf"([yn]):({_ID}):([A-Za-z0-9_-]{{16}})")
# Undo on a change merged on its own (automerge.py, lab_merge.py; DECISIONS 168): the button carries the run and a
# nonce kept here; the press goes through the same undo the world's button runs (Relay.on_undo, set by the server).
_UNDO = re.compile(r"u:(run_[0-9a-f]{4,32}):([A-Za-z0-9_-]{16})")
KEEP_UNDOS = 20
# An Undo button keeps working this long, across server restarts (its nonce is kept in telegram.json, owner-only, bound
# to the chat it was sent to; DECISIONS 173). Still once, still only from the paired chat and user.
UNDO_SECONDS = 7 * 24 * 3600
_CLOCK = re.compile(r"([01]\d|2[0-3]):([0-5]\d)")
# Anything Telegram might make a link of: a URL with a scheme, or a bare domain with an optional port and path.
_LINKISH = re.compile(r"(?i)\b(?:[a-z][a-z0-9+.-]*://[^\s<>\"]+|(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d+)?(?:/[^\s<>\"]*)?)")


class Part(Protocol):
    """A piece of the phone line another module adds (Relay.add_part). See the module docstring for its rules."""
    key: str    # its record in telegram.json and its field in the phone snapshot; "" for neither
    order: int  # who hears a paired message or an unknown press first; lower first

    def load(self, saved: dict) -> None: ...
    def dump(self) -> dict: ...
    def snapshot(self) -> dict | None: ...
    async def tick(self) -> None: ...
    async def run(self) -> None: ...  # its background loop; returns at once if it has none
    async def on_message(self, message: dict, text: str) -> bool: ...  # True: handled. Must not wait on a model.
    async def on_press(self, query: dict, data: str, callback_id: str) -> bool: ...
    def forget_chat(self) -> None: ...  # unpaired, or paired anew


# ---- small helpers -----------------------------------------------------------------------------------------------------

def esc(value: object) -> str:
    return html.escape(str(value), quote=False)


def one_line(value: object, limit: int) -> str:
    text = " ".join(str(value or "").split())
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def first_lines(value: object, lines: int, limit: int) -> str:
    kept = [" ".join(line.split()) for line in str(value or "").strip().splitlines() if line.strip()][:lines]
    text = "\n".join(kept)
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def _known_link(found: str) -> bool:
    parts = urlsplit(found if "://" in found else "https://" + found)
    host = (parts.hostname or "").lower()
    return (parts.scheme.lower() in ("http", "https") and not parts.username and not parts.password
            and any(host == known or host.endswith("." + known) for known in LINK_HOSTS))


def defang(text: object) -> str:
    """Model-written text, made safe for a message: HTML-escaped, and every URL or bare domain whose host isn't one
    the relay knows (LINK_HOSTS) set in <code>, so Telegram doesn't make it a link."""
    text, out, at = str(text or ""), [], 0
    for match in _LINKISH.finditer(text):
        out.append(esc(text[at:match.start()]))
        found = match.group(0)
        out.append(esc(found) if _known_link(found) else f"<code>{esc(found)}</code>")
        at = match.end()
    out.append(esc(text[at:]))
    return "".join(out)


def quoted(label: str, text: object, limit: int) -> str:
    """Text a model wrote, as a message shows it: labelled as such, at most four lines and `limit` characters."""
    return f"<i>{esc(label)} (written by the model):</i> {defang(first_lines(text, 4, limit))}"


def owner(name: str) -> str:
    """"Builder's", "Genesis'"."""
    return f"{name}'" if name.endswith("s") else f"{name}'s"


def plain(value: object) -> str:
    """Markdown markers off a model's summary, so it reads as it does in the world."""
    text = re.sub(r"(\*\*|__|`)", "", str(value or ""))
    return re.sub(r"(?m)^\s{0,3}#+\s*", "", text)


def money(value: object) -> str:
    return f"${float(value):.2f}" if isinstance(value, (int, float)) and not isinstance(value, bool) else "$?"


def files_text(count: int) -> str:
    return f"{count} file{'s' if count != 1 else ''}"


def local_time(iso: object) -> str:
    try:
        return datetime.fromisoformat(str(iso).replace("Z", "+00:00")).astimezone().strftime("%H:%M")
    except ValueError:
        return ""


def iso_at(seconds: float) -> str:
    """UTC, like every time the server reports (the world shows it in local time)."""
    return datetime.fromtimestamp(seconds, timezone.utc).isoformat(timespec="seconds")


def fingerprint(approval: dict) -> str:
    """What a message showed: a press only counts while the request is exactly this."""
    basis = {key: approval.get(key) for key in ("id", "kind", "requested_by", "requested_at", "payload")}
    return hashlib.sha256(json.dumps(basis, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()[:32]


def new_code() -> str:
    letters = "".join(secrets.choice(CODE_LETTERS) for _ in range(6))
    return f"{letters[:3]}-{letters[3:]}"


def same_code(given: str, code: str) -> bool:
    def norm(text: str) -> bytes:
        return re.sub(r"[\s-]", "", text).upper().encode("utf-8")
    return hmac.compare_digest(norm(given), norm(code))


def whole(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def quiet_hours(value: object) -> dict | None:
    """{"start": "HH:MM", "end": "HH:MM"} in local time, or None."""
    if not isinstance(value, dict):
        return None
    start, end = value.get("start"), value.get("end")
    if not (isinstance(start, str) and isinstance(end, str) and _CLOCK.fullmatch(start) and _CLOCK.fullmatch(end)):
        return None
    return {"start": start, "end": end} if start != end else None


def minutes(clock: str) -> int:
    hours, mins = clock.split(":")
    return int(hours) * 60 + int(mins)


def checks_line(checks: dict) -> str:
    if checks.get("fake"):
        return "Checks: not run (offline test model)."
    if checks.get("ran") is False:
        return "Checks: did not run."
    steps = [step for step in checks.get("steps", []) if isinstance(step, dict)]
    if not steps:
        return "Checks: passed." if checks.get("passed") else "Checks: unknown."
    return "Checks: " + " · ".join(
        f"{one_line(step.get('name', ''), 30).capitalize()} {'✓' if step.get('passed') else '✗'} "
        f"{round(float(step.get('seconds') or 0))} s" for step in steps) + "."


def checked_link(link: object) -> dict | None:
    """A button that opens a page, only on https and only on the hosts the relay knows (a model-chosen link on a
    message that looks like Genesis' would be a fine phishing tool)."""
    if not isinstance(link, dict) or not isinstance(link.get("url"), str) or len(link["url"]) > 500:
        return None
    parts = urlsplit(link["url"])
    if parts.scheme != "https" or (parts.hostname or "") not in LINK_HOSTS or parts.username or parts.password:
        return None
    return {"text": one_line(link.get("text") or "Open", 40), "url": link["url"]}


def _read(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _write_private(path: Path, data: dict) -> None:
    """Owner-only from the start: it holds the paired chat and the buttons' nonces."""
    temp = path.with_name(path.name + ".tmp")
    temp.unlink(missing_ok=True)
    handle = os.fdopen(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8")
    with handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
    os.replace(temp, path)


# ---- the relay -----------------------------------------------------------------------------------------------------------

class Relay:
    """Genesis' line to the user's phone. `publish` tells every world (the phone's status); `on_decided` is what the
    server does after any decision (tell the worlds). `transport` and `token_lookup` stand in for Telegram and the
    Keychain in tests (`make_transport` builds the real transport from a token); --fake uses FakeTelegram, and only
    the real server ever asks the Keychain."""

    def __init__(self, charter: Charter, runs, fake: bool, publish: Callable[[dict], Awaitable[None]],
                 on_decided: Callable[[dict], Awaitable[None]] | None = None, *, transport=None,
                 token_lookup: Callable[[], str | None] | None = None, clock: Callable[[], float] = time.time,
                 make_transport: Callable[[str], object] = UrlTransport,
                 builder: Callable[[], dict] | None = None):
        self.charter = charter
        self.runs = runs
        self.builder = builder  # Builder's engine report (claude_code.Engine.snapshot): what a task would run on now
        self.fake = fake
        self.publish = publish
        self.on_decided = on_decided
        self.clock = clock
        if transport is None and fake:
            # The offline test phone answers a pairing code shown in the world, after time enough to read it.
            transport = FakeTelegram(demo=True, delay=8.0 / speed())
        self.transport = transport
        self.token_lookup = token_lookup if token_lookup is not None else (None if fake or transport else keychain_token)
        self.make_transport = make_transport
        self.bot: Bot | None = Bot(transport) if transport is not None else None
        self.bot_name = ""
        self.checked = False  # Telegram answered getMe for this bot
        self.setup = ""  # why there is no bot: "not_set_up" (no token) or "refused" (Telegram refused it)
        self.problem = ""  # Telegram can't be reached now, or refuses to deliver, in plain words
        # The poller's log (_reading_failed): when polls began failing in a row, and whether the log has said so.
        self.failing_since: float | None = None
        self.failing_logged = False
        # Telegram's reason when it refused the last message outright (a 400: too long, bad markup): trying the same
        # message again can't work, so callers drop it instead of retrying it every tick (DECISIONS 197).
        self.last_refusal = ""
        self.settings = self._load_settings()
        state = _read(agora_home() / STATE_FILE)
        self._saved = state  # each part's record is loaded from here when it is added
        self.parts: list = []  # Part objects, by order
        chat = state.get("chat")
        self.chat: dict | None = chat if isinstance(chat, dict) and whole(chat.get("id")) and whole(chat.get("user")) else None
        self.offset = state.get("offset") if whole(state.get("offset")) else 0
        self.records: dict[str, dict] = state.get("approvals") if isinstance(state.get("approvals"), dict) else {}
        self.last: dict = state.get("last") if isinstance(state.get("last"), dict) else {}
        self.worlds = 0
        self.last_input = clock()
        self.pairing: dict | None = None  # {"code", "expires", "tries"}, in memory only
        self.pair_note = ""  # what became of the last pairing attempt
        # Decisions outside the game (outside.py): with them on, the pairing code is shown outside the game, never sent
        # to the world, and the phone page says how a pairing asked for is confirmed.
        self.code_in_world = True
        self.outside_note: Callable[[], str] = lambda: ""
        self.outbox: list[dict] = []  # notices to send now
        self.held: list[dict] = []  # notices held through quiet hours
        self.sent_at: deque[float] = deque()
        self.told_runs: set[str] = set()
        self.claimed_runs: set[str] = set()  # failed runs whose "Stopped:" notice Genesis' check-in sends (checkins.py)
        self.pictured: set[str] = set()  # requests whose "after" picture went, so a retry doesn't send it again
        # Undo buttons on changes merged on their own: run id -> {"nonce", "message_id", "text", "chat", "expires"},
        # kept in telegram.json so a press still works after a restart (until it expires, and once). on_undo is the
        # server's undo for a run, returning what it did.
        self.undos: dict[str, dict] = self._load_undos(state.get("undos"))
        self.on_undo: Callable[[str], Awaitable[str]] | None = None
        # Told of notices dropped unsent (the user came back before they went, Telegram refused one for good, too many
        # waited, the phone was unpaired), so what they carried isn't lost (presence.py: its find goes to Missed); told
        # of notices that went; and asked, just before one goes, whether it is still wanted (its find settled since:
        # dropped). Set by the server; none of them changes what a message says or who may send or press what.
        self.on_unsent: Callable[[list[dict]], None] | None = None
        self.on_sent: Callable[[list[dict]], None] | None = None
        self.wanted: Callable[[dict], bool] | None = None
        self.helped_at = -HELP_EVERY
        # The phone-active window (see the module docstring); set by the texting part and on_press, read by
        # phone_active().
        self.phone_text_at = 0.0
        self.phone_active_until = 0.0
        self.lock = asyncio.Lock()
        self.loop: asyncio.AbstractEventLoop | None = None
        self.wake: asyncio.Event | None = None
        self.listen: asyncio.Event | None = None
        self.tasks: list[asyncio.Task] = []
        self.reported: dict = {}  # the status the worlds were last told
        charter.watch(self.approval_changed)

    # ---- parts -------------------------------------------------------------------------------------------------------

    def add_part(self, part) -> None:
        """Adds a piece of the phone line (Part), with its saved record; started at once if the relay already is."""
        self.parts.append(part)
        self.parts.sort(key=lambda each: each.order)
        if part.key:
            saved = self._saved.get(part.key)
            part.load(saved if isinstance(saved, dict) else {})
        if self.loop is not None and self.tasks:
            self.tasks.append(self.loop.create_task(part.run()))

    def _forget_chat(self) -> None:
        for part in self.parts:
            try:
                part.forget_chat()
            except Exception:
                log.exception("phone: %s failed", type(part).__name__)

    # ---- settings and records ------------------------------------------------------------------------------------

    def _load_settings(self) -> dict:
        from .brief import settings_of  # the morning brief's own rules (brief.py imports this module)
        data = _read(agora_home() / SETTINGS_FILE)
        away = data.get("away_after_minutes")
        return {"away_after_minutes": away if whole(away) and AWAY_RANGE[0] <= away <= AWAY_RANGE[1] else AWAY_AFTER,
                "quiet_hours": quiet_hours(data.get("quiet_hours")), "brief": settings_of(data.get("brief"))}

    def change_settings(self, message: dict) -> None:
        from .brief import changed
        away = message.get("away_after_minutes")
        if whole(away) and AWAY_RANGE[0] <= away <= AWAY_RANGE[1]:
            self.settings["away_after_minutes"] = away
        if "quiet_hours" in message:
            self.settings["quiet_hours"] = quiet_hours(message["quiet_hours"])
        if "brief" in message:
            self.settings["brief"] = changed(self.settings.get("brief"), message["brief"])
        _write_private(agora_home() / SETTINGS_FILE, self.settings)

    def _load_undos(self, saved: object) -> dict[str, dict]:
        """The saved Undo buttons still good: well-formed, for the chat paired now, not yet expired, nonce unused."""
        kept: dict[str, dict] = {}
        if not isinstance(saved, dict) or self.chat is None:
            return kept
        for run_id, record in saved.items():
            if (isinstance(run_id, str) and re.fullmatch(r"run_[0-9a-f]{4,32}", run_id) and isinstance(record, dict)
                    and isinstance(record.get("nonce"), str) and re.fullmatch(r"[A-Za-z0-9_-]{16}", record["nonce"])
                    and whole(record.get("message_id")) and record.get("chat") == self.chat["id"]
                    and isinstance(record.get("expires"), (int, float)) and record["expires"] > self.clock()):
                kept[run_id] = {"nonce": record["nonce"], "message_id": record["message_id"],
                                "text": str(record.get("text", "")), "chat": record["chat"], "expires": record["expires"]}
        return dict(list(kept.items())[-KEEP_UNDOS:])

    def save(self) -> None:
        if len(self.records) > KEEP_RECORDS:  # decided ones are kept a while, so a late press is told what happened
            closed = sorted((r.get("sent_at", ""), key) for key, r in self.records.items() if not r.get("open"))
            for _, key in closed[: len(self.records) - KEEP_RECORDS]:
                del self.records[key]
        moment = self.clock()
        self.undos = {key: record for key, record in self.undos.items()
                      if record.get("nonce") and record.get("expires", 0) > moment}  # used or expired: forgotten
        state = {"chat": self.chat, "offset": self.offset, "approvals": self.records, "last": self.last,
                 "undos": self.undos}
        state.update({part.key: part.dump() for part in self.parts if part.key})
        self._saved = state
        _write_private(agora_home() / STATE_FILE, state)

    # ---- who, when ---------------------------------------------------------------------------------------------------

    def messenger(self) -> Contractor | None:
        """Genesis, if the charter lets it message the phone on its own."""
        genesis = self.charter.get(MESSENGER)
        return genesis if genesis is not None and self.charter.active(genesis, NOTIFY) == "allow" else None

    def name(self, contractor_id: str) -> str:
        contractor = self.charter.get(contractor_id)
        return contractor.name if contractor else (contractor_id.capitalize() or "Someone")

    def signature(self) -> str:
        return f"— {esc(self.name(MESSENGER))}"

    def away(self) -> bool:
        return (self.worlds == 0 or self.clock() - self.last_input >= self.settings["away_after_minutes"] * 60
                or self.phone_active())

    def phone_active(self) -> bool:
        """The user is texting Genesis from the phone, and hasn't touched a world since their last text."""
        return self.clock() < self.phone_active_until and self.last_input <= self.phone_text_at

    def hushed(self) -> bool:
        """Quiet hours hold messages, except while the user is texting from the phone."""
        return self.quiet() and not self.phone_active()

    def quiet(self) -> bool:
        hours = self.settings.get("quiet_hours")
        if not hours:
            return False
        moment = datetime.fromtimestamp(self.clock())
        minute = moment.hour * 60 + moment.minute
        start, end = minutes(hours["start"]), minutes(hours["end"])
        return start <= minute < end if start < end else (minute >= start or minute < end)

    def can_send(self) -> bool:
        return self.messenger() is not None and self.chat is not None and self.bot is not None

    def presence(self, idle_seconds: object) -> None:
        """The world says how long since the user last touched it. The latest word wins."""
        if isinstance(idle_seconds, bool) or not isinstance(idle_seconds, (int, float)) or not math.isfinite(idle_seconds):
            return
        was_away = self.away()
        self.last_input = self.clock() - min(max(float(idle_seconds), 0.0), 7 * 86400.0)
        if self.away() != was_away:
            self._poke()

    def worlds_changed(self, count: int) -> None:
        """A world connected (the user most likely just opened it; it reports its idle time at once) or left."""
        if count > self.worlds:
            self.last_input = self.clock()
        self.worlds = count
        self._poke()

    def paired_with(self, chat: dict, sender: dict) -> bool:
        return (self.chat is not None and chat.get("id") == self.chat["id"] and sender.get("id") == self.chat["user"]
                and whole(chat.get("id")) and whole(sender.get("id")))

    def _room(self, chat: bool = False) -> bool:
        while self.sent_at and self.clock() - self.sent_at[0] > 3600:
            self.sent_at.popleft()
        return len(self.sent_at) < (MAX_PER_HOUR - RESERVE if chat else MAX_PER_HOUR)

    def chat_room(self) -> int:
        """How many more chat messages (replies to the user's texts) may go this hour."""
        self._room()
        return max(0, MAX_PER_HOUR - RESERVE - len(self.sent_at))

    # ---- what the world sees -----------------------------------------------------------------------------------------

    def status(self) -> tuple[str, str]:
        if self.messenger() is None:
            genesis = self.charter.get(MESSENGER)
            if genesis is not None and self.charter.active(genesis, NOTIFY) == "ask":
                return "off", ("The charter says Genesis must ask before it messages your phone, which isn't how "
                               "messages to you work, so nothing is sent. Set user.notify to allow in data/charter.json.")
            return "off", "The charter doesn't let Genesis message your phone (user.notify), so nothing is sent."
        if self.chat:
            return "paired", ""
        if self.pairing:
            return "pairing", ""
        if self.setup == "not_set_up":
            return "not_set_up", (f"No Telegram bot token in your {vault.name()} (service agora-telegram-bot), or it "
                                  "couldn't be read.")
        if self.setup == "refused":
            return "error", (f"Telegram refused the bot token in your {vault.name()}. Store the token @BotFather "
                             "gave you, then pair again.")
        return "unpaired", ""

    def snapshot(self) -> dict:
        state, detail = self.status()
        snapshot = {"type": "phone", "state": state, "detail": detail, "sample": self.fake,
                    "bot": f"@{self.bot_name}" if self.bot_name else "", "problem": self.problem,
                    "pair_note": self.pair_note, "settings": dict(self.settings), "away": self.away(),
                    "keyring": vault.name(), "store_command": store_command(),
                    "quiet": self.quiet(), "open": sum(1 for record in self.records.values() if record.get("open")),
                    "last": dict(self.last)}
        if self.chat:
            snapshot["chat"] = {"name": self.chat.get("name", ""), "paired_at": self.chat.get("paired_at", "")}
        if self.pairing:
            snapshot["pairing"] = {"code": self.pairing["code"] if self.code_in_world else "",
                                   "expires_at": iso_at(self.pairing["expires"]),
                                   "tries_left": PAIR_TRIES - self.pairing["tries"]}
        note = self.outside_note()
        if note:
            snapshot["confirm_outside"] = note
        for part in self.parts:
            if part.key:
                shown = part.snapshot()
                if shown is not None:
                    snapshot[part.key] = shown
        return snapshot

    async def broadcast(self) -> None:
        self.reported = self.snapshot()
        try:
            await self.publish(self.reported)
        except Exception:
            log.exception("phone: telling the world failed")

    # ---- the world's requests ----------------------------------------------------------------------------------------

    async def handle(self, message: dict) -> None:
        """{"type": "presence", "idle_seconds"}, or {"type": "phone", "action": "pair" | "cancel" | "unpair" |
        "test" | "settings", ...}. Only an authenticated world can send these; no contractor can."""
        if message.get("type") == "presence":
            self.presence(message.get("idle_seconds"))
            return
        action = message.get("action")
        if action == "pair":
            await self.begin_pairing()
        elif action == "cancel":
            self.pairing, self.pair_note = None, ""
        elif action == "unpair":
            await self.unpair()
        elif action == "test":
            await self.test()
        elif action == "settings":
            self.change_settings(message)
            self._poke()
        else:
            return
        await self.broadcast()

    async def ensure_bot(self) -> bool:
        """A bot Telegram knows: the stand-in, or the token from the Keychain. False with the reason (setup, problem)."""
        if self.bot is None:
            token = await asyncio.to_thread(self.token_lookup) if self.token_lookup else None
            try:
                self.transport = self.make_transport(token) if token else None
            except ValueError:
                self.transport = None
            token = None
            if self.transport is None:
                self.setup = "not_set_up"
                return False
            self.bot = Bot(self.transport)
        if self.checked:
            return True
        try:
            me = await self.bot.me()
        except TelegramError as error:
            if error.code in (401, 404):
                self._refused()
            else:
                self.problem = f"{error}." if not error.code else f"Telegram answered: {error}."
            return False
        self.bot_name = one_line(me.get("username") or "", 64)
        self.checked, self.setup, self.problem = True, "", ""
        return True

    def _refused(self) -> None:
        """Telegram refused the token: forget it, so the next pairing reads the Keychain again."""
        self.bot, self.transport, self.checked, self.bot_name = None, None, False, ""
        self.setup, self.problem = "refused", ""

    async def begin_pairing(self) -> None:
        # Paired already: another phone pairs only after Unpair, so a stray code can never take the chat over.
        if self.chat is not None or self.messenger() is None or not await self.ensure_bot():
            return
        self.pairing = {"code": new_code(), "started": self.clock(), "expires": self.clock() + PAIR_SECONDS, "tries": 0}
        self.pair_note = ""
        self.bot.pairing_started(self.pairing["code"])
        self._poke()
        log.info("phone: a pairing code is showing in the world")

    def pairing_words(self) -> str:
        """The pairing code and what to do with it, for the confirmation outside the game (outside.py) to show; or
        why pairing didn't start."""
        if self.pairing:
            until = datetime.fromtimestamp(time.time() + self.pairing["expires"] - self.clock()).strftime("%H:%M")
            bot = f"@{self.bot_name}" if self.bot_name else "your bot"
            return (f"In Telegram, send {bot} the message /pair {self.pairing['code']}. The code works once, until "
                    f"{until}.")
        if self.chat is not None:
            return "A phone is already paired. Unpair it in the game first."
        return f"Pairing didn't start: {self.status()[1]}"

    async def unpair(self) -> None:
        self.pairing = None
        chat, self.chat = self.chat, None
        if chat is None:
            return
        closing = [(key, record) for key, record in self.records.items() if record.get("open")]
        for _, record in closing:
            record["open"], record["nonce"] = False, None
        self._unsent(self.outbox + self.held)
        self.records, self.outbox, self.held, self.undos = {}, [], [], {}
        self._forget_chat()
        self.save()
        log.info("phone: unpaired")
        if self.bot is None:
            return
        for key, record in closing:  # best effort: their buttons already do nothing
            if record.get("message_id"):
                try:
                    await self.bot.edit(chat["id"], record["message_id"],
                                        self.text_for(key, "Unpaired from Hyprtown: decide there."))
                except TelegramError:
                    pass
        try:
            await self.bot.send(chat["id"], "This chat is no longer paired with your Hyprtown, so I won't message you "
                                            f"here.\n{self.signature()}")
        except TelegramError:
            pass

    async def test(self) -> None:
        if self.chat is None or self.messenger() is None or not await self.ensure_bot():
            return
        await self.deliver("Test from your Hyprtown: I can reach you here. When something needs you while you're away, "
                           f"I'll say so in this chat.\n{self.signature()}", "Test message")

    # ---- what passes through -----------------------------------------------------------------------------------------

    def approval_changed(self, _approval: dict) -> None:
        """Charter.watch: every approval filed or decided anywhere. The check that follows sends or closes."""
        self._poke()

    def notify(self, source: str, title: str, body: str, *, urgent: bool = False, link: dict | None = None,
               note: str = "", undo: str = "", run: str = "", find: str = "") -> str:
        """Something a contractor wants the user to know, passed on by Genesis while they're away. `source` is the
        contractor's id; `link` may add a button that opens an https page on a host the relay knows ({"text", "url"});
        `note` is a short text a model wrote (Genesis' check-in), shown after the body marked as such (quoted()).
        Never blocks. Returns what happened to it:
          "queued"   on its way to the phone;
          "held"     quiet hours: sent when they end, unless the user is back in the world first;
          "present"  the user is in the world, so nothing goes to the phone (show it there);
          "unpaired" no phone is paired;  "off" the charter doesn't let Genesis message the phone;
          "refused"  not something to pass on (an unknown source, no title).
        `undo`: a run merged on its own (run_…); the message carries an Undo button that works once (on_undo).
        `run`: a run whose world change it tells of (run_…); its before and after pictures go just before it.
        `find`: the presence find it carries (fnd_…), handed back to on_unsent if it never goes. Not sent."""
        contractor = self.charter.get(source) if isinstance(source, str) else None
        if contractor is None or not isinstance(title, str) or not title.strip():
            return "refused"
        if self.messenger() is None:
            return "off"
        if self.chat is None:
            return "unpaired"
        if not self.away():
            return "present"
        notice = {"source": contractor.id, "title": one_line(title, 120), "body": first_lines(body, 8, 600),
                  "urgent": bool(urgent), "link": checked_link(link),
                  "note": first_lines(note, 4, 280) if isinstance(note, str) else "",
                  "undo": undo if isinstance(undo, str) and re.fullmatch(r"run_[0-9a-f]{4,32}", undo) else "",
                  "run": run if isinstance(run, str) and re.fullmatch(r"run_[0-9a-f]{4,32}", run) else "",
                  "find": find if isinstance(find, str) and re.fullmatch(r"fnd_[0-9a-f]{4,32}", find) else ""}
        if not urgent and self.hushed():
            self.held.append(notice)
            self._unsent(self.held[:-KEEP_HELD])
            del self.held[:-KEEP_HELD]
            return "held"
        self.outbox.append(notice)
        self._unsent(self.outbox[:-KEEP_HELD])
        del self.outbox[:-KEEP_HELD]
        self._poke()
        return "queued"

    def observe(self, payload: dict) -> None:
        """Every broadcast passes here. A real task that stopped, or ended without a change, is a result worth a
        message while the user is away (a finished change arrives as its merge request instead)."""
        if payload.get("type") != "run" or payload.get("source") != "task":
            return
        run_id, status = str(payload.get("id", "")), payload.get("status")
        if status not in ("failed", "completed") or run_id in self.told_runs:
            return
        if status == "failed" and run_id in self.claimed_runs:
            return  # Checkins sends this one, with Genesis' note when there is one
        if status == "completed" and payload.get("review"):
            return
        self.told_runs.add(run_id)
        title = one_line(payload.get("title", ""), 80)
        detail = first_lines(str(payload.get("detail", "")).removeprefix("Finished without changing anything."), 4, 400)
        headline = f"Stopped: {title}" if status == "failed" else f"Finished without changing anything: {title}"
        self.notify(str(payload.get("contractor_id", "")), headline, detail)

    # ---- sending -----------------------------------------------------------------------------------------------------

    async def deliver(self, text: str, shown: str, keyboard: list | None = None, *, chat: bool = False,
                      silent: bool = False) -> int:
        """One message to the paired chat. Returns its id, or 0 if it didn't go (the reason is in `problem`).
        `shown` is what the world's "last message" says; "" leaves it as it was. `chat`: a reply to the user's texts,
        which may not use the last RESERVE messages of the hour. `silent`: no sound or buzz on the phone."""
        self.last_refusal = ""
        if self.chat is None or self.bot is None:
            return 0
        if not self._room(chat):
            if not chat:
                self.problem = f"Holding messages: {MAX_PER_HOUR} went to your phone in the last hour."
            return 0
        try:
            message_id = await (self.bot.send(self.chat["id"], text, keyboard, silent=True) if silent
                                else self.bot.send(self.chat["id"], text, keyboard))
        except TelegramError as error:
            self._trouble(error)
            if error.code == 400 and "chat not found" not in str(error).lower():
                self.last_refusal = str(error) or "refused"
            return 0
        self.sent_at.append(self.clock())
        self.problem = ""
        if shown:
            self.last = {"at": now(), "text": one_line(shown, 160)}
        self.save()
        return message_id

    async def send_asked(self, texts: list[str], shown: str) -> int:
        """Messages the owner asked for just now (reach.py: a record read back to them word for word), made by the
        server from that record: sent whether or not they are away, within the hour's limit. Returns how many went."""
        if not self.can_send():
            return 0
        sent = 0
        for index, text in enumerate(texts):
            if not await self.deliver(text, shown if index == 0 else ""):
                break
            sent += 1
        return sent

    async def photo_asked(self, path: Path, caption: str) -> str:
        """A picture of the world the owner asked for (reach.py: rendered in the sandbox, or their own game's view),
        to the paired chat only. Returns "" once it went, else why not, in plain words."""
        if not self.can_send():
            return "no phone is paired (or the charter doesn't let Genesis message it)"
        if not self._room():
            return f"{MAX_PER_HOUR} messages already went to your phone this hour"
        try:
            await self.bot.photo(self.chat["id"], path, caption)
        except (TelegramError, OSError) as error:
            log.warning("phone: a picture didn't go (%s)", error)
            return f"Telegram didn't take it ({one_line(str(error), 120)})"
        self.sent_at.append(self.clock())
        self.last = {"at": now(), "text": one_line(caption, 160)}
        self.save()
        return ""

    def _trouble(self, error: TelegramError) -> None:
        if error.code == 401:
            self._refused()
        elif error.code == 403:
            self.problem = "Telegram says the paired chat blocked the bot. Unblock it in Telegram, or unpair and pair again."
        elif error.code == 400 and "chat not found" in str(error).lower():
            self.problem = "Telegram no longer knows the paired chat. Unpair, then pair again."
        elif not error.code:
            self.problem = f"{error}. Messages wait until it can be reached."
        else:
            self.problem = f"Telegram refused a message: {error}."
        log.warning("phone: a message didn't go (%s)", error)

    async def flush(self) -> None:
        """Notices waiting to go, while the user is away; quiet hours' held ones once they end."""
        if not self.away():
            self._unsent(self.outbox + self.held)
            self.outbox.clear()
            self.held.clear()
            return
        if not self.can_send():
            return
        while self.outbox and self._room():
            notice = self.outbox[0]
            if not self._wanted(notice):  # its find settled while it waited: it isn't sent
                self.outbox.pop(0)
                continue
            keyboard = [[{"text": notice["link"]["text"], "url": notice["link"]["url"]}]] if notice["link"] else None
            nonce = secrets.token_urlsafe(12) if notice.get("undo") and self.on_undo is not None else ""
            if notice.get("run") and not notice.get("pictured"):
                notice["pictured"] = True  # sent once, even if the message after them has to wait
                await self.send_run_pictures(notice["run"])
                if not self._room():
                    return
            if nonce:
                keyboard = [*(keyboard or []), [{"text": "Undo", "callback_data": f"u:{notice['undo']}:{nonce}"}]]
            message_id = await self.deliver(self.notice_text(notice), f"{self.name(notice['source'])}: {notice['title']}",
                                            keyboard)
            if not message_id and self.last_refusal:  # refused for good: the next notices mustn't wait behind it
                log.warning("phone: a notice was refused (%s); dropped", self.last_refusal)
                self._unsent([self.outbox.pop(0)])
                continue
            if not message_id:
                return
            if nonce and self.chat is not None:
                self.undos.pop(notice["undo"], None)
                self.undos[notice["undo"]] = {"nonce": nonce, "message_id": message_id, "text": self.notice_text(notice),
                                              "chat": self.chat["id"], "expires": self.clock() + UNDO_SECONDS}
                while len(self.undos) > KEEP_UNDOS:
                    self.undos.pop(next(iter(self.undos)))
                self.save()
            self._told(self.on_sent, [self.outbox.pop(0)])
        self.held = [notice for notice in self.held if self._wanted(notice)]
        if self.held and not self.hushed() and self._room():
            items = self.held[:10]
            lines = ["<b>While it was quiet:</b>"]
            lines += [f"• {esc(self.name(item['source']))}: {defang(item['title'])}" for item in items]
            lines.append(self.signature())
            if await self.deliver("\n".join(lines), f"While it was quiet: {len(items)} notice{'s' if len(items) != 1 else ''}"):
                del self.held[: len(items)]
                self._told(self.on_sent, items)

    def _unsent(self, notices: list[dict]) -> None:
        self._told(self.on_unsent, notices)

    @staticmethod
    def _told(listener: Callable[[list[dict]], None] | None, notices: list[dict]) -> None:
        if notices and listener is not None:
            try:
                listener(list(notices))
            except Exception:  # whoever listens never holds up the line
                log.exception("telling of notices failed")

    def _wanted(self, notice: dict) -> bool:
        try:
            return self.wanted is None or bool(self.wanted(notice))
        except Exception:
            log.exception("asking whether a notice is still wanted failed")
            return True

    def notice_text(self, notice: dict) -> str:
        if notice["source"] == MESSENGER:
            lines = [f"<b>{defang(notice['title'])}</b>"]
        else:
            lines = [f"<b>{esc(self.name(notice['source']))}:</b> {defang(notice['title'])}"]
        # Titles and bodies carry run titles, the lead's detail and mail subjects: no link but the known hosts'.
        if notice["body"]:
            lines.append(defang(notice["body"]))
        if notice.get("note"):
            lines.append(quoted("Genesis' note", notice["note"], 280))
        lines.append(self.signature())
        return "\n".join(lines)

    # ---- approvals ---------------------------------------------------------------------------------------------------

    async def sync(self) -> None:
        """Brings the phone in line with the approvals: messages for requests decided elsewhere (or gone, or changed)
        say so and lose their buttons; while the user is away, each pending request not yet sent goes out once."""
        async with self.lock:
            approvals = self.charter.approvals()
            by_id = {approval.get("id"): approval for approval in approvals}
            for approval_id, record in list(self.records.items()):
                if record.get("open"):
                    approval = by_id.get(approval_id)
                    if (approval is None or approval.get("status") != "pending"
                            or fingerprint(approval) != record.get("fingerprint")):
                        await self.close(approval_id, record, approval)
            if not self.can_send() or not self.away() or self.hushed():
                return
            for approval in approvals:
                if approval.get("status") == "pending" and approval.get("id") not in self.records:
                    if not await self.send_approval(approval):
                        break

    @staticmethod
    def decidable(approval: dict) -> bool:
        """Whether the phone may decide it. A merge of GitHub's work that changes the charter or the Agora server's
        own code is announced, and decided in the world."""
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        return (approval.get("kind") in DECIDABLE and re.fullmatch(_ID, str(approval.get("id", ""))) is not None
                and not (approval.get("kind") == "repo.sync" and payload.get("touches")))

    def replaces_sent(self, approval: dict) -> bool:
        """Whether the request replaces one the phone already had (its payload's `replaces`: publish.py's request on
        newer commits, the same thing asked again; DECISIONS 259). Its message then goes without a sound or a buzz,
        and the old one says it was replaced; the press checks are the same for it as for any request."""
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        old = payload.get("replaces")
        if approval.get("kind") != "repo.publish" or not isinstance(old, str) \
                or not (self.records.get(old) or {}).get("message_id"):
            return False
        # Only a publish replacing a publish of the same branch: anything else is another question and rings.
        earlier = next((a for a in self.charter.approvals() if a.get("id") == old), None)
        return earlier is not None and earlier.get("kind") == "repo.publish" \
            and (earlier.get("payload") or {}).get("branch") == payload.get("branch")

    async def send_approval(self, approval: dict) -> bool:
        decidable = self.decidable(approval)
        nonce = secrets.token_urlsafe(12) if decidable else None
        if approval.get("kind") == "task.merge":
            await self.send_picture(approval)
        pictured = approval["id"] in self.pictured
        text = self.compose(approval, picture=pictured)
        keyboard = self.keyboard(approval, nonce) if decidable else None
        shown = f"{self.name(approval.get('requested_by', ''))}: {approval.get('summary', '')}"
        message_id = await self.deliver(text, shown, keyboard, silent=self.replaces_sent(approval))
        if not message_id and self.last_refusal:  # refused for good: recorded as not sent, so it isn't tried every tick
            log.warning("phone: %s was refused (%s); it waits in Hyprtown", approval["id"], self.last_refusal)
            self.records[approval["id"]] = {"message_id": 0, "nonce": None, "open": False,
                                            "fingerprint": fingerprint(approval), "sent_at": now(), "picture": False}
            self.save()
            return True
        if not message_id:
            return False
        self.records[approval["id"]] = {"message_id": message_id, "nonce": nonce, "open": decidable,
                                        "fingerprint": fingerprint(approval), "sent_at": now(), "picture": pictured}
        self.save()
        log.info("phone: Genesis sent %s (%s) to your phone", approval["id"], approval.get("kind"))
        if self.worlds:  # an open world shows the asker passing it to Genesis, who sends it (residents.gd)
            await self.publish({"type": "phone_sent", "approval_id": approval["id"], "kind": approval.get("kind", ""),
                                "requested_by": approval.get("requested_by", "")})
        return True

    async def resend(self, approval_id: str = "") -> tuple[str, bool]:
        """Genesis' send_to_phone what=approval (reach.py: an approval card sent to the phone on request): a
        waiting request's message sent again to the paired phone, whether or not the owner is away (they asked), made
        by compose() from the record with fresh buttons where the phone decides it. Genesis chooses only which request,
        never the words. The message it had before loses its buttons (that nonce stops working). No id: every waiting
        request, oldest first, at most RESEND_MOST. Returns words for Genesis (ids and kinds only) and whether it failed."""
        if not self.can_send():
            return "Not sent: no phone is paired (About → Genesis pairs one), or I may not message it.", True
        if approval_id and re.fullmatch(_ID, approval_id) is None:
            return "Not sent: give a waiting request's id (apr_…), or leave it out for every waiting one.", True
        async with self.lock:
            waiting = [a for a in self.charter.approvals() if a.get("status") == "pending"
                       and re.fullmatch(_ID, str(a.get("id", ""))) and (not approval_id or a["id"] == approval_id)]
            if not waiting:
                return ("Not sent: " + (f"{approval_id} isn't waiting for the owner (decided, or no such request)."
                                        if approval_id else "nothing waits for the owner.")), True
            sent = []
            for approval in waiting[:RESEND_MOST]:
                # The old message's nonce lives in its record, which the new message's replaces: its buttons stop
                # working once the new one is out (and stay as they were if it isn't).
                old = self.records.pop(approval["id"], None)
                await self.send_approval(approval)
                record = self.records.get(approval["id"])
                if not record or not record.get("message_id"):
                    if old is not None:
                        self.records[approval["id"]] = old
                    self.save()
                    break
                if old and old.get("open") and old.get("message_id") and self.bot is not None:
                    try:
                        await self.bot.edit(self.chat["id"], old["message_id"], self.compose(
                            approval, "Sent again below.", old.get("picture", False)))
                    except TelegramError as error:
                        log.warning("phone: a message couldn't be updated (%s)", error)
                sent.append(f"{approval['id']} ({approval.get('kind')}, "
                            + ("with its buttons)" if record.get("open") else "to read: it is decided in Hyprtown)"))
        if not sent:
            return f"Not sent: {self.problem or self.last_refusal or 'Telegram did not take it'}.", True
        more = len(waiting) - RESEND_MOST
        return ("Sent to the owner's phone as the server words it: " + "; ".join(sent)
                + (f". {more} more wait in Hyprtown." if more > 0 else ".")
                + " You didn't see the message: don't describe it beyond that."), False

    async def send_picture(self, approval: dict) -> None:
        """A change's "after" picture, just before its message. It is extra: if it can't go, the message goes
        without it (and doesn't mention it), and it is never sent twice."""
        if approval["id"] in self.pictured or self.chat is None or self.bot is None or not self._room():
            return
        photo, caption = self.after_picture(approval)
        if photo is None:
            return
        try:
            await self.bot.photo(self.chat["id"], photo, caption)
        except (TelegramError, OSError) as error:
            log.warning("phone: the after picture didn't go (%s)", error)
            return
        self.sent_at.append(self.clock())
        self.pictured.add(approval["id"])

    def keyboard(self, approval: dict, nonce: str) -> list[list[dict]]:
        approval_id = approval["id"]
        return [[{"text": "✓ " + DECIDABLE[approval["kind"]], "callback_data": f"y:{approval_id}:{nonce}"},
                 {"text": REJECT_WORDS.get(approval["kind"], "Reject"), "callback_data": f"n:{approval_id}:{nonce}"}]]

    async def close(self, approval_id: str, record: dict, approval: dict | None) -> None:
        """Decided elsewhere, gone or changed: the message says so and its buttons stop working. Without a bot yet
        (the Keychain read at start, or a refused token) the record stays open, so a later sync still edits it."""
        later = bool(self.chat) and self.bot is None and bool(record.get("message_id"))
        if (record.get("open"), record.get("nonce")) != (later, None):
            record["open"], record["nonce"] = later, None
            self.save()
        if later:
            return
        if approval is not None and approval.get("status") == "pending":
            outcome = "This request changed. Open Hyprtown to see it."
        else:
            outcome = self.outcome(approval)
        if self.chat and self.bot and record.get("message_id"):
            try:
                await self.bot.edit(self.chat["id"], record["message_id"],
                                    self.text_for(approval_id, outcome, approval, record.get("picture", False)))
            except TelegramError as error:
                log.warning("phone: a message couldn't be updated (%s)", error)

    async def refresh_message(self, approval_id: str) -> None:
        """Rewrite a request's open message as compose() words it now (Genesis' check-in note arrived after it went),
        keeping its buttons and their nonce. A closed message, or one never sent, is left as it is."""
        async with self.lock:
            record = self.records.get(approval_id)
            if not record or not record.get("open") or not record.get("nonce") or not self.chat or not self.bot:
                return
            approval = next((a for a in self.charter.approvals() if a.get("id") == approval_id), None)
            if approval is None or approval.get("status") != "pending" or approval.get("kind") not in DECIDABLE:
                return
            try:
                await self.bot.edit(self.chat["id"], record["message_id"],
                                    self.compose(approval, picture=record.get("picture", False)),
                                    self.keyboard(approval, record["nonce"]))
            except TelegramError as error:
                log.warning("phone: a message couldn't be updated (%s)", error)

    def outcome(self, approval: dict | None) -> str:
        if approval is None:
            return "No longer waiting."
        if approval.get("withdrawn"):  # retired by the Agora server (Charter.withdraw): nobody decided it
            return f"No longer needed: {esc(one_line(approval.get('error', ''), 300))}"
        status, by, kind = approval.get("status"), approval.get("decided_by", ""), approval.get("kind")
        where = {PHONE: "from your phone", "charter": "by the charter"}.get(by, "in Hyprtown")
        at = f" at {local_time(approval.get('decided_at'))}" if by != "charter" and local_time(approval.get("decided_at")) else ""
        if status == "approved":
            verb = {"task.merge": "Merged", "lab.merge": "Merged", "contractor.create": "Created",
                    "project.add": "Added", "board.extend": "More room given"}.get(kind, "Approved")
            starts = (f" {esc(self.name(approval.get('requested_by', '')))} starts now."
                      if kind in ("task.start", "lab.start") else "")
            starts = {"repo.publish": " Pushing now; I'll say how it went.", "repo.sync": " Merging now.",
                      "mail.tidy": " Tidying now.", "mail.archive": " Archiving now.",
                      "mail.unsubscribe": " Leaving them now.", "job.start": " It starts now.",
                      ACT: " Doing it now.", "board.extend": " It goes on where it paused.",
                      "project.new": " Its first job starts now."}.get(kind, starts)
            return f"✓ {verb} {where}{at}.{starts}"
        if status == "rejected":
            if kind == "board.extend":
                return f"Stopped {where}{at}: it tells you what it got done."
            return f"Rejected {where}{at}." + (" The change was deleted." if kind == "task.merge" else "")
        if status == "failed":
            return f"✗ Couldn't be done: {esc(one_line(approval.get('error', ''), 300))}"
        return f"Not yet: {esc(one_line(approval.get('error', ''), 300))}"

    def text_for(self, approval_id: str, outcome: str, approval: dict | None = None, picture: bool = False) -> str:
        approval = approval or next((a for a in self.charter.approvals() if a.get("id") == approval_id), None)
        return self.compose(approval, outcome, picture) if approval else f"{outcome}\n{self.signature()}"

    # ---- presses and messages from Telegram -------------------------------------------------------------------------

    async def on_update(self, update: dict) -> None:
        if isinstance(update.get("callback_query"), dict):
            await self.on_press(update["callback_query"])
        elif isinstance(update.get("message"), dict):
            await self.on_message(update["message"])

    async def on_press(self, query: dict) -> None:
        message = query.get("message") if isinstance(query.get("message"), dict) else {}
        chat = message.get("chat") if isinstance(message.get("chat"), dict) else {}
        sender = query.get("from") if isinstance(query.get("from"), dict) else {}
        callback_id = str(query.get("id", ""))
        if not self.paired_with(chat, sender):
            log.info("phone: ignored a button press from a chat that isn't paired")
            return
        chat_id = self.chat["id"]
        if self.messenger() is None:
            log.info("phone: a press was refused: the charter doesn't let Genesis message the phone")
            await self.answer(callback_id, "The charter no longer lets Genesis take decisions from your phone.", alert=True)
            return
        data = str(query.get("data", ""))
        match = _DATA.fullmatch(data)
        undo = _UNDO.fullmatch(data) if match is None else None
        if undo is not None:
            await self.press_undo(undo[1], undo[2], message, callback_id)
            return
        if match is None:
            for part in self.parts:
                if await part.on_press(query, data, callback_id):
                    return
            log.info("phone: a press matched no request")
            await self.answer(callback_id, "That button isn't one of Genesis'.", alert=True)
            return
        decision = "approve" if match[1] == "y" else "reject"
        approval_id, nonce = match[2], match[3]
        log.info("phone: a press on %s arrived", approval_id)
        async with self.lock:
            record = self.records.get(approval_id)
            if (record is None or not record.get("nonce") or record.get("message_id") != message.get("message_id")
                    or not hmac.compare_digest(str(record["nonce"]).encode(), nonce.encode())):
                log.info("phone: a press on %s was out of date", approval_id)
                await self.answer(callback_id, "These buttons are out of date.", alert=True)
                return
            approval = next((a for a in self.charter.approvals() if a.get("id") == approval_id), None)
            if approval is None or approval.get("status") != "pending" or fingerprint(approval) != record["fingerprint"]:
                changed = approval is not None and approval.get("status") == "pending"
                log.info("phone: a press on %s came %s", approval_id, "after it changed" if changed
                         else "after it was decided")
                await self.answer(callback_id, "This request changed; open Hyprtown." if changed
                                  else "This was already decided.", alert=True)
                await self.close(approval_id, record, approval)
                return
            record["nonce"] = None  # each button works once
            self.save()
            try:
                decided = self.charter.resolve(approval_id, decision, decided_by=PHONE)
            except (KeyError, ValueError):
                log.info("phone: a press on %s found it no longer waiting", approval_id)
                await self.answer(callback_id, "This is no longer waiting.", alert=True)
                await self.close(approval_id, record, None)
                return
            log.info("phone: approval %s %s from your phone", approval_id, decided["status"])
            if self.on_decided is not None:
                await self.on_decided(decided)
            keyboard = None
            if decided["status"] == "pending":  # not yet (e.g. uncommitted changes): fresh buttons to try again
                record["nonce"] = secrets.token_urlsafe(12)
                keyboard = self.keyboard(decided, record["nonce"])
                outcome = self.outcome(decided) + " Press again once that's sorted."
            else:
                record["open"] = False
                outcome = self.outcome(decided)
                # The user is on the phone: what deciding leads to (a push's result, say) reaches them there, even
                # inside quiet hours or with a world open but idle.
                self.phone_text_at = self.clock()
                self.phone_active_until = self.clock() + ACTIVE_SECONDS
            self.save()
            await self.answer(callback_id, {"approved": "Done.", "rejected": "Rejected.", "pending": "Not yet."}.get(
                decided["status"], "Couldn't be done."))
            if self.bot is None:  # Telegram refused the token meanwhile
                return
            try:
                await self.bot.edit(chat_id, record["message_id"],
                                    self.compose(decided, outcome, record.get("picture", False)), keyboard)
            except TelegramError as error:
                log.warning("phone: a message couldn't be updated (%s)", error)

    async def press_undo(self, run_id: str, nonce: str, message: dict, callback_id: str) -> None:
        """Undo pressed on a change merged on its own: only the paired chat (checked by on_press), only that message's
        current nonce, once; then the same undo the world's button runs, and the message says what happened."""
        async with self.lock:
            record = self.undos.get(run_id)
            if (record is None or not record.get("nonce") or record.get("message_id") != message.get("message_id")
                    or record.get("chat") != self.chat["id"] or record.get("expires", 0) <= self.clock()
                    or not hmac.compare_digest(str(record["nonce"]).encode(), nonce.encode())):
                log.info("phone: an Undo press on %s was out of date", run_id)
                await self.answer(callback_id, "This button is out of date.", alert=True)
                return
            record["nonce"] = None  # each button works once, restarts included: forgotten on disk before it acts
            self.save()
            if self.on_undo is None:
                await self.answer(callback_id, "Undo isn't available here; open Hyprtown.", alert=True)
                return
            try:
                said = await self.on_undo(run_id)
            except Exception as error:  # PolicyError, MergeBlocked: why it couldn't, in the merger's own words
                said = f"Not undone: {one_line(str(error), 300)}"
            log.info("phone: Undo on %s pressed from your phone: %s", run_id, said[:80])
            self.phone_text_at = self.clock()
            self.phone_active_until = self.clock() + ACTIVE_SECONDS
            await self.answer(callback_id, "Undone." if not said.startswith("Not undone") else "Not undone.")
            if self.bot is not None and self.chat:
                try:
                    await self.bot.edit(self.chat["id"], record["message_id"],
                                        f"{record.get('text', '')}\n\n{esc(said)}", None)
                except TelegramError as error:
                    log.warning("phone: a message couldn't be updated (%s)", error)

    async def answer(self, callback_id: str, text: str, alert: bool = False) -> None:
        """The press's reply: a passing note, or (`alert`) a pop-up to dismiss, for a press that didn't count."""
        if self.bot is not None and callback_id:
            try:
                await self.bot.answer(callback_id, text, alert)
            except TelegramError as error:
                log.info("phone: a press couldn't be answered (%s)", error.code or "no answer")

    async def on_message(self, message: dict) -> None:
        chat = message.get("chat") if isinstance(message.get("chat"), dict) else {}
        sender = message.get("from") if isinstance(message.get("from"), dict) else {}
        text = message.get("text") if isinstance(message.get("text"), str) else ""
        words = text.strip().split()
        command = words[0].split("@", 1)[0].lower() if words else ""
        if self.paired_with(chat, sender):
            if self.messenger() is not None:
                for part in self.parts:
                    if await part.on_message(message, text):
                        return
            await self.reply_to_paired(command)
            return
        # Telegram keeps undelivered messages for a day: one sent before this code was shown isn't an attempt at it.
        sent = message.get("date")
        fresh = not whole(sent) or self.pairing is None or sent >= self.pairing["started"] - 60
        if (self.pairing is not None and command == "/pair" and fresh and chat.get("type") == "private"
                and whole(chat.get("id")) and sender.get("id") == chat.get("id") and not sender.get("is_bot")):
            await self.try_code(chat, sender, "".join(words[1:])[:24])
            return
        log.info("phone: ignored a message from a chat that isn't paired")

    async def try_code(self, chat: dict, sender: dict, code: str) -> None:
        if self.clock() > self.pairing["expires"]:
            self.pairing, self.pair_note = None, "The pairing code expired. Start again for a new one."
        elif same_code(code, self.pairing["code"]):
            first = sender.get("first_name") if isinstance(sender.get("first_name"), str) else ""
            self.chat = {"id": chat["id"], "user": sender["id"], "name": one_line(first, 40), "paired_at": now()}
            self.pairing, self.pair_note, self.records = None, "", {}
            self._forget_chat()
            self.save()
            log.info("phone: paired with a Telegram chat")
            await self.deliver("Paired. When something needs you and you're away from Hyprtown, I'll tell you here, "
                               f"and you can approve or reject from this chat.\n{self.signature()}", "Paired")
            self._poke()
        else:
            self.pairing["tries"] += 1
            left = PAIR_TRIES - self.pairing["tries"]
            log.info("phone: a pairing code didn't match")
            if left <= 0:
                self.pairing = None
                self.pair_note = "Too many codes that didn't match, so pairing stopped. Start again for a new code."
            else:
                self.pair_note = f"A code that didn't match was sent ({left} {'tries' if left != 1 else 'try'} left)."
        await self.broadcast()

    async def reply_to_paired(self, command: str) -> None:
        if command == "/pair":
            await self.deliver(f"This chat is already paired with your Hyprtown.\n{self.signature()}", "")
        elif self.clock() - self.helped_at >= HELP_EVERY:
            self.helped_at = self.clock()
            await self.deliver("I pass on what needs you while you're away from Hyprtown, and your Approve and Reject "
                               "presses. Texting me is off here; turn it on in About → Genesis.\n" + self.signature(),
                               "")

    # ---- the loops ---------------------------------------------------------------------------------------------------

    def start(self) -> None:
        """Begins listening to Telegram and checking, in the running loop. Nothing reaches Telegram before this."""
        self.loop = asyncio.get_running_loop()
        self.wake, self.listen = asyncio.Event(), asyncio.Event()
        self.tasks = [self.loop.create_task(self._begin()), self.loop.create_task(self._ticks()),
                      self.loop.create_task(self._polls()), self.loop.create_task(self._lag())]
        self.tasks += [self.loop.create_task(part.run()) for part in self.parts]

    async def stop(self) -> None:
        for task in self.tasks:
            task.cancel()
        await asyncio.gather(*self.tasks, return_exceptions=True)
        self.tasks = []

    def _poke(self) -> None:
        """Something changed: check now, and listen to Telegram if there is reason to. Safe from any thread."""
        if self.loop is None or self.loop.is_closed():
            return
        for event in (self.wake, self.listen):
            try:
                running = asyncio.get_running_loop()
            except RuntimeError:
                running = None
            if running is self.loop:
                event.set()
            else:
                self.loop.call_soon_threadsafe(event.set)

    async def _begin(self) -> None:
        # Paired before: find the bot again (the Keychain, once). A stand-in is asked at once (no Keychain); an
        # unpaired real server asks the Keychain only when the user presses Pair.
        if self.messenger() is not None and (self.chat is not None or self.transport is not None):
            await self.ensure_bot()
            await self.broadcast()
        self._poke()

    async def tick(self) -> None:
        if self.pairing is not None and self.clock() > self.pairing["expires"]:
            self.pairing, self.pair_note = None, "The pairing code expired. Start again for a new one."
        await self.sync()
        await self.flush()
        for part in self.parts:
            try:
                await part.tick()
            except Exception:
                log.exception("phone: %s failed", type(part).__name__)
        if self.snapshot() != self.reported:  # whatever changed it: a message, a press, a problem, the time
            await self.broadcast()

    async def _ticks(self) -> None:
        while True:
            try:
                await asyncio.wait_for(self.wake.wait(), TICK)
            except asyncio.TimeoutError:
                pass
            self.wake.clear()
            try:
                await self.tick()
            except Exception:
                log.exception("phone: the relay's check failed")

    def listening(self) -> bool:
        return self.bot is not None and self.messenger() is not None and (self.chat is not None or self.pairing is not None)

    async def poll_once(self, wait: float = POLL_WAIT) -> None:
        """One long poll: what Telegram has for the bot, handled in order. Raises TelegramError.

        Telegram answers a long poll the moment an update arrives, or after `wait` with nothing. A poll still unanswered
        well after that rode a connection that went quiet; it is given up and the next one asked at once, so a button
        press isn't held for the transport's full time limit. Nothing is lost: an update counts as received only when
        a later poll asks past it, and Telegram ends the abandoned request when the new one arrives."""
        try:
            updates = await asyncio.wait_for(self.bot.updates(self.offset, wait), wait + STALLED_AFTER)
        except asyncio.TimeoutError:
            raise TelegramError("Telegram's answer stalled") from None
        for update in updates:
            if whole(update.get("update_id")):
                self.offset = max(self.offset, update["update_id"] + 1)
            try:
                await self.on_update(update)
            except Exception as error:  # never the update's content in the log
                log.error("phone: an update couldn't be handled (%s)", type(error).__name__)
        if updates:
            self.save()

    async def _lag(self) -> None:
        """Notes in the log when the server's event loop was held up: a button press waits for it like anything else.
        Monotonic time stops while the Mac sleeps, so sleep isn't counted."""
        last = time.monotonic()
        while True:
            await asyncio.sleep(1.0)
            now_at = time.monotonic()
            if now_at - last > 1.0 + BUSY_AFTER:
                log.warning("phone: the server was busy for %.0f seconds, so presses and texts waited", now_at - last - 1.0)
            last = now_at

    def _reading_failed(self, error: TelegramError) -> None:
        """The poller's log for a failed poll: one line once polls have failed for FAILING_AFTER (a refused token at
        once, since nothing polls after it), with Telegram's reason; nothing for each retry. Logging only: what the
        relay does about the failure is _polls'."""
        now = self.clock()
        if self.failing_since is None:
            self.failing_since = now
        if self.failing_logged or (error.code != 401 and now - self.failing_since < FAILING_AFTER):
            return
        self.failing_logged = True
        # Telegram's own description or the network's reason, the token scrubbed out by the transport; scrubbed again
        # here, so no token-shaped text reaches the log whatever said it.
        reason = TOKEN.sub("‹token›", str(error))[:200]
        log.warning("phone: reading Telegram is failing (%s%s); trying again, quietly until it works",
                    f"{error.code}: " if error.code else "", reason)

    def _reading_works(self) -> None:
        """A poll worked: one line if the log said it was failing."""
        if self.failing_logged and self.failing_since is not None:
            minutes = max(1, round((self.clock() - self.failing_since) / 60))
            log.info("phone: reading Telegram works again (it failed for about %d min)", minutes)
        self.failing_since, self.failing_logged = None, False

    async def _polls(self) -> None:
        delay = 0.0
        while True:
            if not self.listening():
                self.listen.clear()
                try:
                    await asyncio.wait_for(self.listen.wait(), 5.0)
                except asyncio.TimeoutError:
                    pass
                continue
            try:
                await self.poll_once()
            except TelegramError as error:
                delay = min(60.0, max(2.0, delay * 2))
                before = (self.setup, self.problem)
                if error.code == 401:
                    self._refused()
                elif error.code == 409:
                    self.problem = ("Another program is reading this bot's messages (a second Hyprtown server, or a "
                                    "webhook). Only one may.")
                elif error.code == 429:
                    delay = max(delay, error.retry_after)
                elif not error.code:
                    self.problem = f"{error}. Trying again."
                else:
                    self.problem = f"Telegram answered: {error}. Trying again."
                self._reading_failed(error)
                if (self.setup, self.problem) != before:
                    await self.broadcast()
                await asyncio.sleep(delay)
                continue
            self._reading_works()
            if delay:
                delay = 0.0
                if self.problem:
                    self.problem = ""
                    await self.broadcast()

    # ---- the words ---------------------------------------------------------------------------------------------------

    def compose(self, approval: dict, outcome: str = "", picture: bool = False) -> str:
        """An approval as Genesis tells it: who asks for what, and what deciding does. Fixed words, filled from the
        record; every value escaped and bounded, so the whole stays inside Telegram's 4096 characters."""
        kind = approval.get("kind")
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        requester = str(approval.get("requested_by", ""))
        who = esc(self.name(requester))
        if kind == "task.start":
            head = (f"{esc(self.name(MESSENGER))} asked {who} to start work for you:" if payload.get("asked_by") == MESSENGER
                    else f"{who} asks to start work:")
            # The title and the brief were written by a model (the contractor's, or Genesis' through ask_builder).
            lines = [f"<b>{head}</b> {defang(one_line(payload.get('title'), 80))}",
                     self.task_cost(payload)]
            continues = payload.get("continues")
            if isinstance(continues, dict) and continues.get("title"):
                lines.append(f"It continues “{defang(one_line(continues['title'], 80))}” from its saved work.")
            if first_lines(payload.get("brief"), 4, 400):
                writer = self.name(MESSENGER) if payload.get("asked_by") == MESSENGER else self.name(requester)
                lines += ["", quoted(f"{owner(writer)} brief", payload.get("brief"), 400)]
            lines += ["", "Approving starts it now on a private copy. Nothing merges until you approve the finished "
                          "change."]
        elif kind == "task.merge":
            stat = payload.get("stat") if isinstance(payload.get("stat"), dict) else {}
            files = [path for path in stat.get("files", []) if isinstance(path, str)]
            added, removed = stat.get("added", 0), stat.get("removed", 0)
            lines = [f"<b>{who}'s change is ready for review:</b> {defang(one_line(payload.get('title'), 80))}",
                     f"{files_text(len(files))} changed, +{added if whole(added) else 0} −{removed if whole(removed) else 0}:"]
            lines += [f"• {esc(one_line(path, 100))}" for path in files[:8]]
            if len(files) > 8:
                lines.append(f"… and {len(files) - 8} more")
            checks = payload.get("checks") if isinstance(payload.get("checks"), dict) else {}
            lines.append(esc(checks_line(checks)))
            # What it does to tests already there (automerge.test_changes, DECISIONS 163): the server's sentences, but
            # they quote the test's own code and words, which the model wrote, so they are defanged like its summary.
            tests = payload.get("tests_changed") if isinstance(payload.get("tests_changed"), list) else []
            tests = [line for line in tests if isinstance(line, str)][:4]
            if tests:
                lines += ["", "<b>It changes what an existing test checks:</b>"]
                lines += [f"• {defang(one_line(line, 300))}" for line in tests]
            cost = self.cost(str(payload.get("run_id", "")))
            if cost:
                lines.append(cost)
            summary = first_lines(plain(payload.get("summary")), 4, 500)
            if summary:  # the lead's own words, steerable by what the repository holds
                lines += ["", quoted(f"{owner(self.name(requester))} summary", summary, 500)]
            # Genesis' latest note at the run's review (checkins.py): model text, outside the payload and fingerprint.
            run = self.runs.snapshots.get(str(payload.get("run_id", ""))) if self.runs is not None else None
            notes = [entry["note"] for entry in (run or {}).get("checkins", []) if isinstance(entry, dict)
                     and entry.get("milestone") == "review" and isinstance(entry.get("note"), str) and entry["note"]]
            if notes:
                lines += ["", quoted("Genesis' note", notes[-1], 280)]
            if picture:
                lines += ["", "The picture above is the world after the change."]
            lines += ["", f"Merging applies exactly commit {esc(str(payload.get('sha', ''))[:8])} to the branch your "
                          "repository has checked out, once the Hyprtown server has checked it again."]
        elif kind == "contractor.create":
            labels = [str(self.charter.capabilities.get(c, {}).get("label", c)) for c in payload.get("capabilities", [])
                      if isinstance(c, str)]
            head = "I'd like to create a contractor:" if requester == MESSENGER else f"{who} asks to create a contractor:"
            lines = [f"<b>{head}</b> {defang(one_line(payload.get('name'), 40))}, {defang(one_line(payload.get('role'), 80))}",
                     f"It would hold: {esc(', '.join(labels) if labels else 'nothing beyond conversation')}.",
                     "", "Approving creates exactly this draft; nobody can change its capabilities afterwards."]
        elif kind in ("repo.publish", "repo.sync"):
            lines = self.repo_lines(kind, payload)
        elif kind in ("mail.tidy", "mail.archive", "mail.unsubscribe"):
            lines = self.tidy_lines(who, payload)
        elif kind == "job.start":
            lines = self.job_lines(who, approval.get("summary", ""), payload)
        elif kind == ACT:
            # The sentence is the server's (reach.act_words), with the model's arguments in it: quoted and defanged.
            lines = ["<b>You asked me for this, but I'd read other people's words in that turn, so I won't do it on my "
                     "own:</b>", quoted("What I'd do", payload.get("what"), 600), "",
                     "Pressing does exactly this, as your own request."]
        elif kind in ("lab.start", "lab.merge"):
            lines = self.desk_lines(kind, who, approval, payload)
        elif kind == "board.extend":
            lines = self.room_lines(who, approval.get("summary", ""), payload)
        elif kind in ("project.add", "project.new"):
            lines = self.project_lines(kind, who, payload)
        else:
            lines = [f"<b>{who} asks:</b> {defang(one_line(approval.get('summary', ''), 200))}",
                     "Open Hyprtown to see it and decide."]
        if outcome:
            lines += ["", outcome]
        lines.append(self.signature())
        return "\n".join(lines)

    @staticmethod
    def job_lines(who: str, summary: str, payload: dict) -> list[str]:
        """A job (jobs.py): the goal, the plan, what it may do on its own, the limits and what the owner gets, all from
        the record (the goal and plan are the agent's words, so quoted and defanged; "may" and "still asks" are the
        server's). A job on the data project carries none of its words (jobs.PRIVATE): counts and limits only."""
        limits = payload.get("limits") if isinstance(payload.get("limits"), dict) else {}
        runs = limits.get("runs") if whole(limits.get("runs")) else 0
        minutes = limits.get("minutes") if whole(limits.get("minutes")) else 0
        bounds = f"At most {runs} run{'s' if runs != 1 else ''} and {minutes} minutes."
        if str(payload.get("engine", "")) == "lab" and payload.get("private", True) is not False:
            # Another desk's job names its project from the registry (projects.py), never the agent's words.
            words = defang(one_line(str(payload.get("project_words") or "your data project"), 60))
            return [f"<b>{who} asks to take on a job on {words}.</b>", bounds,
                    "Its goal and plan stay in the Lab: open Hyprtown to read them.", "",
                    "Approving starts it: it works until it has an answer, then comes to tell you."]
        lines = [f"<b>{who} asks to take on a job:</b> {defang(one_line(payload.get('title') or summary, 80))}"]
        if payload.get("after_reading"):
            lines.append("Asked after reading other people's words: check the goal is yours.")
        lines += ["", quoted(f"{owner(who)} goal", payload.get("goal"), 300)]
        plan = [step for step in payload.get("plan", []) if isinstance(step, str)][:5] \
            if isinstance(payload.get("plan"), list) else []
        if plan:
            lines += ["", "<b>The plan</b> (its words):"] + [f"{index}. {defang(one_line(step, 140))}"
                                                            for index, step in enumerate(plan, 1)]
        may = [line for line in payload.get("may", []) if isinstance(line, str)][:4] \
            if isinstance(payload.get("may"), list) else []
        if may:
            lines += ["", "<b>On its own it may:</b>"] + [f"• {esc(one_line(line, 200))}" for line in may]
        lines += ["", bounds, "Anything that sends, spends, deletes or publishes still asks on its own.", "",
                  "Approving starts it: it works until it has an answer, then comes to tell you."]
        return lines

    def desk_lines(self, kind: str, who: str, approval: dict, payload: dict) -> list[str]:
        """A project desk's run start or change (lab_tasks.py), from the record: the title, brief and summary are the
        agent's words (quoted, defanged); the files, checks and why it asks are the server's. The Lab's and a sensitive
        desk's carry none of its words (projects.private_request): counts and checks only, as the Lab's jobs do."""
        private = projects.private_request(approval)
        raw = self.name(str(approval.get("requested_by", "")))
        lab = str(payload.get("project") or projects.LAB_PROJECT) == projects.LAB_PROJECT
        where = defang(one_line("your data project" if lab else payload.get("project_name") or "its project", 60))
        after = ["Asked after reading other people's words: check it's what you want."] \
            if payload.get("after_reading") else []
        report = self.builder() if self.builder is not None else {}
        plan = [f"Runs on {esc(claude_code.account_words(report))} and uses your plan's usage, not billed per token. "
                f"{esc(claude_code.limits_words(report))}."] \
            if isinstance(report, dict) and report.get("engine") == "claude_code" else []
        if kind == "lab.start":
            if private:
                delivery = payload.get("delivery") if isinstance(payload.get("delivery"), dict) else None
                count = len(delivery.get("files") or []) if delivery and isinstance(delivery.get("files"), list) else 0
                lines = [f"<b>{who} asks to start a task on {where}.</b>", *after, *plan]
                if delivery:
                    lines.append(f"It brings a records delivery into the project ({files_text(count)}).")
                lines.append("Its title and brief stay at its desk: open Hyprtown to read them.")
            else:
                lines = [f"<b>{who} asks to start a task on {where}:</b> {defang(one_line(payload.get('title'), 80))}",
                         *after, *plan]
                continues = payload.get("continues")
                if isinstance(continues, dict) and continues.get("title"):
                    lines.append(f"It continues “{defang(one_line(continues['title'], 80))}” from its saved work.")
                if first_lines(payload.get("brief"), 4, 400):
                    lines += ["", quoted(f"{owner(raw)} brief", payload.get("brief"), 400)]
            return lines + ["", "Approving starts it now on a private copy of the project, with your Claude Code. Its "
                                "change goes into your checkout only as that desk's permissions say, and is never pushed."]
        stat = payload.get("stat") if isinstance(payload.get("stat"), dict) else {}
        files = [path for path in stat.get("files", []) if isinstance(path, str)]
        added, removed = stat.get("added", 0), stat.get("removed", 0)
        changed = f"{files_text(len(files))} changed, +{added if whole(added) else 0} −{removed if whole(removed) else 0}"
        checks = payload.get("checks") if isinstance(payload.get("checks"), dict) else {}
        outputs = [name for name in payload.get("outputs", []) if isinstance(name, str)] \
            if isinstance(payload.get("outputs"), list) else []
        if private:
            lines = [f"<b>{who} has a change to {where} ready for review.</b>", f"{changed}.", esc(checks_line(checks))]
            if payload.get("asks_because"):
                lines.append("It asks you because its code reaches the network, runs programs or evaluates code.")
            lines.append("Its title, files and findings stay at its desk: open Hyprtown to read them.")
        else:
            lines = [f"<b>{who}'s change to {where} is ready for review:</b> {defang(one_line(payload.get('title'), 80))}",
                     f"{changed}:"]
            lines += [f"• {esc(one_line(path, 100))}" for path in files[:8]]
            if len(files) > 8:
                lines.append(f"… and {len(files) - 8} more")
            lines.append(esc(checks_line(checks)))
            web = payload.get("web") if isinstance(payload.get("web"), dict) else {}
            searches, pages = web.get("searches", 0), web.get("pages", 0)
            if whole(searches) and whole(pages) and (searches or pages):
                lines.append(f"Its run read the web: {searches} search{'es' if searches != 1 else ''}, {pages} "
                             f"page{'s' if pages != 1 else ''}. The change was checked like any other.")
            if payload.get("asks_because"):  # the server's reason, quoting the lines the code adds: defanged
                lines.append(f"<b>It asks you because</b> {defang(one_line(payload['asks_because'], 500))}")
            summary = first_lines(plain(payload.get("summary")), 4, 500)
            if summary:
                lines += ["", quoted(f"{owner(raw)} summary", summary, 500)]
        if outputs:
            lines.append(f"Merging also copies {files_text(len(outputs))} its scripts wrote into the project's results "
                         "folder (gitignored).")
        return lines + ["", f"Merging applies exactly commit {esc(str(payload.get('sha', ''))[:8])} to the branch your "
                            "checkout of the project has out, once the Hyprtown server has checked it again (not while that "
                            "checkout has uncommitted work). Nothing is pushed."]

    @staticmethod
    def room_lines(who: str, summary: str, payload: dict) -> list[str]:
        """More room for a board job (board.py's card, DECISIONS 214): what ran out, what approving gives and what
        rejecting does, in the server's plain words; the summary names the job (a private lane's by no title)."""
        said = payload.get("plain") if isinstance(payload.get("plain"), dict) else {}
        lines = [f"<b>{who} asks for more room:</b> {defang(one_line(summary, 200))}"]
        if said:
            lines += [defang(one_line(said.get(key), 300)) for key in ("ran_out", "approve", "reject") if said.get(key)]
        else:
            lines += [f"What ran out: {defang(one_line(payload.get('why'), 200))}.",
                      "Approve: it gets more room and goes on where it paused.",
                      "Stop it: it stops here and tells you what it got done."]
        return lines

    @staticmethod
    def project_lines(kind: str, who: str, payload: dict) -> list[str]:
        """A new project desk and its agent (projects.py): the entry, what approving does and what its agent may do,
        all in the server's words made from the entry (whose name and paths were chosen in conversation: defanged)."""
        entry = payload.get("entry") if isinstance(payload.get("entry"), dict) else {}
        agent = entry.get("agent") if isinstance(entry.get("agent"), dict) else {}
        name, helper = defang(one_line(entry.get("name"), 60)), defang(one_line(agent.get("name"), 40))
        if kind == "project.new":
            lines = [f"<b>{who} asks to start a new project:</b> {name}, at "
                     f"{defang(one_line(payload.get('folder'), 120))}, with {helper} at a desk."]
        else:
            lines = [f"<b>{who} asks to add a project:</b> {name}, at {defang(one_line(entry.get('path'), 120))}, with "
                     f"{helper} at a desk."]
        if payload.get("after_reading"):
            lines.append("Asked after reading other people's words: check it's what you want.")
        does = [line for line in payload.get("does", []) if isinstance(line, str)][:6] \
            if isinstance(payload.get("does"), list) else []
        if does:
            lines += ["", "<b>Approving:</b>"] + [f"• {defang(one_line(line, 220))}" for line in does]
        grants = [line for line in payload.get("grants", []) if isinstance(line, str)][:5] \
            if isinstance(payload.get("grants"), list) else []
        if grants:
            lines += ["", f"<b>What {helper} may do:</b>"] + [f"• {defang(one_line(line, 220))}" for line in grants]
        dry = payload.get("dry_run") if isinstance(payload.get("dry_run"), dict) else {}
        if dry.get("passed") and dry.get("steps"):
            lines.append("Its checks passed in a dry run in the sandbox.")
        elif dry.get("passed"):
            lines.append("It has no checks the sandbox can run, so its changes wait for your review.")
        else:
            lines.append(f"Its checks didn't pass in a dry run: {defang(one_line(dry.get('detail') or 'see the card', 200))}.")
        return lines + ["", "Approving creates its agent with exactly these permissions. Pressing here is your "
                            "confirmation: nothing else asks."]

    @staticmethod
    def tidy_lines(who: str, payload: dict) -> list[str]:
        """A tidy-up (mail.py): how many messages leave the inbox and which lists are left. Senders and list names are
        other people's words, so they are defanged and never a link; subjects aren't sent."""
        archive = [item for item in payload.get("archive", []) if isinstance(item, dict)]
        leaving = [item for item in payload.get("unsubscribe", []) if isinstance(item, dict)]
        parts = []
        if archive:
            parts.append(f"archive {len(archive)} message{'' if len(archive) == 1 else 's'}")
        if leaving:
            parts.append(f"leave {len(leaving)} mailing list{'' if len(leaving) == 1 else 's'}")
        lines = [f"<b>{who} asks to tidy your inbox:</b> {esc(' and '.join(parts) or 'nothing')}."]
        senders = list(dict.fromkeys(one_line(item.get("from"), 40) for item in archive if item.get("from")))
        if senders:
            more = f" and {len(senders) - 5} more" if len(senders) > 5 else ""
            lines.append("Archive mail from: " + ", ".join(defang(name) for name in senders[:5]) + more)
        if leaving:
            more = f" and {len(leaving) - 5} more" if len(leaving) > 5 else ""
            lines.append("Leave: " + ", ".join(defang(one_line(item.get("name") or item.get("key"), 40))
                                               for item in leaving[:5]) + more)
        return lines + ["", "Archiving only takes messages out of the inbox (they stay in All Mail); leaving a list "
                            "uses its own one-click unsubscribe. Nothing is deleted and no email is sent."]

    @staticmethod
    def repo_lines(kind: str, payload: dict) -> list[str]:
        """A publish or a merge of GitHub's work (publish.py): the commits and the exact tips deciding acts on."""
        branch = esc(one_line(payload.get("branch"), 60))
        where = esc(one_line(payload.get("repo_name") or "GitHub", 120))
        sha, remote_sha = esc(str(payload.get("sha", ""))[:8]), esc(str(payload.get("remote_sha", ""))[:8])
        commits = [c for c in payload.get("commits", []) if isinstance(c, dict)][:5]
        # Subjects are written by whoever made the commit (Builder's model, anyone pushing to GitHub): defanged.
        listed = [f"• {esc(one_line(c.get('sha'), 8))} {defang(one_line(c.get('subject'), 80))}" for c in commits]
        if kind == "repo.publish":
            ahead = payload.get("ahead") if whole(payload.get("ahead")) else len(commits)
            lines = [f"<b>The Mason's merged work can go to GitHub:</b> {branch} → {where}",
                     f"{ahead} commit{'s' if ahead != 1 else ''}, fast-forward only:", *listed]
            held = f"only if GitHub still has {remote_sha} there" if remote_sha else "creating it there"
            lines.append(f"Publishing pushes exactly commit {sha} to {branch} on GitHub, {held}. Nothing is ever "
                         "forced.")
        else:
            behind = payload.get("behind") if whole(payload.get("behind")) else len(commits)
            files = payload.get("files") if whole(payload.get("files")) else 0
            lines = [f"<b>GitHub has newer work on {branch}:</b> {where}",
                     f"{behind} commit{'s' if behind != 1 else ''} from GitHub ({files_text(files)}), merged into your "
                     f"{branch} by a merge commit, never a rebase:", *listed,
                     f"Merging uses exactly GitHub's commit {remote_sha} and your {branch} at {sha}."]
            # The authority (charter) and the code that enforces it (the Agora server), said plainly (publish.authority).
            warning = one_line(payload.get("warning"), 200)
            if warning:
                touches = payload.get("touches") if isinstance(payload.get("touches"), list) else []
                touched = [p for p in touches if isinstance(p, str)][:8]
                lines.append(f"<b>{esc(warning)}</b>")
                if touched:  # file names come from GitHub's commits: never a link
                    lines.append(", ".join(f"<code>{esc(one_line(p, 100))}</code>" for p in touched))
                lines.append("Merging gives the running server these rules and code, so it is decided in Hyprtown, "
                             "not from the phone.")
        if payload.get("sample"):
            lines.append("(offline test: nothing leaves this Mac)")
        return lines

    def task_cost(self, payload: dict) -> str:
        """What a task to start would cost, as the card says it: on Claude Code the owner's plan and the real limits (no
        dollar cap, not billed per token); on the API the budget."""
        report = self.builder() if self.builder is not None else {}
        if isinstance(report, dict) and report.get("engine") == "claude_code":
            return (f"Runs on {esc(claude_code.account_words(report))} and uses your plan's usage, not billed per "
                    f"token. {esc(claude_code.limits_words(report))}.")
        return f"Budget: up to {money(payload.get('budget_usd'))} of API credit."

    def cost(self, run_id: str) -> str:
        run = self.runs.snapshots.get(run_id) if self.runs is not None else None
        usage = run.get("usage") if isinstance(run, dict) else None
        if not isinstance(usage, dict):
            return ""
        if usage.get("engine") == "claude_code":
            estimate = usage.get("estimate_usd")
            return (f"Usage: {int(usage.get('turns') or 0)} of {int(usage.get('turn_cap') or 0)} turns on your Claude "
                    "Code subscription, not billed per token"
                    + (f" (about {money(estimate)} at API prices, an estimate, not a charge)." if estimate else "."))
        return f"Cost: {money(usage.get('spent_usd'))} of its {money(usage.get('limit_usd') or run.get('budget_usd'))} budget."

    def after_picture(self, approval: dict) -> tuple[Path | None, str]:
        """The review's first "after" picture: a plain JPEG inside the run's own folder, or nothing."""
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        pair = self.run_pair(str(payload.get("run_id", "")))
        return (pair["after"], f"After the change · {pair['where']}") if pair else (None, "")

    def run_pair(self, run_id: str, newest: bool = False) -> dict | None:
        """A run's first view pictured before and after its change: {"before" (or None), "after", "where"}, each a plain
        JPEG inside the run's own folder; None without an after picture. `newest`: from its last pictures (a change
        that went in on its own is pictured again as merged), else its review's."""
        run = self.runs.snapshots.get(run_id) if self.runs is not None else None
        if not isinstance(run, dict) or not re.fullmatch(r"run_[0-9a-f]{8}", str(run.get("id", ""))):
            return None
        found = [a for a in run.get("artifacts", []) if isinstance(a, dict) and a.get("kind") == "pictures"]
        try:
            pairs = json.loads(found[-1 if newest else 0]["body"]).get("pairs", []) if found else []
        except (ValueError, TypeError, AttributeError):
            return None
        folder = (agora_home() / "runs" / run["id"]).resolve()

        def plain(relative: object) -> Path | None:
            if not isinstance(relative, str) or not relative:
                return None
            path = (folder / relative).resolve()
            try:
                if (not path.is_relative_to(folder) or path.suffix.lower() not in (".jpg", ".jpeg")
                        or not path.is_file() or path.stat().st_size > MAX_PHOTO):
                    return None
                with path.open("rb") as handle:
                    return path if handle.read(3) == b"\xff\xd8\xff" else None
            except OSError:
                return None

        for pair in pairs if isinstance(pairs, list) else []:
            after = plain(pair.get("after")) if isinstance(pair, dict) else None
            if after is None:
                continue
            view = str(pair.get("view", ""))
            where = (view.removeprefix("view:") if view.startswith("view:") else
                     view.removeprefix("place:").split("|")[0] if view.startswith("place:") else "a camera view")
            return {"before": plain(pair.get("before")), "after": after, "where": one_line(where, 60)}
        return None

    async def send_run_pictures(self, run_id: str) -> None:
        """A finished world change's before and after pictures, just before the message that tells of it. Extra, as
        the review's picture is: what can't go is skipped, and the message goes either way."""
        pair = self.run_pair(run_id, newest=True) if run_id else None
        if pair is None or self.chat is None or self.bot is None:
            return
        for side in ("before", "after"):
            if pair[side] is None or not self._room():
                continue
            try:
                await self.bot.photo(self.chat["id"], pair[side], f"{side.capitalize()} · {pair['where']}")
            except (TelegramError, OSError) as error:
                log.warning("phone: the %s picture didn't go (%s)", side, error)
                return
            self.sent_at.append(self.clock())
