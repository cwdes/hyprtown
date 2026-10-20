"""Agents come to find the owner (DECISIONS 150): where the owner is, and one-line deliveries made in person.

The world reports where the owner is with its presence message: how long since they last touched it (relay.py keeps
deciding "away" from that, as before), the place they are nearest (`place`, a seed place id or "") and whether they
are in the middle of something (`busy`: "page", "seated", "screen", "talking", "meeting" or "", the world's
breakpoints, DECISIONS 118). Position is not a grant and is kept only in memory.

find_owner(agent_id, message, card) is the one way server code brings the owner a line in person. It is called from
records (a watch firing, watches.py; other desks may call it the same way), never by a model choosing to interrupt:
- `urgency` "needs_you" (the default: the owner asked to be told, or a decision is theirs) is walked over; "normal"
  (a finished job's outcome) is walked over the same way but, missed, waits in the Missed list without another try;
  "news" is batched into the since-you-left digest and the agent's context, and nothing walks or buzzes.
- Who walks: the agent itself when it holds owner.find as "allow" (charter level Do and tell me); otherwise Genesis,
  when Genesis holds it (cross-lane things are Genesis'); otherwise nobody walks, and the world shows the line at the
  next pause with the same Open button.
- While a world is open and the owner is there, the find is "coming": the world walks the agent to the owner (its
  movement system, scripts/finds.gd), stops a polite distance away facing them, and waits while they are busy (a page,
  a screen, seated, talking); at the pause it says the line (a speech line, a chat event, the voice when spoken
  replies are on) with Open for the card, and reports it delivered. Nothing walks without a find record.
- While the owner is away (no world, or idle past relay.py's "away after"), Genesis sends it to the phone through
  relay.notify(): a fixed template filled from the record, in Genesis' name, under the relay's own pairing, quiet-hours
  and hourly rules. A find coming in the world whose owner goes away before it is delivered goes to the phone then.
  With no phone paired it waits ("pending") for the owner's next visit; agents are told whether a phone is paired
  (phone_paired(), phone_line()), so none promises a text that can't be sent.
- Delivered means the owner got it (2026-10-09): the world reports "delivered" only with an `ack`: "opened" (they
  pressed Open), "spoke" (they talked to the agent) or "seen" (the line was on screen while they were near, in the
  world, not on a page, the window focused and them active). Said but not acknowledged, the world reports "unseen":
  the find is "missed", in the owner's Missed while you were away list (snapshot()'s `missed`), and the agent tries
  once more RETRY_AFTER later while the owner is here. Opening an item from that list ("opened") or clearing the list
  ("cleared") acknowledges it.
- Each find is kept in AGORA_HOME/finds.json (the last 200), shown in the agent's chat where its conversation stood,
  in the agent's context ("you told the user …"), and in the since-you-left digest.

One notice per thing (DECISIONS 256, docs/plans/handback.md). Every find names its `subject`, the record it is about:
"job:<id>", "card:<id>" (an approval) or "question:<id>", from its card (or a job's source and ref); a find about
nothing in particular keeps "". And its `class`, which the world routes by: "decide" (a card, a question, a job that
waits on the owner's press), "tell" (a job ended, a watch fired, a reply arrived) or "news" (the digest only).
`urgency` still says how it walks and whether a missed one is tried again.
- At most one live find per subject (open, or missed): filing a newer one withdraws the older in the same step
  (status "withdrawn", `withdrawn_reason` "replaced"), so a job's own came-back find replaces its question's.
- Settled is withdrawn (settle()): a card decided or withdrawn (the charter's observer), a question answered
  (questions.py), a job answered, resumed or ended (jobs.py; its end withdraws only the finds that asked for a press).
  A withdrawn find never enters Missed and leaves it if it was there; the world drops it wherever it is.
- Opened is not settled (opened()): the owner opening the subject's page in the world ("subject_opened") makes its
  open finds "delivered" with ack "opened" (how "page"), so nobody walks over to say what they are looking at; what
  waits on them still waits (Work's counts come from the cards, questions and jobs, never from finds).
- `shown_at`: when a surface first showed it (a said line, a toast, the screen's overlay: "shown" / "previewed"); a
  find withdrawn before it was shown was needless.
- A find queued or held for the phone that never went is missed, not lost: the owner came back first (relay.flush),
  Telegram refused it for good, too many waited, the phone was unpaired, or the server stopped before it went (the
  relay keeps them in memory; at start, unsent ones from before are missed). One whose subject settled while it
  waited isn't sent at all (wanted()), and is withdrawn.

client -> server   {"type": "presence", "idle_seconds", "place"?, "busy"?}
                   {"type": "find", "action": "waiting" | "delivered" | "unseen" | "opened" | "cleared" | "shown" |
                    "previewed", "id", "how"?: "in_person" | "toast", "ack"?: "opened" | "spoke" | "seen"}
                   {"type": "subject_opened", "subject", "ids"?}   a job's page, a card or a question opened in the world
                                                              (ids: the finds about it the world knew of)
server -> client   {"type": "finds", "items": [...], "missed": [...], "owner": {...}, "phone": bool}
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
import secrets
import time
from datetime import datetime, timezone
from typing import Awaitable, Callable

from .charter import RIGHT_HAND
from .store import ContractorStore, agora_home, write_json

log = logging.getLogger("agora")

FIND = "owner.find"
FILE = "finds.json"
KEEP = 200
URGENCIES = ("needs_you", "normal", "news")
BUSY = ("", "page", "seated", "screen", "talking", "meeting")
MESSAGE_CHARS = 200
# Open: what a find's card may be (the world opens each kind on its own page).
CARD_KINDS = ("run", "approval", "thread", "mail", "question", "watch", "lab", "job")
# A find not delivered in person this long after the owner went away goes to the phone.
AWAY_GRACE = 60.0
# A find nobody could deliver within a day is kept as missed (still in the digest and the chat).
EXPIRE_SECONDS = 24 * 3600
OPEN = ("coming", "waiting", "pending")
# What a find is about (one live find per subject) and how the world routes it (the module docstring).
SUBJECT = re.compile(r"(job|card|question):[A-Za-z0-9_.-]{1,80}")
CLASSES = ("decide", "tell", "news")
# Why a find was withdrawn: its subject settled, or a newer find about the same thing replaced it.
REASONS = ("decided", "withdrawn", "answered", "resumed", "ended", "replaced")
# What counts as the owner having got it (the world's report).
ACKS = ("opened", "spoke", "seen")
# Said but not acknowledged: the agent tries once more this long after (seconds), while the owner is here.
RETRY_AFTER = 10 * 60
TRIES = 2
# The Missed list keeps a find this long (seconds) unless the owner opens or clears it first.
MISSED_KEEP = 7 * 24 * 3600
_ID = re.compile(r"[A-Za-z0-9_.:-]{1,80}")


def iso(seconds: float) -> str:
    return datetime.fromtimestamp(seconds, timezone.utc).replace(microsecond=0).isoformat()


def one_line(text: object, limit: int = MESSAGE_CHARS) -> str:
    words = " ".join(str(text or "").split())
    return words if len(words) <= limit else words[: limit - 1].rstrip() + "…"


def phone_paired(relay) -> bool:
    """Whether a phone is paired with the relay now (relay.py's own status; anything else counts as no)."""
    try:
        return relay is not None and relay.status()[0] == "paired"
    except Exception:
        return False


def away_words(paired: bool, who: str = "Genesis") -> str:
    """How the owner hears while away, for agents to say: the phone only when one is paired."""
    if paired:
        return f"or {who} texts their phone if they're away"
    return "or, if they're away, it'll be waiting in their Missed list when they're back (no phone is paired)"


def checked_card(card: object) -> dict | None:
    if not isinstance(card, dict) or card.get("kind") not in CARD_KINDS:
        return None
    ref = str(card.get("id", ""))
    if ref and not _ID.fullmatch(ref):
        return None
    out = {"kind": card["kind"], "id": ref}
    if isinstance(card.get("agent"), str) and _ID.fullmatch(card["agent"]):
        out["agent"] = card["agent"]
    return out


def subject_of(card: dict | None, source: str = "", ref: str = "") -> str:
    """What a find is about: an approval card "card:<id>", a question "question:<id>", a job "job:<id>" (its card, or
    a job's own source and ref); "" for anything else."""
    kind, ref_id = (card or {}).get("kind"), str((card or {}).get("id", ""))
    subject = {"approval": "card", "question": "question", "job": "job"}.get(kind or "")
    if subject and ref_id:
        return f"{subject}:{ref_id}"
    if source == "job" and ref:
        return f"job:{ref}"
    return ""


def class_of(card: dict | None, urgency: str, source: str = "", given: str = "") -> str:
    """How the world routes a find: what the caller says it is, else "news" for the digest, "decide" for a card or a
    question that waits (never a watch's line about one, which only tells), else "tell"."""
    if urgency == "news":
        return "news"
    if given in ("decide", "tell"):
        return given
    if source != "watch" and (card or {}).get("kind") in ("approval", "question"):
        return "decide"
    return "tell"


# The server's OwnerPresence, for desks that call the module-level find_owner() (drops.py).
CURRENT: "OwnerPresence | None" = None


def find_owner(agent_id: str | None = None, message: str | None = None, card: dict | None = None, *,
               source: str | None = None, text: str | None = None, link: dict | None = None, **options) -> dict | bool:
    """Module-level find_owner for other desks: OwnerPresence.find_owner() on the running server's instance. Takes
    (agent_id, message, card) or (source=, text=, link=) — a link like {"view": "mail", "case_id": …} becomes the card
    {"kind": "mail", "id": …}. Returns the find record, or False when no server's presence is running here."""
    if CURRENT is None or CURRENT.path != agora_home() / FILE:
        return False  # no server here (or one from another AGORA_HOME, as in tests)
    who = agent_id or source or ""
    words = message if message is not None else (text or "")
    if card is None and isinstance(link, dict):
        kind = link.get("kind") or link.get("view") or "watch"
        ref = link.get("id") or link.get("case_id") or link.get("run_id") or ""
        card = {"kind": kind if kind in CARD_KINDS else "watch", "id": str(ref)}
    return CURRENT.find_owner(who, words, card, **options)


class OwnerPresence:
    """Where the owner is (from the world's reports) and the finds: one-line deliveries made in person or by phone."""

    def __init__(self, charter, relay=None, broadcast: Callable[[dict], Awaitable[None]] | None = None, *,
                 clock: Callable[[], float] = time.time, fake: bool = False) -> None:
        self.charter = charter
        self.relay = relay
        self.broadcast = broadcast
        self.clock = clock
        self.fake = fake
        self.place = ""
        self.busy = ""
        self.reported_at = 0.0
        self.worlds = 0
        self.away_since: float | None = None
        self.on_delivered: Callable[[dict], Awaitable[None]] | None = None  # the server: the agent's chat again
        # Whether a question already went to the phone as its own message (the server: QuestionLine's records).
        self.question_phoned: Callable[[str], bool] | None = None
        self.path = agora_home() / FILE
        self.items: list[dict] = self._load()
        self._unsent_at_start()
        self.watcher: asyncio.Task | None = None
        # A card decided or withdrawn anywhere (the world, the phone, the charter) settles its finds.
        if callable(getattr(charter, "watch", None)):
            charter.watch(self.approval_changed)
        global CURRENT
        CURRENT = self

    # ---- records ---------------------------------------------------------------------------------------------------

    def _load(self) -> list[dict]:
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return []
        items = data.get("items") if isinstance(data, dict) else None
        return [item for item in (items or []) if isinstance(item, dict) and isinstance(item.get("id"), str)]

    def _save(self) -> None:
        del self.items[:-KEEP]
        try:
            write_json(self.path, {"items": self.items})
        except OSError:
            log.exception("could not record a find")

    def _unsent_at_start(self) -> None:
        """The relay keeps its outbox in memory: a find queued or held for the phone by an earlier server that the relay
        never said went is missed (recorded; told to the worlds when they connect)."""
        stale = [r for r in self.items if r.get("status") == "phoned" and r.get("how") in ("queued", "held")
                 and not r.get("sent")]
        for record in stale:
            if record.get("settled"):
                self._withdrawn(record, record.pop("settled"))
            else:
                record["delivered_at"] = ""
                self.missed(record, record["how"])
        if stale:
            self._save()

    def get(self, find_id: str) -> dict | None:
        return next((item for item in self.items if item["id"] == find_id), None)

    # ---- where the owner is ----------------------------------------------------------------------------------------

    def update(self, message: dict) -> None:
        """The world's presence report: its place and busy fields (idle time is relay.py's)."""
        place = message.get("place")
        if isinstance(place, str) and (place == "" or _ID.fullmatch(place)):
            self.place = place
        busy = message.get("busy")
        if isinstance(busy, str) and busy in BUSY:
            self.busy = busy
        self.reported_at = self.clock()
        self._schedule(self.tick())

    def worlds_changed(self, count: int) -> None:
        self.worlds = count
        self._schedule(self.tick())

    def owner_here(self) -> bool:
        """A world is open and the owner is at it (relay.py's own idea of away, so the phone and the world agree)."""
        if self.worlds <= 0:
            return False
        return not self.relay.away() if self.relay is not None else True

    def where(self) -> dict:
        return {"place": self.place, "busy": self.busy, "here": self.owner_here()}

    # ---- who walks ---------------------------------------------------------------------------------------------------

    def holds(self, agent_id: str) -> bool:
        agent = self.charter.get(agent_id)
        return agent is not None and self.charter.active(agent, FIND) == "allow"

    def walker_for(self, agent_id: str) -> str:
        """The agent who walks to the owner: the find's own agent when it may, else Genesis when it may, else ""."""
        if self.holds(agent_id):
            return agent_id
        if self.holds(RIGHT_HAND):
            return RIGHT_HAND
        return ""

    # ---- finding the owner -----------------------------------------------------------------------------------------

    def find_owner(self, agent_id: str, message: str, card: dict | None = None, *, urgency: str = "needs_you",
                   phone: dict | None = None, source: str = "", ref: str = "", phone_told: bool = False,
                   subject: str | None = None, class_: str = "") -> dict:
        """Bring the owner `message` (one line, from records) for `agent_id`, with Open to `card`. Never blocks.
        `phone`: {"title", "body", "note"?} for relay.notify() when the owner is away (default: the message as title).
        `source`/`ref`: what started it (e.g. "watch", a watch id). `phone_told`: the relay already told the phone
        about this record (a task that stopped), so an owner who is away isn't texted twice. `subject` (default: from
        the card, or a job's source and ref) and `class_` ("decide" | "tell"; default from the card and urgency): the
        module docstring's. A newer find about the same subject withdraws the older. Returns the find."""
        agent = self.charter.get(agent_id)
        if agent is None:
            raise ValueError(f"unknown agent {agent_id!r}")
        text = one_line(message)
        if not text:
            raise ValueError("a find needs a message")
        urgency = urgency if urgency in URGENCIES else "needs_you"
        shown_card = checked_card(card)
        source, ref = one_line(source, 40), one_line(ref, 80)
        subject = subject if subject is not None else subject_of(shown_card, source, ref)
        subject = subject if isinstance(subject, str) and SUBJECT.fullmatch(subject) else ""
        now = self.clock()
        record = {"id": "fnd_" + secrets.token_hex(4), "agent_id": agent_id, "walker": self.walker_for(agent_id),
                  "message": text, "card": shown_card, "urgency": urgency, "source": source, "ref": ref,
                  "subject": subject, "class": class_of(shown_card, urgency, source, class_), "shown_at": "",
                  "status": "", "how": "", "created_at": iso(now), "delivered_at": "",
                  "after_messages": self._said(agent_id), "sample": self.fake,
                  "phone": {"title": one_line((phone or {}).get("title") or text, 120),
                            "body": str((phone or {}).get("body") or "")[:600],
                            "note": str((phone or {}).get("note") or "")[:280],
                            # a change merged on its own: the phone's message carries Undo (relay.py, DECISIONS 168)
                            **({"undo": str(phone["undo"])} if isinstance(phone, dict) and phone.get("undo") else {}),
                            # a world change it tells of: its before and after pictures go first (relay.py)
                            **({"run": str(phone["run"])} if isinstance(phone, dict) and phone.get("run") else {}),
                            # a job's question: its own message to reply to carries it (questions.QuestionLine)
                            **({"by": "question", "question": str(phone.get("question") or "")}
                               if isinstance(phone, dict) and phone.get("by") == "question" else {})}}
        if urgency != "news" and subject:
            # One notice per thing: the newer replaces what is still open (or missed) about the same subject.
            self._withdraw(subject, "replaced")
        if urgency == "news":
            record["status"], record["how"] = "batched", "digest"
        elif self.owner_here():
            record["status"] = "coming"
        elif phone_told:
            self.told_by_phone_already(record)
        else:
            self._to_phone(record)
        self.items.append(record)
        self._save()
        self._schedule(self._publish())
        log.info("find %s for %s: %s (%s)", record["id"], agent_id, record["status"], record["how"] or record["walker"]
                 or "no walker")
        return record

    def _to_phone(self, record: dict) -> None:
        """The owner is away: Genesis' line to the phone (relay.py's rules), or wait for their next visit."""
        if (record.get("phone") or {}).get("by") == "question":
            # A job's question goes to the phone as its own message to reply to (QuestionLine), which marks this find
            # phoned once it went (carried_by_question; or already, if it went before this find was filed); until
            # then it waits, and comes in person at the next visit.
            asked = str(record["phone"].get("question") or "")
            if asked and self.question_phoned is not None and self.question_phoned(asked):
                record["status"], record["how"], record["delivered_at"] = "phoned", "question", iso(self.clock())
            else:
                record["status"] = "pending"
            return
        outcome = "unpaired"
        if self.relay is not None:
            sent = record["phone"]
            # The find's id rides with the notice, so one the relay never sent comes back as missed (unsent()).
            tracked = {"find": record["id"]} if getattr(self.relay, "on_unsent", None) is not None else {}
            try:
                outcome = self.relay.notify(record["agent_id"], sent["title"], sent["body"], note=sent.get("note", ""),
                                            **({"undo": sent["undo"]} if sent.get("undo") else {}),
                                            **({"run": sent["run"]} if sent.get("run") else {}), **tracked)
            except Exception:
                log.exception("passing a find to the phone failed")
                outcome = "error"
        if outcome in ("queued", "held"):
            record["status"], record["how"] = "phoned", outcome
            record["delivered_at"] = iso(self.clock())
        elif outcome == "present":
            record["status"] = "coming"  # the relay says they're here after all
        else:
            record["status"] = "pending"  # no phone: it waits for the owner's next visit

    def carried_by_question(self, question: dict) -> None:
        """QuestionLine sent a job's question to the phone: the job's find that asks it is phoned (one message)."""
        subject = f"job:{(question or {}).get('job_id', '')}"
        got = [r for r in self.items if r.get("subject") == subject and r.get("class") == "decide"
               and r.get("status") in OPEN and (r.get("phone") or {}).get("by") == "question"
               and (r["phone"].get("question") or question.get("id")) == question.get("id")]
        for record in got:
            record["status"], record["how"], record["delivered_at"] = "phoned", "question", iso(self.clock())
        if got:
            self._save()
            self._schedule(self._publish())

    def told_by_phone_already(self, record: dict) -> None:
        """The relay already told the phone about this record (e.g. a task that stopped): don't send it twice."""
        record["status"], record["how"] = "phoned", "already"
        record["delivered_at"] = iso(self.clock())

    def unsent(self, notices: list[dict]) -> None:
        """The relay dropped these notices unsent (the owner came back before they went, or Telegram refused one for
        good): each one's find is missed, in the Missed list, instead of lost as "phoned"; one whose subject settled
        meanwhile is withdrawn instead."""
        changed = False
        for notice in notices:
            record = self.get(str((notice or {}).get("find", "")))
            if record is None or record.get("status") != "phoned" or record.get("how") not in ("queued", "held"):
                continue
            if record.get("settled"):
                self._withdrawn(record, record.pop("settled"))
            else:
                record["delivered_at"] = ""
                self.missed(record, record["how"])
            changed = True
        if changed:
            self._save()
            self._schedule(self._publish())

    def sent(self, notices: list[dict]) -> None:
        """The relay sent these notices: their finds really reached the phone."""
        changed = False
        for notice in notices:
            record = self.get(str((notice or {}).get("find", "")))
            if record is not None and record.get("status") == "phoned" and not record.get("sent"):
                record["sent"] = True
                changed = True
        if changed:
            self._save()

    def wanted(self, notice: dict) -> bool:
        """The relay asks just before a notice goes: not when its find was withdrawn, or its subject settled while it
        waited (then the find is withdrawn and the notice dropped)."""
        record = self.get(str((notice or {}).get("find", "")))
        if record is None:
            return True
        if record.get("settled") and record.get("status") == "phoned" and not record.get("sent"):
            self._withdrawn(record, record.pop("settled"))
            self._save()
            self._schedule(self._publish())
            return False
        return record.get("status") != "withdrawn"

    # ---- one notice per thing ----------------------------------------------------------------------------------------

    def live(self, record: dict) -> bool:
        """Still in front of the owner, or waiting to be: coming, waiting, pending, or in the Missed list."""
        return record.get("status") in OPEN or record.get("status") == "missed"

    def _withdrawn(self, record: dict, reason: str) -> None:
        record["status"], record["withdrawn_reason"] = "withdrawn", reason if reason in REASONS else "replaced"
        record["withdrawn_at"] = iso(self.clock())
        record.pop("retry_at", None)

    def _withdraw(self, subject: str, reason: str, only: tuple[str, ...] = ()) -> list[dict]:
        """Withdraws the live finds about `subject` (of the classes in `only`, when given); a find queued or held for
        the phone is marked, so it is withdrawn rather than missed if it never goes (unsent())."""
        out = []
        for record in self.items:
            if record.get("subject") != subject or (only and record.get("class") not in only):
                continue
            if self.live(record):
                self._withdrawn(record, reason)
                out.append(record)
            elif record.get("status") == "phoned" and record.get("how") in ("queued", "held") and not record.get("sent"):
                record["settled"] = reason
        return out

    def settle(self, subject: str, reason: str, only: tuple[str, ...] = ()) -> int:
        """`subject` settled (a card decided, a question answered, a job answered, resumed or ended): its live finds are
        withdrawn (only those of the classes in `only`, when given: a job's end withdraws what asked for a press, never
        its own came-back line), never missed, and the worlds drop them. Returns how many."""
        if not isinstance(subject, str) or not SUBJECT.fullmatch(subject):
            return 0
        gone = self._withdraw(subject, reason, only)
        if gone:
            self._save()
            self._schedule(self._publish())
            log.info("finds about %s withdrawn (%s): %s", subject, reason, ", ".join(r["id"] for r in gone))
        return len(gone)

    def approval_changed(self, approval: dict) -> None:
        """Charter.watch: a card decided or withdrawn anywhere settles its finds."""
        if isinstance(approval, dict) and approval.get("id") and approval.get("status") not in (None, "pending"):
            self.settle(f"card:{approval['id']}", "withdrawn" if approval.get("withdrawn") else "decided")

    def question_changed(self, question: dict) -> None:
        """questions.py's listener: a question answered (or expired, or withdrawn) settles its finds."""
        status = (question or {}).get("status")
        if question.get("id") and status in ("answered", "expired", "withdrawn"):
            self.settle(f"question:{question['id']}", "answered" if status == "answered" else "ended")
        if question.get("job_id") and status == "answered":  # a job's question: what asked for the answer goes
            self.settle(f"job:{question['job_id']}", "answered", only=("decide",))

    def opened(self, subject: object, ids: object = None) -> int:
        """The owner opened the subject's page in the world (a job's page, a card or a question in Work): its open finds
        are delivered (ack "opened", how "page"): the walker goes back and the toast closes, and none goes to Missed.
        `ids`: the finds the world knew about when it showed the page; only those (a find filed since, a came-back
        line, say, is still brought). Without it, every open find about the subject. Nothing is settled by it."""
        if not isinstance(subject, str) or not SUBJECT.fullmatch(subject):
            return 0
        known = {str(i) for i in ids} if isinstance(ids, list) else None
        got = [r for r in self.items if r.get("subject") == subject and self.live(r)
               and (known is None or r["id"] in known)]
        for record in got:
            self._acknowledged(record, "page", "opened")
        if got:
            self._save()
            self._schedule(self._publish())
            if self.on_delivered is not None:
                for record in got:
                    self._schedule(self.on_delivered(record))
        return len(got)

    async def handle(self, message: dict) -> None:
        """The world: the agent arrived but the owner is busy ("waiting"); the owner got the line ("delivered", with
        how they acknowledged it); it was said but they didn't take it in ("unseen": missed, one more try later); or
        they opened or cleared it from the Missed list ("opened", "cleared")."""
        record = self.get(str(message.get("id", "")))
        if record is None:
            return
        action = message.get("action")
        how = message.get("how") if message.get("how") in ("in_person", "toast") else "in_person"
        if action in ("shown", "previewed", "delivered", "unseen") and not record.get("shown_at") \
                and record["status"] != "withdrawn":
            record["shown_at"] = iso(self.clock())  # the first surface that showed it (the overlay's is a preview)
            if action in ("shown", "previewed"):
                self._save()
                await self._publish()
                return
        if action in ("opened", "cleared") and record["status"] == "missed":
            self._acknowledged(record, "missed_list", action)
        elif record["status"] not in OPEN:
            return
        elif action == "waiting" and record["status"] == "coming":
            record["status"] = "waiting"
        elif action == "delivered" and message.get("ack") in ACKS:
            self._acknowledged(record, how, message["ack"])
        elif action in ("delivered", "unseen"):
            # Said where nobody took it in (no acknowledgement): missed, and one more try later.
            self.missed(record, how)
        else:
            return
        self._save()
        await self._publish()
        if record["status"] == "delivered" and self.on_delivered is not None:
            await self.on_delivered(record)

    def _acknowledged(self, record: dict, how: str, ack: str) -> None:
        record["status"], record["how"], record["ack"] = "delivered", how, ack
        record["delivered_at"] = iso(self.clock())
        record.pop("retry_at", None)

    def missed(self, record: dict, how: str = "") -> None:
        """Not taken in: into the Missed list; tried once more RETRY_AFTER later unless it has been tried twice."""
        record["tries"] = int(record.get("tries") or 0) + 1
        record["status"], record["how"] = "missed", how or record.get("how") or ""
        record["missed_at"] = iso(self.clock())
        if record["tries"] < TRIES and record.get("urgency") != "normal":
            record["retry_at"] = iso(self.clock() + RETRY_AFTER)
        else:
            record.pop("retry_at", None)

    async def tick(self) -> None:
        """The owner went away with finds still coming (phone them), came back to pending ones (walk them), or a find
        has waited a day (missed)."""
        now = self.clock()
        here = self.owner_here()
        if here:
            self.away_since = None
        elif self.away_since is None:
            self.away_since = now
        changed = False
        for record in self.items:
            if record.get("status") == "missed" and record.get("retry_at") and here:
                try:
                    due = datetime.fromisoformat(record["retry_at"]).timestamp() <= now
                except ValueError:
                    due = True
                if due:
                    record.pop("retry_at", None)
                    record["status"] = "coming"  # the one more try, while the owner is here
                    changed = True
                continue
            if record.get("status") not in OPEN:
                continue
            try:
                age = now - datetime.fromisoformat(record["created_at"]).timestamp()
            except (KeyError, ValueError):
                age = EXPIRE_SECONDS
            if age > EXPIRE_SECONDS:
                record["status"], record["tries"] = "missed", TRIES
                record["missed_at"] = iso(now)
                changed = True
            elif record["status"] == "pending" and here:
                record["status"] = "coming"
                changed = True
            elif record["status"] in ("coming", "waiting") and not here and now - self.away_since >= AWAY_GRACE:
                self._to_phone(record)
                changed = True
        if changed:
            self._save()
            await self._publish()

    def start(self) -> None:
        if self.watcher is None:
            self.watcher = asyncio.get_running_loop().create_task(self._watch())

    async def _watch(self) -> None:
        while True:
            await asyncio.sleep(15.0)
            try:
                await self.tick()
            except Exception:
                log.exception("checking on finds failed")

    # ---- what others see -------------------------------------------------------------------------------------------

    def shown(self, record: dict) -> dict:
        return {key: record.get(key) for key in ("id", "agent_id", "walker", "message", "card", "urgency", "status",
                                                 "how", "created_at", "delivered_at", "source", "ref", "sample",
                                                 "ack", "tries", "missed_at", "retry_at", "subject", "class",
                                                 "shown_at", "withdrawn_reason", "withdrawn_at")}

    def missed_items(self) -> list[dict]:
        """The Missed while you were away list: finds the owner didn't get, newest first, kept MISSED_KEEP."""
        now = self.clock()
        out = []
        for record in reversed(self.items):
            if record.get("status") != "missed":
                continue
            try:
                at = datetime.fromisoformat(record.get("missed_at") or record["created_at"]).timestamp()
            except (KeyError, ValueError):
                continue
            if now - at <= MISSED_KEEP:
                out.append(self.shown(record))
        return out

    def snapshot(self) -> dict:
        recent = self.items[-30:]
        return {"type": "finds", "items": [self.shown(r) for r in reversed(recent)], "missed": self.missed_items(),
                "owner": self.where(), "phone": phone_paired(self.relay)}

    async def _publish(self) -> None:
        if self.broadcast is None:
            return
        try:
            await self.broadcast(self.snapshot())
        except Exception:
            log.exception("telling the worlds about finds failed")

    def _schedule(self, work) -> None:
        try:
            asyncio.get_running_loop().create_task(work)
        except RuntimeError:  # no loop (a plain test): nothing to tell
            work.close()

    @staticmethod
    def _said(agent_id: str) -> int:
        try:
            return len(ContractorStore(agent_id).load_messages())
        except Exception:
            return 0

    def line(self, record: dict) -> str:
        how = {"in_person": "came to find the owner and said", "toast": "told the owner in the world",
               "queued": "had Genesis text the owner's phone", "held": "had Genesis text the owner's phone (after "
               "quiet hours)", "question": "had Genesis text the question to the owner's phone", "already": "(the phone had already been told)", "digest": "put in the owner's brief"}
        return how.get(record.get("how", ""), record.get("status", ""))

    def chat_events(self, agent_id: str) -> list[tuple[int, dict]]:
        """This agent's finds for its chat, each where its conversation stood when it fired."""
        events = []
        for r in self.items[-60:]:
            if r.get("agent_id") != agent_id or r.get("status") in OPEN:
                continue
            told = "Told you" + (" in person" if r.get("how") == "in_person" else "")
            words = {"delivered": told if r.get("how") != "page" else "You opened it yourself",
                     "withdrawn": "Withdrawn, " + ("replaced by a newer one" if r.get("withdrawn_reason") == "replaced"
                                                  else "settled elsewhere"),
                     "phoned": "Sent to your phone by Genesis", "batched": "For your brief",
                     "missed": "You missed this (it's in Missed while you were away)" if r.get("how") in
                     ("in_person", "toast") else "Couldn't reach you"}.get(r["status"], r["status"])
            events.append((int(r.get("after_messages") or 0),
                           {"role": "event", "tool": "find", "text": f"{words}: {r['message']}"[:600],
                            "error": r["status"] == "missed", "at": r.get("created_at", "")}))
        return events

    def context_lines(self, contractor) -> list[str]:
        mine = [r for r in self.items[-40:] if r.get("agent_id") == contractor.id][-4:]
        if not mine:
            return []
        lines = []
        for r in mine:
            state = {"coming": "on your way to tell them", "waiting": "waiting near them for a pause",
                     "pending": "waiting for their next visit (no phone)",
                     "missed": "they missed it; it's in their Missed while you were away list",
                     "withdrawn": "withdrawn: " + ("replaced by a newer line" if r.get("withdrawn_reason") == "replaced"
                                                   else "settled elsewhere") + "; they weren't told"}
            if r.get("status") == "delivered" and r.get("how") == "page":
                said = "they opened it themselves in the world, so you didn't need to say it"
            else:
                said = state.get(r.get("status"), self.line(r))
            lines.append(f"- {self._clock(r.get('created_at', ''))}: “{r['message']}” — {said}")
        return ["What you brought the user lately (the Hyprtown server's record; it walked or texted for you):\n"
                + "\n".join(lines)]

    def phone_line(self, contractor) -> list[str]:
        """Whether a phone is paired, for an agent that keeps watches or comes to find the owner, so it never
        promises a text that can't be sent."""
        from .watches import WATCH
        if not any(self.charter.active(contractor, grant) == "allow" for grant in (WATCH, FIND)):
            return []
        if phone_paired(self.relay):
            return ["The user's phone: paired. While they're away from the world, what you bring them goes to it as "
                    "Genesis' message."]
        return ["The user's phone: not paired, so nothing reaches them by phone. While they're away, what you bring "
                "them waits in their Missed while you were away list for when they're back; never say you or Genesis "
                "will text them."]

    @staticmethod
    def _clock(at: str) -> str:
        try:
            return datetime.fromisoformat(at).astimezone().strftime("%H:%M")
        except ValueError:
            return "?"

    def between(self, since: datetime, until: datetime) -> list[dict]:
        items = []
        for r in self.items:
            try:
                at = datetime.fromisoformat(r["created_at"])
            except (KeyError, ValueError):
                continue
            if since < at <= until and not r.get("sample") and r.get("status") != "withdrawn":
                items.append({"kind": "find", "id": r["id"], "contractor_id": r["agent_id"], "title": r["message"],
                              "status": r["status"], "how": r.get("how", ""), "card": r.get("card"),
                              "at": r["created_at"]})
        return items
