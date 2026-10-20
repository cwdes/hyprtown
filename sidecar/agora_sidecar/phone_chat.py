"""Texting Genesis: the user's own texts from the paired Telegram chat become Genesis turns (DECISIONS 46).

A part of Genesis' phone line (relay.py, Relay.add_part). The relay hands it a text only from the paired chat and
user, and only while the charter lets Genesis message the phone; it never sees anything else.

- A text is never answered inside Telegram's poll loop: that loop handles updates one at a time, and a turn takes
  minutes, so Approve presses, answers to questions and further texts must not wait for it. on_message() only queues
  the text (or answers at once from a fixed template); run(), the part's own task, answers one text at a time through
  `converse` (Sidecar.converse_from_phone: the same transcript, busy guard and daily cap as the world's chat).
- What Genesis wrote goes back through relay.defang(): escaped, links to hosts the relay doesn't know made
  unclickable, split at Telegram's limit into at most MAX_CHUNKS messages. Replies are "chat" messages: they may not
  use the last relay.RESERVE messages of the hour, which are kept for requests, questions and notices.
- Each text opens the phone-active window (relay.phone_text_at, relay.phone_active_until) for ACTIVE_SECONDS: while
  it lasts, what needs the user goes to the phone even with a world open, and inside quiet hours. Touching the world
  ends it.
- Limits: MAX_TEXTS_PER_HOUR texts read an hour; at most MAX_QUEUED waiting; texts older than STALE_SECONDS (sent
  while the Agora server was off; Telegram replays them) are dropped unread with one line saying so.
- Text never decides anything: nothing here or in a conversation turn resolves an approval. Only buttons do.
- `/board` and `/job <name or id>` (DECISIONS 201) answer at once from fixed templates filled from the board's records
  (board_text, job_text): no model is asked and none chooses what is sent. A private lane's items (the Lab) show their
  state and counts only, never their words.
- Nothing of a text or a reply is logged or kept here; the conversation is Genesis' transcript, as in the world.
"""
from __future__ import annotations

import asyncio
import logging
import time
from collections import deque
from typing import Awaitable, Callable

from . import oversight
from .relay import ACTIVE_SECONDS, HELP_EVERY, defang, iso_at, local_time, one_line, whole

log = logging.getLogger("agora")

MAX_TEXTS_PER_HOUR = 20
MAX_QUEUED = 3
STALE_SECONDS = 600
FREE_WAIT = 120  # seconds the worker waits for a world turn of Genesis' to end
CHUNK = 3900  # characters of HTML per message (Telegram takes 4096)
MAX_CHUNKS = 4
MORE = "… (the rest is in Genesis' chat in Hyprtown)"
SIGNATURE = "— Genesis"


def help_text() -> str:
    return ("Text me here any time and I'll answer as Genesis, from what I can see in Hyprtown. My replies are written "
            "by the model and pass through Telegram's servers. Each message is a model call of a few cents; today's "
            f"limit is ${oversight.caps()['phone_chat']:.2f} (About → Genesis in Hyprtown). With the permissions you've "
            "set, I can get work done by the agents who report to me: each job follows that agent's own level, so "
            "it starts on its own and you're told, or waits for your approval. I can stop a job or give it more time, "
            "set reminders, convene your council, and send you a record word for word or a picture of the world. Ask me "
            "whether anything important came in today and I'll read you the senders and subjects (never the mail "
            "itself). I can also ask the agents who report to me a question for you (\"what does the email from Sam "
            "say?\" goes to the Mailman, which can read it); they answer read-only, and their words come back through "
            "Telegram too. In a message where I've read other people's words, what I'd do on my own goes on a card for "
            "your press instead, and work I ask for waits for your OK. Buttons approve or reject; text "
            f"never does. To answer a question I pass on, reply to that message. {SIGNATURE}")


def cap_text() -> str:
    """Why a text isn't answered: the daily cap is spent, or texting is off (a cap of 0)."""
    cap = oversight.caps()["phone_chat"]
    if cap <= 0:
        return f"Texting me here is off (About → Genesis in Hyprtown). {SIGNATURE}"
    return (f"I've used today's budget for texting (${cap:.2f}). It resets at midnight, or raise it in About → Genesis. "
            f"Requests and questions still reach you here. {SIGNATURE}")


BOARD_ITEMS = 8
JOB_ENTRIES = 6
STATE_WORDS = {"open": "open", "claimed": "taken", "working": "working", "blocked": "blocked", "claimed_done":
               "says done, being checked", "verified": "done and checked", "failed": "failed", "declined": "declined",
               "stopped": "stopped"}


def _title(board, item: dict) -> str:
    return board.private_title(item) if item.get("private") else one_line(item.get("title"), 70)


def job_status(board, item: dict) -> str:
    """For a job's item, its job's one status (jobs.status_of), else ""."""
    jobs = getattr(board, "jobs", None)
    job = jobs.get(item.get("job_id")) if jobs is not None and item.get("job_id") else None
    if job is None:
        return ""
    if job.get("private"):  # a private lane's lines stay in it: its state alone
        return jobs.status(job)["state"].replace("_", " ")
    return jobs.status_words(job)


def board_text(board) -> str:
    """/board: the open items, a line each, from the records (the template's words, the records' values)."""
    if board is None:
        return f"The board isn't running in Hyprtown right now. {SIGNATURE}"
    from .board import LIVE
    live = [i for i in sorted(board.items.values(), key=lambda i: i.get("updated_at", ""), reverse=True)
            if i["state"] in LIVE]
    if not live:
        return f"Nothing open on the board. {SIGNATURE}"
    lines = [f"Open on the board ({len(live)}):"]
    for item in live[:BOARD_ITEMS]:
        env = board.envelope_line(item)
        who = board.name(item["assignee"]) if item.get("assignee") else "nobody yet"
        status = job_status(board, item)
        if status:  # a job's item: its job's one status (DECISIONS 231)
            lines.append(f"• {_title(board, item)} ({item['id']}): {who}, {status}")
            continue
        lines.append(f"• {_title(board, item)} ({item['id']}): {STATE_WORDS.get(item['state'], item['state'])}, "
                     f"{who}, ${env['used']['dollars']:.2f} of ${env['dollars']:.2f}"
                     + (", paused" if env["paused"] else ""))
    if len(live) > BOARD_ITEMS:
        lines.append(f"…and {len(live) - BOARD_ITEMS} more on the Board page.")
    lines.append(f"/job <name or id> for one's latest entries. {SIGNATURE}")
    return "\n".join(lines)


def find_item(board, query: str):
    """An item by its id, its job's id, or words of its title (the newest match; a private lane's by id only)."""
    query = " ".join(query.split()).lower()
    if not query or board is None:
        return None
    for item in board.items.values():
        if query in (item["id"], str(item.get("job_id") or "")):
            return item
    matches = [i for i in board.items.values() if not i.get("private") and query in i["title"].lower()]
    return max(matches, key=lambda i: i.get("updated_at", ""), default=None)


def job_text(board, query: str) -> str:
    """/job <name or id>: the item's state and its last few entries, from the records. A private lane's entries go as
    their counts only (board.redacted), as they would to any reader outside it."""
    from .board import private_lane
    item = find_item(board, query)
    if item is None:
        return f"No board item matches “{one_line(query, 40)}”. /board lists them. {SIGNATURE}"
    env = board.envelope_line(item)
    status = job_status(board, item)
    who = board.name(item['assignee']) if item.get('assignee') else 'nobody yet'
    lines = [f"{_title(board, item)} ({item['id']}): {who}, {status}" if status else
             f"{_title(board, item)} ({item['id']}): {STATE_WORDS.get(item['state'], item['state'])}, {who}, "
             f"${env['used']['dollars']:.2f} of ${env['dollars']:.2f}"]
    for entry in board.entries(item["id"])[-JOB_ENTRIES:]:
        shown = board.redacted(entry) if (item.get("private") or private_lane(entry.get("from"))) else entry
        mark = " (tainted)" if entry.get("tainted") else ""
        lines.append(f"{local_time(entry.get('at'))} {board.name(entry['from'])} {entry['kind']}{mark}: "
                     f"{one_line(shown.get('text'), 200)}")
    if len(lines) == 1:
        lines.append("No entries yet.")
    return "\n".join(lines) + f"\n{SIGNATURE}"


BUSY = "I'm still answering an earlier message (here or in Hyprtown). Send that again in a moment."
QUEUE_FULL = "I'm still working through your earlier messages; send that again in a minute."
TOO_MANY = "That's a lot of messages this hour; I'll read the next one in a few minutes."
STALE = "I was offline when you wrote that, so I didn't read it. Send it again if it still matters."
NO_ROOM = ("I've sent a lot here this hour, so I'm keeping room for requests and questions. Write to me in Hyprtown, "
           "or text again in a while.")
ONLY_TEXT = "I can read only text here."


def chunks(reply: str, room: int) -> list[str]:
    """A reply as at most min(MAX_CHUNKS, room) messages of safe HTML, split on line boundaries; a line longer than a
    message is cut in its plain text (never inside an escape or a <code> span). Cut short, the last says so."""
    pieces: list[str] = []
    for line in reply.split("\n"):
        rest = line
        while True:
            take = len(rest)
            while len(defang(rest[:take])) > CHUNK:
                take = max(1, take * 9 // 10)
            pieces.append(defang(rest[:take]))
            rest = rest[take:]
            if not rest:
                break
    messages: list[str] = []
    current = ""
    for piece in pieces:
        joined = f"{current}\n{piece}" if current else piece
        if len(joined) <= CHUNK:
            current = joined
        else:
            messages.append(current)
            current = piece
    if current.strip():
        messages.append(current)
    limit = max(0, min(MAX_CHUNKS, room))
    if len(messages) > limit:
        messages = messages[:limit]
        if messages:
            messages[-1] = f"{messages[-1]}\n{MORE}"
    return messages


class Texting:
    """The relay part (key "texting", order 90: after the parts that take replies to their own messages)."""
    key = "texting"
    order = 90

    def __init__(self, relay, converse: Callable[[str], Awaitable[str]], *, is_busy: Callable[[], bool],
                 clock: Callable[[], float] | None = None):
        self.relay = relay
        self.converse = converse
        self.is_busy = is_busy
        self.clock = clock or relay.clock
        self.queue: asyncio.Queue[str] = asyncio.Queue()
        self.answering = False
        self.read_at: deque[float] = deque()  # when each text read this hour came in
        self.told: dict[str, float] = {}  # canned line -> when it was last sent (some go at most once a while)
        self.chat_epoch = 0  # +1 whenever the chat is forgotten: a reply in flight then goes nowhere
        self.board = None  # board.Board, set by the server: /board and /job (DECISIONS 201)

    @property
    def waiting(self) -> int:
        """Texts queued or being answered (a restart waits for them: Lifecycle.busy)."""
        return self.queue.qsize() + (1 if self.answering else 0)

    # ---- the Part protocol ---------------------------------------------------------------------------------------

    def load(self, saved: dict) -> None:
        pass  # nothing is kept: a queued text is lost with the process (Telegram's offset is already past it)

    def dump(self) -> dict:
        return {}

    def snapshot(self) -> dict:
        today = oversight.today()
        active = self.relay.phone_active()
        return {"on": today["caps"]["phone_chat"] > 0, "cap_usd": today["caps"]["phone_chat"],
                "spent_usd": today["spent"]["phone_chat"],
                "active_until": iso_at(self.relay.phone_active_until) if active else None, "waiting": self.waiting}

    async def tick(self) -> None:
        pass

    async def on_press(self, query: dict, data: str, callback_id: str) -> bool:
        return False

    def forget_chat(self) -> None:
        """Unpaired or paired anew: texts from the old chat are not answered into the new one."""
        while not self.queue.empty():
            self.queue.get_nowait()
            self.queue.task_done()
        self.chat_epoch += 1
        self.relay.phone_active_until = 0.0

    async def on_message(self, message: dict, text: str) -> bool:
        """Quick, always: answers from a template or queues the text for run(). Never waits on a model."""
        words = text.strip().split()
        if not words:
            if self._once(ONLY_TEXT, HELP_EVERY):
                await self._say(f"{ONLY_TEXT} {SIGNATURE}")
            return True
        command = words[0].split("@", 1)[0].lower()
        if command == "/pair":
            return False  # the relay's own answer ("already paired")
        if command in ("/board", "/job"):  # fixed templates from the board's records: no model
            if self.relay.chat_room() == 0:
                await self._no_room()
                return True
            await self._say(board_text(self.board) if command == "/board"
                            else job_text(self.board, " ".join(words[1:])) if len(words) > 1
                            else f"Which one? /job <name or id>; /board lists them. {SIGNATURE}")
            return True
        if command.startswith("/"):
            await self._say(help_text())  # /help, /start and anything else Telegram's menu might send
            return True
        sent = message.get("date")
        if whole(sent) and self.clock() - sent > STALE_SECONDS:
            if self._once(STALE, 60):
                await self._say(STALE)
            return True
        self._open_window()
        now = self.clock()
        while self.read_at and now - self.read_at[0] > 3600:
            self.read_at.popleft()
        if len(self.read_at) >= MAX_TEXTS_PER_HOUR:
            if self._once(TOO_MANY, 600):
                await self._say(TOO_MANY)
            return True
        if self.relay.chat_room() == 0:
            await self._no_room()
            return True
        if not oversight.allowed("phone_chat"):
            await self._say(cap_text())
            return True
        if self.waiting >= MAX_QUEUED:
            await self._say(QUEUE_FULL)
            return True
        self.read_at.append(now)
        self.queue.put_nowait(text.strip())
        return True

    async def run(self) -> None:
        """The worker: one text at a time, each a Genesis turn, the reply sent back as chat."""
        while True:
            text = await self.queue.get()
            self.answering = True
            epoch = self.chat_epoch
            try:
                free = await self._free()
                if epoch != self.chat_epoch:  # unpaired, or paired with another chat, while it waited
                    continue
                if self.relay.chat_room() == 0:  # used up while it waited in the queue: no paid turn to drop
                    await self._no_room()
                    continue
                reply = await self.converse(text) if free else BUSY
                if epoch != self.chat_epoch:  # unpaired, or paired with another chat, while Genesis answered
                    log.info("phone: Genesis answered a text from a chat that is no longer paired; not sent")
                    continue
                await self.send_reply(reply)
                log.info("phone: Genesis answered a text")
            except asyncio.CancelledError:
                raise
            except Exception as error:  # never the text or the reply in the log
                log.error("phone: a text couldn't be answered (%s)", type(error).__name__)
            finally:
                self.answering = False
                self.queue.task_done()

    # ---- helpers -------------------------------------------------------------------------------------------------

    def _open_window(self) -> None:
        self.relay.phone_text_at = self.clock()
        self.relay.phone_active_until = self.clock() + ACTIVE_SECONDS

    def _once(self, line: str, every: float) -> bool:
        if self.clock() - self.told.get(line, -every - 1) < every:
            return False
        self.told[line] = self.clock()
        return True

    async def _no_room(self) -> None:
        if self._once(NO_ROOM, 3600):  # from the reserve: the user should know why there is no answer
            await self.relay.deliver(f"{NO_ROOM} {SIGNATURE}", "")

    async def _say(self, text: str) -> None:
        await self.relay.deliver(defang(text), "", chat=True)

    async def _free(self) -> bool:
        """Waits up to FREE_WAIT for Genesis to finish a reply in the world."""
        deadline = time.monotonic() + FREE_WAIT
        while self.is_busy():
            if time.monotonic() >= deadline:
                return False
            await asyncio.sleep(0.5)
        return True

    async def send_reply(self, reply: str) -> None:
        if self.relay.chat_room() == 0:  # the hour's chat room went while Genesis answered: say why, never nothing
            await self._no_room()
            return
        for index, text in enumerate(chunks(reply or "(no reply)", self.relay.chat_room())):
            if not await self.relay.deliver(text, "Genesis replied to your text" if index == 0 else "", chat=True):
                return
