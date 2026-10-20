"""Decisions outside the game (docs/plans/decisions-outside-the-game.md, DECISIONS 182). A prototype, on by default;
AGORA_CONFIRM_OUTSIDE=0 in the server's environment turns it off.

The Mason may change the game's code (DECISIONS 170), and merged code runs unsandboxed in the game's process: the same
process whose connection to this server carries the owner's decisions. DECIDING_CODE (workspace.py) refuses lines that
name a decision, but a line can build the name from parts, so a disguised change could approve its own merge card or
confirm a permission change over that connection. So the few decisions that hand over authority are not taken from
the world's connection at all. The world may *ask* for one (pressing Approve); it is *confirmed* through a channel the
game process can't reach without running programs, which DENIED_CODE refuses separately:

- a desktop notification this server posts itself (notify-send, a child of the server): its Approve button answers
  that child over the session bus, and the server acts. No code travels anywhere for this one. A desktop that shows
  no buttons (the Omarchy shell's cards: a click runs only the "default" action, then closes the card) opens the
  page below on a click instead.
- a page this server serves at a one-time address (http://127.0.0.1:<port>/confirm/<code>), opened in the owner's
  own browser by xdg-open, never in the game: the code is made here, kept only in this process's memory, never sent
  over the world's connection or written to a file, works once and for CONFIRM_SECONDS.
- the paired phone's buttons (relay.py), which decide approvals through charter.resolve() after the chat, nonce and
  payload checks. A press there is the confirmation itself, not a request for one: the phone is a channel the game
  can't reach, paired by a code shown outside the game, so no desktop step follows it (DECISIONS 221; the kinds it
  decides are relay.DECIDABLE, desk merges, desk runs, More room and new projects among them).
- the confirm key (Shortcut, DECISIONS 272; Linux): the owner's own key (Super+Y, bound in Hyprland to
  confirm_key.py) asks the server over a Unix socket in a private folder under $XDG_RUNTIME_DIR (the folder 0700, the
  socket 0600). The server confirms only when exactly one confirmation waits, at least KEY_AGE old, whose title a
  notification or the page already put in front of the owner, and only for a peer (SO_PEERCRED) of the same user that
  is neither Godot nor a program a Godot process started (/proc/<pid>/exe up its parents). It redeems through
  redeem() like the other channels ("you (shortcut)"), with a code of its own kept in this process's memory, and posts
  the answer as a plain notification ("Done: …" / "Not done: …"). Godot 4.7 can open Unix sockets (StreamPeerUDS),
  so the peer check, not DENIED_CODE, is what keeps the game's own process off it; a program the game started that
  detaches from it is the leftover DECISIONS 182 names for the notification.

What counts: high-stakes approvals (approval_stakes(): anything whose capability always asks, a new project desk and
its agent (project.add, and project.new, which also makes its folder; DECISIONS 188), a merge that changes
what an existing test checks, a merge from the Lab or a sensitive desk whose code reaches the network, runs programs
or evaluates code), a permission change that raises anything (permission_raises()), pairing a phone, and the owner's
own Publish and Sync clicks. Everything else stays in the game: job cards, starting a task, an ordinary merge, another
desk's merge (its card still asks when its code reaches the network, but its scripts never run in the game; DECISIONS
221), Undo, every Reject, and lowering a level or a budget.

Enforcement code (DECISIONS 68): a change here waits for the owner's review.
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import html
import logging
import os
import re
import secrets
import shutil
import socket
import stat
import struct
import sys
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Awaitable, Callable

from . import projects
from .charter import Charter, capability_risk
from .confirm_key import REQUEST, socket_path
from .store import agora_home, write_json

log = logging.getLogger("agora")

SETTING = "AGORA_CONFIRM_OUTSIDE"
CONFIRM_SECONDS = 600  # how long a confirmation's code works
CODE = re.compile(r"[A-Za-z0-9_-]{32}")
# A level's rank: a change to a higher one gives more authority.
RANK = {"deny": 0, "watch": 1, "suggest": 2, "ask": 3, "tell": 4}
# What a notify-send or xdg-open child may see of the server's environment: the desktop's session, nothing else.
PASS_ENV = ("PATH", "HOME", "LANG", "LC_ALL", "LC_MESSAGES", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR",
            "WAYLAND_DISPLAY", "DISPLAY", "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE", "XDG_DATA_DIRS", "XDG_CONFIG_DIRS",
            "XDG_CONFIG_HOME", "XDG_DATA_HOME", "BROWSER")
# When no channel outside the game answered. The phone decides only the kinds it shows buttons for (relay.DECIDABLE).
NOWHERE = ("Nothing outside the game could be reached (no desktop notifications or browser): decide it on your phone "
           "where it offers buttons for this card, or see the Hyprtown server's log.")
HEADERS = {
    "Content-Type": "text/html; charset=utf-8",
    "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'self'; "
                               "frame-ancestors 'none'",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
    "Cache-Control": "no-store",
    "Cross-Origin-Resource-Policy": "same-origin",
}


def enabled() -> bool:
    return os.environ.get(SETTING, "1").strip() != "0"


def approval_stakes(charter: Charter, approval: dict, option: str = "") -> str:
    """Why approving this request must be confirmed outside the game, in plain words, or "" when the game may decide
    it. Read from the request as the server filed it (the world can't write approvals). `option`: the card's second way
    to approve; one that allows a desk's sites raises its permissions (DECISIONS 222)."""
    payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
    capability_id = Charter._capability_of(approval)
    capability = charter.capabilities.get(capability_id or "")
    if capability is not None and capability_risk(capability)[1]:
        return f"“{capability.get('label') or capability_id}” always asks you"
    if approval.get("kind") in (projects.ADD, projects.NEW):  # no capability on purpose (projects.py): a new desk
        return ("it creates a new folder and " if approval.get("kind") == projects.NEW else "it creates ") + \
            "an agent with its own permissions"
    if approval.get("kind") == projects.ACCESS or option:  # DECISIONS 222: the owner widening a desk
        return "it lets a desk download from more sites or use your API keys"
    if approval.get("kind") == "task.merge" and payload.get("tests_changed"):
        return "it changes what an existing test checks"
    # A desk's merge whose code reaches the network or runs programs still asks (its card, DECISIONS 168), but only
    # the Lab's and a sensitive desk's are confirmed outside the game (DECISIONS 221): a desk's scripts never run in the
    # game, and the world already approves, without this step, Mason merges whose code does.
    if approval.get("kind") == "lab.merge" and payload.get("asks_because") and projects.private_request(approval):
        return "the code it adds reaches the network, runs programs or evaluates code, on a desk whose data is private"
    return ""


def permission_raises(changes: list[dict]) -> bool:
    """Whether a checked permissions change (Charter.check_permissions) gives anything more: a higher level, a higher
    daily limit, or no limit where there was one. Lowering only takes authority away, so the game may confirm it."""
    for change in changes:
        old, new = change.get("old"), change.get("new")
        if "capability" in change:
            if RANK.get(str(new), 0) > RANK.get(str(old), 0):
                return True
        elif new is None and old is not None:
            return True
        elif old is not None and new is not None and new > old:
            return True
    return False


# What a decision's words start with when it didn't go ahead (the acts' own refusals): never told as "Done".
REFUSED = ("Not done", "Not yet", "That was already", "It couldn't", "That confirmation")


def result_words(ok: bool, words: str) -> str:
    """What a decision confirmed outside the game did, for a plain notification: "Done: …" or "Not done: …"."""
    words = " ".join(str(words or "").split())
    if ok and not words.startswith(REFUSED):
        return "Done: " + words
    return words if words.startswith("Not done") else "Not done: " + words


@dataclass
class Offer:
    key: str  # what it decides ("approval:apr_…", "permissions:<preview token>", "phone:pair", "repo:publish")
    title: str
    lines: list[str]
    verb: str  # the button's word: "Approve", "Confirm", "Show the code"
    act: Callable[[str], Awaitable[str]]  # runs the decision (given the channel); returns what happened, in words
    digests: list[str]  # sha256 of each code it was sent with: the codes are kept nowhere but the channels they went to
    expires: float
    how: str = ""
    children: list = field(default_factory=list)
    made: float = 0.0  # when it was offered (the confirm key waits KEY_AGE before it may confirm it)
    shown: bool = False  # a notification or the page put its title in front of the owner, outside the game
    key_name: str = ""  # the confirm key's name ("Super+Y") when that key is set up, for the words the owner sees


class Confirmations:
    """One-time confirmations for decisions the world's connection may not make. offer() makes one and hands its code to
    the outside channel (`channel.deliver`); redeem() runs it once, before it expires."""

    def __init__(self, channel=None, on_change: Callable[[], Awaitable[None]] | None = None,
                 clock: Callable[[], float] = time.monotonic, seconds: float = CONFIRM_SECONDS,
                 on: bool | None = None):
        self.on = enabled() if on is None else on
        self.channel = channel
        self.on_change = on_change
        self.clock = clock
        self.seconds = seconds
        self.offers: dict[str, Offer] = {}
        self.shortcut: Shortcut | None = None  # the confirm key, once the server has started it (Linux)

    @staticmethod
    def _digest(code: str) -> str:
        return hashlib.sha256(code.encode()).hexdigest()

    def _prune(self) -> None:
        now = self.clock()
        for key in [key for key, offer in self.offers.items() if offer.expires <= now]:
            self.drop(key)

    def drop(self, key: str) -> None:
        offer = self.offers.pop(key, None)
        if offer is not None:
            for child in offer.children:  # its notification, if still up, no longer stands for anything
                if getattr(child, "returncode", 0) is None:
                    try:
                        child.terminate()
                    except ProcessLookupError:
                        pass

    async def offer(self, key: str, title: str, lines: list[str], verb: str,
                    act: Callable[[str], Awaitable[str]]) -> str:
        """A confirmation for `key`. Returns how to confirm it, for the world.

        A second press for the same decision (the same key, title and lines) while one waits never cancels it: the
        notification or page the first press opened keeps working, and the waiting confirmation is opened again with
        one more code ("Open it again", DECISIONS 220), straight in the browser where the channel can. A different
        decision under the same key (the owner's Publish click at a newer commit) replaces the older one."""
        self._prune()
        current = self.offers.get(key)
        if current is not None and (current.title, current.lines, current.verb) == (title, list(lines), verb):
            return await self._again(current)
        self.drop(key)
        code = secrets.token_urlsafe(24)
        offer = Offer(key, title, list(lines), verb, act, [self._digest(code)], self.clock() + self.seconds,
                      made=self.clock())
        self.offers[key] = offer
        if self.shortcut is not None:  # the confirm key's own code, kept only in its memory (Shortcut.hold)
            key_code = secrets.token_urlsafe(24)
            offer.digests.append(self._digest(key_code))
            self.shortcut.hold(offer, key_code)
            offer.key_name = self.shortcut.key if self.shortcut.ready() else ""
        how = ""
        if self.channel is not None:
            try:
                how = await self.channel.deliver(offer, code, self.redeem)
            except Exception:  # a channel that failed is said plainly below; nothing is decided
                log.exception("offering a confirmation outside the game failed")
        offer.how = how or NOWHERE
        log.info("confirmation outside the game offered: %s", key)
        await self._changed()
        return offer.how

    async def _again(self, offer: Offer) -> str:
        """The waiting confirmation, sent out once more with a new code of its own; the earlier codes keep working
        until one is used or it expires, and the time it works restarts."""
        code = secrets.token_urlsafe(24)
        offer.digests.append(self._digest(code))
        offer.expires = self.clock() + self.seconds
        how = ""
        if self.channel is not None:
            again = getattr(self.channel, "again", None) or self.channel.deliver
            try:
                how = await again(offer, code, self.redeem)
            except Exception:
                log.exception("opening a confirmation outside the game again failed")
        offer.how = how or offer.how or NOWHERE
        log.info("confirmation outside the game opened again: %s", offer.key)
        await self._changed()
        return offer.how

    def waiting(self, key: str) -> dict | None:
        """For the world: whether a confirmation for `key` waits, how to give it and until when. Never its code."""
        self._prune()
        offer = self.offers.get(key)
        if offer is None:
            return None
        left = max(0.0, offer.expires - self.clock())
        until = datetime.fromtimestamp(time.time() + left, timezone.utc).isoformat(timespec="seconds")
        return {"how": offer.how, "expires_at": until}

    def peek(self, code: str) -> Offer | None:
        """The confirmation a code stands for, without using it (the page that shows what it decides)."""
        self._prune()
        if not CODE.fullmatch(code or ""):
            return None
        digest = self._digest(code)
        return next((offer for offer in self.offers.values()
                     if any(secrets.compare_digest(known, digest) for known in offer.digests)), None)

    async def redeem(self, code: str, via: str) -> tuple[bool, str]:
        """Runs the decision a code stands for, once: the code stops working before it acts, whatever happens."""
        offer = self.peek(code)
        if offer is None:
            return False, ("That confirmation has expired or was already used. Press the button in the game again for a "
                           "new one.")
        self.drop(offer.key)
        log.info("confirmed outside the game (%s): %s", via, offer.key)
        try:
            words = await offer.act(via)
        except Exception as error:
            log.exception("a decision confirmed outside the game failed")
            words = f"It couldn't go ahead: {error}"
            ok = False
        else:
            ok = True
        await self._changed()
        return ok, words

    async def _changed(self) -> None:
        if self.on_change is not None:
            try:
                await self.on_change()
            except Exception:
                log.exception("telling the worlds about a confirmation failed")

    # ---- the page -------------------------------------------------------------------------------------------------

    async def http(self, path: str, host: str, port: int) -> tuple[int, str] | None:
        """/confirm/<code> shows what it decides, with its button; /confirm/<code>/yes decides it. Only under this
        server's own address (a page elsewhere that names it by another host is refused). None for other paths."""
        if not path.startswith("/confirm/"):
            return None
        if host not in (f"127.0.0.1:{port}", f"localhost:{port}"):
            return 403, page("Not here", ["Open the address the Hyprtown server gave you."])
        parts = path.split("?", 1)[0].split("/")[2:]
        code = parts[0] if parts else ""
        if len(parts) == 1:
            offer = self.peek(code)
            if offer is None:
                return 404, page("Nothing to confirm", ["That confirmation has expired or was already used. Press the "
                                                        "button in the game again for a new one."])
            return 200, page(offer.title, offer.lines, form=(f"/confirm/{code}/yes", offer.verb))
        if len(parts) == 2 and parts[1] == "yes":
            ok, words = await self.redeem(code, "browser")
            return (200 if ok else 404), page("Done" if ok else "Not done", [words])
        return 404, page("Nothing to confirm", ["Unknown address."])


def page(title: str, lines: list[str], form: tuple[str, str] | None = None) -> str:
    body = "".join(f"<p>{html.escape(line)}</p>" for line in lines)
    if form:
        body += (f'<form method="get" action="{html.escape(form[0])}"><button type="submit">{html.escape(form[1])}'
                 "</button></form><p class=small>Not you, or not now? Close this page: nothing happens.</p>")
    return ("<!doctype html><html lang=en><head><meta charset=utf-8>"
            "<meta name=viewport content='width=device-width,initial-scale=1'><meta name=robots content=noindex>"
            f"<title>Hyprtown: {html.escape(title)}</title><style>"
            ":root{color-scheme:light dark;--bg:#f4f2ee;--fg:#1d1d1b;--muted:#6b6862;--accent:#2f5d50}"
            "@media (prefers-color-scheme:dark){:root{--bg:#161615;--fg:#ecebe7;--muted:#a3a09a;--accent:#7fb7a4}}"
            "body{background:var(--bg);color:var(--fg);font:16px/1.5 system-ui,sans-serif;margin:0;padding:48px 16px}"
            "main{max-width:560px;margin:auto}h1{font-size:22px;font-weight:600}.small{color:var(--muted);"
            "font-size:14px}button{font:inherit;padding:10px 22px;border:0;border-radius:6px;background:var(--accent);"
            "color:var(--bg);cursor:pointer}</style></head><body><main>"
            f"<h1>{html.escape(title)}</h1>{body}</main></body></html>")


def _child_env() -> dict[str, str]:
    return {name: os.environ[name] for name in PASS_ENV if name in os.environ}


class Desktop:
    """The owner's desktop: a notification with the decision's button (notify-send, waiting for the press), and the
    page in their own browser (xdg-open) for Details or when there are no notifications. Linux; on a Mac neither tool
    is there and the page opens with `open`."""

    def __init__(self, url_for: Callable[[str], str], which=shutil.which, spawn=asyncio.create_subprocess_exec):
        self.url_for = url_for
        self.which = which
        self.spawn = spawn

    async def deliver(self, offer: Offer, code: str, redeem) -> str:
        key = offer.key_name
        if self.which("notify-send"):
            lines = ([f"Press {key} to confirm."] if key else []) + offer.lines[:6]
            argv = ["notify-send", "--app-name=Hyprtown", "--urgency=critical",
                    f"--expire-time={int((offer.expires - time.monotonic()) * 1000)}",
                    f"--action=confirm={offer.verb}", "--action=details=Details…",
                    # A click on the card itself: the only action some desktops run (the Omarchy shell shows no
                    # buttons), so it opens the page with the decision's button.
                    "--action=default=Open in your browser", "--",
                    offer.title, html.escape("\n".join(lines), quote=False)]
            child = await self.spawn(*argv, stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE,
                                     stderr=asyncio.subprocess.DEVNULL, env=_child_env())
            offer.children.append(child)
            offer.shown = True
            asyncio.get_running_loop().create_task(self._answer(child, offer, code, redeem))
            if key:
                return (f"press {key} to confirm (the notification on your desktop names what it confirms), or click "
                        f"the notification and press “{offer.verb}” on the page it opens. It works once, for 10 minutes.")
            return (f"click the notification on your desktop, then press “{offer.verb}” on the page it opens in your "
                    "browser (or the notification's own button, where your desktop shows one). It works once, for "
                    "10 minutes.")
        if await self.open_page(code):
            offer.shown = True
            return (f"press “{offer.verb}” on the page that opened in your browser" + (f", or press {key}" if key else "")
                    + ". It works once, for 10 minutes.")
        return ""

    async def again(self, offer: Offer, code: str, redeem) -> str:
        """The owner asked for a waiting confirmation once more: its page opens straight in their browser (a desktop
        whose notifications show no buttons needs that page anyway); a notification only when no browser opens."""
        if await self.open_page(code):
            offer.shown = True
            return (f"press “{offer.verb}” on the page that opened in your browser (the notification still works too"
                    + (f", and so does {offer.key_name}" if offer.key_name else "") + "). It works once, for 10 minutes.")
        return await self.deliver(offer, code, redeem)

    async def _answer(self, child, offer: Offer, code: str, redeem) -> None:
        try:
            out = await asyncio.wait_for(child.stdout.read(), max(1.0, offer.expires - time.monotonic()))
        except asyncio.TimeoutError:
            if child.returncode is None:
                child.terminate()
            return
        choice = out.decode(errors="replace").strip()
        if choice == "confirm":
            ok, words = await redeem(code, "desktop")
            await self.tell(result_words(ok, words))
        elif choice in ("details", "default"):
            await self.open_page(code)

    async def tell(self, words: str) -> None:
        """What a decision from the notification did, as a plain notification (no buttons)."""
        if not self.which("notify-send"):
            return
        try:
            child = await self.spawn("notify-send", "--app-name=Hyprtown", "--", "Hyprtown",
                                     html.escape(words, quote=False), stdin=asyncio.subprocess.DEVNULL,
                                     stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
                                     env=_child_env())
            await child.wait()
        except OSError:
            log.exception("telling the desktop what happened failed")

    async def open_page(self, code: str) -> bool:
        opener = self.which("xdg-open") or self.which("open")
        if not opener:
            return False
        try:
            child = await self.spawn(opener, self.url_for(code), stdin=asyncio.subprocess.DEVNULL,
                                     stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
                                     env=_child_env())
            await asyncio.wait_for(child.wait(), 10)
            return child.returncode == 0
        except (OSError, asyncio.TimeoutError):
            log.exception("opening the confirmation page failed")
            return False


class Recorder:
    """The offline test server's channel (--fake): nothing reaches the desktop. The tests read the codes from here, and
    the end-to-end test from `path` (the throwaway home's outside_codes.json), as a stand-in for the owner's eyes; a
    live server never writes a code anywhere."""

    def __init__(self, path=None):
        self.codes: dict[str, str] = {}
        self.path = path

    async def deliver(self, offer: Offer, code: str, redeem) -> str:
        self.codes[offer.key] = code
        offer.shown = True  # what it stands in for, the notification, would have shown it
        if self.path is not None:
            self.path.write_text(json.dumps(self.codes), encoding="utf-8")
        return f"press “{offer.verb}” on the notification on your desktop (the offline test server shows none)."


# ---- the confirm key (DECISIONS 272) ---------------------------------------------------------------------------------

KEY_SETTING = "AGORA_CONFIRM_KEY"  # the key's name in the words the owner sees; the binding itself is the desktop's
DEFAULT_KEY = "Super+Y"
KEY_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9+ _-]{0,23}")
KEY_AGE = 1.0  # a confirmation younger than this (seconds) isn't confirmed by the key: it may not have been seen
KEY_FRESH = 30 * 24 * 3600  # a press this recent says the key is set up (the cards then name it)
KEY_RECORD = "shortcut.json"  # AGORA_HOME: when the key was last pressed, and its name then
READ_SECONDS = 2.0  # how long a peer has to say what it asks
GODOT = "godot"  # a program whose file name has this in it (any case) is Godot


def key_name(environ=None) -> str:
    """The confirm key's name for the words the owner sees: AGORA_CONFIRM_KEY, else Super+Y."""
    named = (os.environ if environ is None else environ).get(KEY_SETTING, "").strip()
    return named if KEY_NAME.fullmatch(named) else DEFAULT_KEY


def godot_programs(environ=None, which=shutil.which) -> set[str]:
    """The Godot programs this machine runs, resolved: AGORA_GODOT and `godot` on the PATH (beside any file named
    like Godot, is_godot())."""
    environ = os.environ if environ is None else environ
    found = set()
    for candidate in (environ.get("AGORA_GODOT", ""), which("godot") or ""):
        if candidate:
            try:
                found.add(os.path.realpath(candidate))
            except OSError:
                pass
    return found


def is_godot(exe: str, known: set[str]) -> bool:
    exe = exe.removesuffix(" (deleted)")
    return GODOT in os.path.basename(exe).lower() or exe in known


def parent_of(pid: int, proc: Path) -> int:
    """A process's parent, from /proc/<pid>/stat (the fields after the name, which may hold spaces and brackets)."""
    try:
        fields = (proc / str(pid) / "stat").read_text(encoding="utf-8", errors="replace").rpartition(")")[2].split()
        return int(fields[1])
    except (OSError, ValueError, IndexError):
        return 0


def peer_refusal(pid: int, uid: int, *, own_uid: int, godot: set[str], proc: Path = Path("/proc")) -> str:
    """Why the confirm key's peer may not confirm anything, in words, or "": another user; a process this can't see
    or name; Godot itself (the game, whose merged code may build a StreamPeerUDS); or a program a Godot process started
    (its parents, read up to init). A program that detached from the game is past what this can tell (DECISIONS 182)."""
    if uid != own_uid:
        return "another user"
    if pid <= 0:
        return "a process the Hyprtown server can't see"
    chain, current = [], pid
    while current > 1 and current not in chain and len(chain) < 64:
        chain.append(current)
        current = parent_of(current, proc)
    for index, each in enumerate(chain):
        try:
            exe = os.readlink(proc / str(each) / "exe")
        except OSError:
            if index == 0:
                return "a program the Hyprtown server can't identify"
            continue  # a parent of another user's (the session's root-owned start), past the game's reach
        if is_godot(exe, godot):
            return "the game itself" if index == 0 else "a program the game started"
    return ""


class Shortcut:
    """The confirm key (DECISIONS 272: an approval that takes the owner out of the game should be one they can give
    without leaving it, rather than in a browser tab). The owner's desktop binds a key (Super+Y) to confirm_key.py, which asks
    over a Unix socket in a private folder under $XDG_RUNTIME_DIR (the folder 0700, the socket 0600, one per port).

    A press confirms only when exactly one confirmation waits, at least KEY_AGE old, and a notification or the page
    already showed its title outside the game; with several waiting it confirms nothing and says how many; with none,
    "Nothing is waiting". Only a peer of the same user that is neither Godot nor a program Godot started may press
    (peer_refusal, from SO_PEERCRED); a refused one is said on the desktop too. The decision goes through redeem() like
    every other channel ("you (shortcut)") with a code of its own, held here in memory only (hold()), and its answer is
    posted as a plain notification naming what was decided. Set up: a press in the last KEY_FRESH says so (the client's
    first press is its hello, kept in AGORA_HOME/shortcut.json); only then do the cards and notifications name the key,
    so nobody is told to press a key that isn't bound. Linux only (SO_PEERCRED, $XDG_RUNTIME_DIR); elsewhere it stays
    off and nothing changes.

    Enforcement code (DECISIONS 68): a change here waits for the owner's review."""

    def __init__(self, confirmations: Confirmations, tell: Callable[[str], Awaitable[None]], *, port: int,
                 path: Path | None = None, key: str | None = None, uid: int | None = None,
                 godot: set[str] | None = None, proc: Path = Path("/proc"), record: Path | None = None,
                 wall: Callable[[], float] = time.time):
        self.confirmations = confirmations
        self.tell = tell
        self.key = key or key_name()
        if path is None:
            found = socket_path(port)
            path = Path(found) if found else None
        self.path = path
        self.uid = os.getuid() if uid is None else uid
        self.godot = godot_programs() if godot is None else godot
        self.proc = proc
        self.record = record or agora_home() / KEY_RECORD
        self.wall = wall
        self.codes: dict[str, str] = {}
        self.server: asyncio.base_events.Server | None = None
        self.inode = 0
        self.lock = asyncio.Lock()
        self.pressed_at = self._load()
        confirmations.shortcut = self

    # ---- set up ---------------------------------------------------------------------------------------------------

    def _load(self) -> float:
        try:
            data = json.loads(self.record.read_text(encoding="utf-8"))
            return float(data.get("pressed_at") or 0.0) if isinstance(data, dict) else 0.0
        except (OSError, ValueError, TypeError):
            return 0.0

    def ready(self) -> bool:
        """Whether the key is set up: listening, and pressed (from an accepted peer) within KEY_FRESH."""
        return self.server is not None and self.pressed_at > 0 and self.wall() - self.pressed_at < KEY_FRESH

    def _pressed(self) -> bool:
        """A press from an accepted peer: the key is set up from now (the client's hello). True when it wasn't."""
        first = not self.ready()
        self.pressed_at = self.wall()
        try:
            write_json(self.record, {"pressed_at": self.pressed_at, "key": self.key})
        except OSError:
            log.exception("the confirm key's record couldn't be written")
        return first

    def hold(self, offer: Offer, code: str) -> None:
        """The key's own code for a new confirmation (Confirmations.offer), kept here only."""
        self.codes = {key: kept for key, kept in self.codes.items() if key in self.confirmations.offers}
        self.codes[offer.key] = code

    # ---- the socket -----------------------------------------------------------------------------------------------

    def _private_folder(self, folder: Path) -> None:
        """The socket's folder: made 0700 inside a runtime folder of this user's that only they can enter; anything
        else (a link, another owner, a looser runtime folder) refuses."""
        me = os.getuid()
        runtime = os.lstat(folder.parent)
        if not stat.S_ISDIR(runtime.st_mode) or runtime.st_uid != me or runtime.st_mode & 0o077:
            raise OSError(f"{folder.parent} isn't a private folder of this user's")
        try:
            os.mkdir(folder, 0o700)
        except FileExistsError:
            pass
        info = os.lstat(folder)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != me:
            raise OSError(f"{folder} isn't a folder of this user's")
        if stat.S_IMODE(info.st_mode) != 0o700:
            os.chmod(folder, 0o700)

    async def start(self) -> bool:
        """Listens (the server calls this once its port is its own, so a socket left at this port's path is an earlier
        server's). False, said in the log, where it can't: no runtime folder, not Linux, the folder not private."""
        if self.path is None or not hasattr(socket, "SO_PEERCRED") or not sys.platform.startswith("linux"):
            log.info("the confirm key is off here (no runtime folder or no SO_PEERCRED)")
            return False
        sock = None
        try:
            self._private_folder(self.path.parent)
            try:
                os.unlink(self.path)
            except FileNotFoundError:
                pass
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.bind(str(self.path))
            os.chmod(self.path, 0o600)
            sock.listen(8)
            sock.setblocking(False)
            self.inode = os.stat(self.path).st_ino
            self.server = await asyncio.start_unix_server(self._client, sock=sock)
        except OSError:
            log.exception("the confirm key couldn't listen at %s", self.path)
            if sock is not None and self.server is None:
                sock.close()
            return False
        log.info("the confirm key listens at %s (%s)", self.path, "set up" if self.ready() else "not pressed yet")
        return True

    async def stop(self) -> None:
        if self.server is not None:
            self.server.close()
            await self.server.wait_closed()
            self.server = None
        try:
            if self.path is not None and self.inode and os.stat(self.path).st_ino == self.inode:
                os.unlink(self.path)  # only our own: a newer server's socket stays
        except OSError:
            pass

    async def _client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            # Who connected (the kernel's record of the peer, taken at connect()), read once its request is in: a
            # socket closed with the request unread would reset the peer before it reads the answer.
            try:
                line = await asyncio.wait_for(reader.readline(), READ_SECONDS)
            except (asyncio.TimeoutError, ValueError):
                line = b""
            sock = writer.get_extra_info("socket")
            size = struct.calcsize("3i")
            pid, uid, _gid = struct.unpack("3i", sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, size))
            refusal = peer_refusal(pid, uid, own_uid=self.uid, godot=self.godot, proc=self.proc)
            if refusal:
                log.warning("the confirm key refused a press from %s (pid %d, uid %d)", refusal, pid, uid)
                words = f"Not done: a press came from {refusal}, not your key, so nothing was decided."
                await self._answer(writer, False, words)
                if uid == self.uid:
                    await self._tell(words)  # the owner hears that something tried
                return
            if line != REQUEST:
                await self._answer(writer, False, "Not done: the Hyprtown server didn't understand the request.")
                return
            async with self.lock:  # two presses at once: one after the other, never one confirmation twice
                ok, words = await self.press()
            await self._answer(writer, ok, words)
            await self._tell(words)
        except Exception:
            log.exception("the confirm key's press failed")
        finally:
            try:
                writer.close()
                await writer.wait_closed()
            except (OSError, ConnectionError):
                pass

    async def _answer(self, writer: asyncio.StreamWriter, ok: bool, words: str) -> None:
        writer.write((json.dumps({"ok": ok, "words": words}) + "\n").encode())
        await writer.drain()

    async def _tell(self, words: str) -> None:
        try:
            await self.tell(words)
        except Exception:
            log.exception("telling the desktop what the confirm key did failed")

    # ---- a press --------------------------------------------------------------------------------------------------

    async def press(self) -> tuple[bool, str]:
        """An accepted peer pressed the key: (confirmed, the words for its notification)."""
        confirmations = self.confirmations
        confirmations._prune()
        if self._pressed():
            await confirmations._changed()  # set up from now: the waiting cards name the key
        offers = list(confirmations.offers.values())
        if not offers:
            return False, "Nothing is waiting."
        if len(offers) > 1:
            names = "; ".join(f"“{offer.title}”" for offer in offers[:3]) + ("; …" if len(offers) > 3 else "")
            return False, f"Not done: {len(offers)} waiting ({names}): open the page or the phone."
        offer = offers[0]
        if confirmations.clock() - offer.made < KEY_AGE:
            return False, f"Not done: “{offer.title}” only just appeared. Press {self.key} again to confirm it."
        if not offer.shown:
            return False, (f"Not done: “{offer.title}” was never shown on your desktop, so {self.key} can't confirm it: "
                           "open the page or the phone.")
        code = self.codes.get(offer.key, "")
        if confirmations.peek(code) is not offer:
            return False, f"Not done: “{offer.title}” can't be confirmed with {self.key}: open the page or the phone."
        ok, words = await confirmations.redeem(code, "shortcut")
        self.codes.pop(offer.key, None)
        return ok, result_words(ok, words)
