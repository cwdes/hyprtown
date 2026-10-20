"""The Workshop's terminal (DECISIONS 274).

The owner sits at the building's desk and presses C: the view eases onto the glass (claude_code_screen.gd) and the world
asks this module to lay the owner's own terminal window over it. The window is foot, the owner's terminal, attached to
a private tmux session in this checkout whose shell opens Claude Code's agent view (`claude agents`; Ctrl+Z gives the
shell: terminal_shell.bash). The compositor (Hyprland) places it, so the owner's keys go from the keyboard to the
compositor to foot and never pass through the game. That is the security design (§3): merged game code runs in the
game's process, and a full-access shell must not be one method call away from it.

What the server does here, and all it does:
- opens the window through Hyprland's exec, with window rules attached to that one window (EXEC_RULES): floating; no
  border, rounding, shadow, blur or animation; opaque; never focused on its own (no initial focus, not when the pointer
  passes over it, not when it asks to be activated). It opens on a special workspace of its own, out of sight. Once it
  maps, the looks are set again as the window's own properties (PROPS), which outlast a reload of the owner's config;
- places it over the glass on the game's workspace, from a rectangle the world sends, checked here (placement()):
  inside the game's own window, which is the window of the process holding this world's connection to the server
  (connection_pid(), from /proc: nothing the world says), large, centred and of a sane size;
- hides it, back on its special workspace and still running with its tmux session, when the world asks, when focus
  leaves it, when the game's window changes size, closes or loses its world, and when the server stops; re-places it
  when the game's window only moves;
- reads: Hyprland's window list and events, and `claude agents --json` (the sessions' states, for the glass).

What it never does is write into the terminal: no tmux command at all from here (the session's options are part of the
command line foot starts with), no wtype or other synthetic input, and it never focuses the window. Hyprland is reached
only through Hypr, which sends nothing but the DISPATCHERS, each naming the terminal's own window, and the exec of the
one command line terminal_command() builds. The world's connection can ask "show" with a rectangle and "hide": nothing
it sends reaches the terminal's input.

Linux under Hyprland only (unavailable() says why not, in plain words); elsewhere the glass says so and nothing changes.

Enforcement code (DECISIONS 68, 274): a change here waits for the owner's review.
"""
from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import math
import os
import re
import shlex
import shutil
import sys
import time
from pathlib import Path
from typing import AsyncIterator, Awaitable, Callable, Iterable

from .store import REPO_ROOT

log = logging.getLogger("agora")

# "0" turns the terminal off on any server; "1" lets the offline test server (--fake) open the real one (the end-to-end
# check on a test monitor). Off on the offline test server otherwise: tests never open windows on the owner's desktop.
SETTING = "AGORA_TERMINAL"
SESSION = "claude"
SHELL_RC = Path(__file__).with_name("terminal_shell.bash")
TITLE = "Hyprtown terminal"
PROGRAMS = ("hyprctl", "foot", "tmux", "bash")
# The rules the window opens with: Hyprland's exec rules, for this one window only (nothing in the owner's config).
EXEC_RULES: dict[str, object] = {
    "float": True,
    "no_initial_focus": True,          # §3, gap 1: it never takes the keyboard by itself; only the owner's click
    "no_follow_mouse": True,           # Omarchy focuses what the pointer passes over: not this window
    "focus_on_activate": False,        # nor when it asks to be activated (Omarchy turns that on for every window)
    "suppress_event": "activate activatefocus fullscreen maximize fullscreenoutput",
    "border_size": 0,
    "rounding": 0,
    "no_shadow": True,
    "no_blur": True,
    "no_anim": True,
    "decorate": False,
    "opacity": "1 override 1 override",  # opaque, though Omarchy dims every window a little
    "tag": "-default-opacity",
}
# The same, as the window's own properties once it maps: a property outlasts a reload of the owner's config, which
# applies the config's rules again (Omarchy's dimming among them) and forgets exec rules.
PROPS: dict[str, str] = {
    "border_size": "0", "rounding": "0", "no_shadow": "1", "no_blur": "1", "no_anim": "1", "decorate": "0",
    "no_follow_mouse": "1", "focus_on_activate": "0",
    "opacity": "1", "opacity_override": "1", "opacity_inactive": "1", "opacity_inactive_override": "1",
}
# The only things this module asks of Hyprland's dispatcher, each for the terminal's own window (Hypr.dispatch).
DISPATCHERS = ("hl.dsp.window.move", "hl.dsp.window.resize", "hl.dsp.window.set_prop", "hl.dsp.window.alter_zorder")
ADDRESS = re.compile(r"0x[0-9a-f]{1,16}")
WORKSPACE_NAME = re.compile(r"[A-Za-z0-9_.:-]{1,64}")

# The glass the world sends: inside the game's window, at least MIN_SHARE of its width or height (the view frames it at
# screen_use.FILL, 0.76), its middle within CENTRE of the window's size from the window's middle (the view turns to the
# glass's middle), at least MIN_PIXELS; the world's idea of its window's size within SIZE_SLACK of Hyprland's.
MIN_SHARE = 0.5
CENTRE = 0.05
MIN_PIXELS = (320, 180)
SIZE_SLACK = 0.02
EDGE_SLACK = 2.0
MAX_PIXELS = 32768

OPEN_SECONDS = 8.0       # how long the window may take to map after the exec
GEOMETRY_EVERY = 0.3     # how often the game's window is looked at while the terminal is shown (no event says it moved)
SESSIONS_EVERY = 5.0     # how often `claude agents --json` is read while a world is connected
SESSION_ROWS = 8
HYPRCTL_SECONDS = 3.0

# Why it was hidden, for the world: the owner left (focus, closed, game, left) or the game's window changed (moved).
REASONS = ("asked", "focus", "moved", "closed", "game", "left", "stopped")


class Refused(Exception):
    """A request the module won't carry out, in words for the owner; `reason` "moved" when the game's window was
    changing under it (the world frames the glass again and asks once more)."""

    def __init__(self, words: str, reason: str = "refused"):
        super().__init__(words)
        self.reason = reason


# ---- programs -----------------------------------------------------------------------------------------------------

async def run_program(argv: list[str], env: dict[str, str], timeout: float) -> tuple[int, str]:
    """A program's exit code and output; (-1, why) when it couldn't run or took longer than `timeout`."""
    try:
        process = await asyncio.create_subprocess_exec(
            *argv, stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
            env=env)
    except OSError as error:
        return -1, str(error)
    try:
        out, err = await asyncio.wait_for(process.communicate(), timeout)
    except asyncio.TimeoutError:
        with contextlib.suppress(ProcessLookupError):
            process.kill()
        await process.wait()
        return -1, f"{argv[0]} took longer than {timeout:g} s"
    text = out.decode("utf-8", "replace")
    if process.returncode != 0 and not text.strip():
        text = err.decode("utf-8", "replace")
    return process.returncode or 0, text


def lua_string(text: str) -> str:
    """`text` as a Lua string literal: printable ASCII as is (\\ and " escaped), other bytes as decimal escapes.
    Control characters are refused: nothing this module sends has a line break."""
    out = ['"']
    for byte in text.encode("utf-8"):
        if byte < 0x20 or byte == 0x7F:
            raise ValueError("a control character in a Lua string")
        if byte in (0x22, 0x5C):
            out.append("\\" + chr(byte))
        elif byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append(f"\\{byte:03d}")
    out.append('"')
    return "".join(out)


def lua_value(value: object) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, str):
        return lua_string(value)
    raise ValueError(f"no Lua value for {value!r}")


def lua_table(fields: dict[str, object]) -> str:
    for key in fields:
        if not re.fullmatch(r"[a-z_]+", key):
            raise ValueError(f"not a Lua field name: {key!r}")
    return "{ " + ", ".join(f"{key} = {lua_value(value)}" for key, value in fields.items()) + " }"


def terminal_command(app_id: str, socket_name: str, repo: Path, rc: Path = SHELL_RC) -> str:
    """The one command line the window opens with (Hyprland runs it with /bin/sh -c): foot, the owner's terminal, with
    its own app id (how this module knows its window), attached to the building's tmux session on its own socket, made
    if missing in `repo` with the owner's shell (terminal_shell.bash). tmux reads the owner's own tmux.conf as it starts;
    the options after it are the building's: no status bar (the glass is the window); extended keys on, so Shift+Enter
    reaches Claude Code as a key of its own (Claude Code asks tmux for them: checked 19 Oct with tmux 3.7c, a new line
    in agent view's box); and a title the desktop's bar can name. They are part of the command foot starts with, set
    before the session's pane is made, never sent later."""
    tmux = ["tmux", "-L", socket_name, "start-server",
            ";", "set-option", "-g", "status", "off",
            ";", "set-option", "-g", "extended-keys", "on",
            ";", "set-option", "-g", "set-titles", "on",
            ";", "set-option", "-g", "set-titles-string", TITLE + ": #{pane_title}",
            ";", "new-session", "-A", "-s", SESSION, "-c", str(repo), f"bash --rcfile {shlex.quote(str(rc))} -i"]
    argv = ["foot", f"--app-id={app_id}", f"--title={TITLE}", f"--working-directory={repo}", *tmux]
    return " ".join(shlex.quote(part) for part in argv)


# ---- which window is the game's -----------------------------------------------------------------------------------

def _socket_inodes(server_port: int, peer_port: int, proc: Path) -> set[str]:
    """The inodes of the client end of a localhost TCP connection to `server_port` from `peer_port`, from
    /proc/net/tcp and tcp6 (ESTABLISHED)."""
    found = set()
    for table in ("tcp", "tcp6"):
        try:
            lines = (proc / "net" / table).read_text(encoding="ascii", errors="replace").splitlines()[1:]
        except OSError:
            continue
        for line in lines:
            fields = line.split()
            if len(fields) < 10 or fields[3] != "01":
                continue
            try:
                local_port = int(fields[1].rpartition(":")[2], 16)
                remote_port = int(fields[2].rpartition(":")[2], 16)
            except ValueError:
                continue
            if local_port == peer_port and remote_port == server_port:
                found.add(fields[9])
    found.discard("0")
    return found


def connection_pid(server_port: int, peer: object, pids: Iterable[int], proc: Path = Path("/proc")) -> int:
    """The process among `pids` (the windows' processes) that holds the client end of this server's connection from
    `peer` ((host, port), the world's address as the server sees it), or 0: the world can't say which window is its."""
    try:
        peer_port = int(peer[1])  # type: ignore[index]
    except (TypeError, ValueError, IndexError):
        return 0
    inodes = _socket_inodes(server_port, peer_port, proc)
    if not inodes:
        return 0
    wanted = {f"socket:[{inode}]" for inode in inodes}
    for pid in pids:
        if pid <= 0:
            continue
        folder = proc / str(pid) / "fd"
        try:
            names = os.listdir(folder)
        except OSError:
            continue
        for name in names:
            try:
                if os.readlink(folder / name) in wanted:
                    return pid
            except OSError:
                continue
    return 0


# ---- where the glass is -------------------------------------------------------------------------------------------

def _numbers(value: object, count: int) -> list[float] | None:
    if not isinstance(value, (list, tuple)) or len(value) != count:
        return None
    out = []
    for item in value:
        if isinstance(item, bool) or not isinstance(item, (int, float)) or not math.isfinite(item):
            return None
        out.append(float(item))
    return out


def placement(rect: object, window: object, game: dict) -> tuple[int, int, int, int]:
    """Where the terminal goes, in the desktop's coordinates (x, y, width, height): the glass `rect` [x, y, w, h] in the
    game window's own pixels, its window `window` [w, h] as the game sees it, mapped onto the game's window as Hyprland
    has it (`game`: at, size). Refused unless the glass is inside the window, large, centred and of a sane size."""
    box = _numbers(rect, 4)
    size = _numbers(window, 2)
    if box is None or size is None:
        raise Refused("The world didn't say where the glass is.")
    width, height = size
    if not (1 <= width <= MAX_PIXELS and 1 <= height <= MAX_PIXELS):
        raise Refused("The world's window size makes no sense.")
    at = _numbers(game.get("at"), 2)
    real = _numbers(game.get("size"), 2)
    if at is None or real is None or real[0] < 1 or real[1] < 1:
        raise Refused("Hyprland didn't say where the game's window is.")
    scale_x, scale_y = real[0] / width, real[1] / height
    if abs(scale_x - scale_y) > SIZE_SLACK * max(scale_x, scale_y):
        raise Refused("The game's window is changing size.", "moved")
    x, y, w, h = box
    if w <= 0 or h <= 0 or x < -EDGE_SLACK or y < -EDGE_SLACK or x + w > width + EDGE_SLACK \
            or y + h > height + EDGE_SLACK:
        raise Refused("The glass isn't wholly inside the game's window.")
    if w < MIN_SHARE * width and h < MIN_SHARE * height:
        raise Refused("The glass is too small on the window for your terminal: it opens only when the view is framed "
                      "on it.")
    if abs(x + w / 2 - width / 2) > CENTRE * width or abs(y + h / 2 - height / 2) > CENTRE * height:
        raise Refused("The glass isn't in the middle of the window: your terminal opens only when the view is framed "
                      "on it.")
    left = round(at[0] + max(x, 0.0) * scale_x)
    top = round(at[1] + max(y, 0.0) * scale_y)
    right = round(at[0] + min(x + w, width) * scale_x)
    bottom = round(at[1] + min(y + h, height) * scale_y)
    if right - left < MIN_PIXELS[0] or bottom - top < MIN_PIXELS[1]:
        raise Refused("The game's window is too small for your terminal.")
    return left, top, right - left, bottom - top


def geometry(client: dict) -> dict:
    """What of a window decides where the terminal goes: where it is, its size, its workspace, whether it's full
    screen."""
    workspace = client.get("workspace") if isinstance(client.get("workspace"), dict) else {}
    return {"address": str(client.get("address", "")), "at": list(client.get("at") or []),
            "size": list(client.get("size") or []), "workspace": workspace.get("id"),
            "workspace_name": str(workspace.get("name", "")), "fullscreen": client.get("fullscreen", 0),
            "monitor": client.get("monitor")}


def workspace_selector(where: dict) -> str:
    """How Hyprland's dispatcher names the game's workspace: its id, or a special one's name."""
    ident = where.get("workspace")
    if isinstance(ident, int) and not isinstance(ident, bool) and ident > 0:
        return str(ident)
    name = str(where.get("workspace_name", ""))
    if name.startswith("special:") and WORKSPACE_NAME.fullmatch(name):
        return name
    raise Refused("The game's window isn't on a workspace your terminal can join.")


# ---- the sessions on the glass ------------------------------------------------------------------------------------

STATES = {"busy": "working", "waiting": "waiting", "idle": "idle"}


def sessions_from(text: str, home: str) -> list[dict]:
    """`claude agents --json`'s sessions, as the glass shows them: name, folder (the home folder as ~), state
    (working, waiting or idle; anything else "unknown") and what a waiting one waits for. Waiting first, then working,
    then idle; at most SESSION_ROWS."""
    try:
        records = json.loads(text)
    except ValueError:
        raise ValueError("Claude Code's list of sessions wasn't JSON")
    if not isinstance(records, list):
        raise ValueError("Claude Code's list of sessions wasn't a list")
    rows = []
    for record in records:
        if not isinstance(record, dict):
            continue
        folder = str(record.get("cwd", ""))
        if home and (folder == home or folder.startswith(home.rstrip("/") + "/")):
            folder = "~" + folder[len(home.rstrip("/")):]
        waiting_for = record.get("waitingFor")
        rows.append({"name": str(record.get("name") or record.get("sessionId") or "a session")[:60],
                     "folder": folder[-60:],
                     "state": STATES.get(str(record.get("status", "")), "unknown"),
                     "waiting_for": str(waiting_for)[:80] if isinstance(waiting_for, str) else "",
                     "kind": str(record.get("kind", ""))[:20],
                     "started": record.get("startedAt") if isinstance(record.get("startedAt"), (int, float)) else 0})
    order = {"waiting": 0, "working": 1, "idle": 2, "unknown": 3}
    rows.sort(key=lambda row: (order[row["state"]], -float(row["started"] or 0)))
    return [{key: value for key, value in row.items() if key != "started"} for row in rows[:SESSION_ROWS]]


# ---- Hyprland -----------------------------------------------------------------------------------------------------

class Hypr:
    """Hyprland's IPC, as this module may use it: the window list (hyprctl clients), the DISPATCHERS on one window, the
    exec of terminal_command() with EXEC_RULES, and the event socket, which is read-only."""

    def __init__(self, environ=None, run: Callable[..., Awaitable[tuple[int, str]]] = run_program):
        self.environ = os.environ if environ is None else environ
        self.run = run

    def instance(self) -> Path | None:
        """The running Hyprland's folder: the one the environment names, else the only one with a live socket (a
        server started before Hyprland restarted keeps an old signature)."""
        runtime = self.environ.get("XDG_RUNTIME_DIR", "")
        if not runtime:
            return None
        root = Path(runtime) / "hypr"
        named = self.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
        if named and (root / named / ".socket.sock").exists():
            return root / named
        try:
            live = [folder for folder in root.iterdir() if (folder / ".socket.sock").exists()]
        except OSError:
            return None
        return live[0] if len(live) == 1 else None

    def env(self) -> dict[str, str]:
        found = self.instance()
        env = {key: self.environ[key] for key in ("PATH", "HOME", "LANG", "XDG_RUNTIME_DIR") if key in self.environ}
        if found is not None:
            env["HYPRLAND_INSTANCE_SIGNATURE"] = found.name
        return env

    async def _hyprctl(self, *args: str) -> str:
        code, out = await self.run(["hyprctl", *args], self.env(), HYPRCTL_SECONDS)
        if code != 0:
            raise OSError(f"hyprctl {args[0]} failed: {out.strip()[:200]}")
        return out

    async def clients(self) -> list[dict]:
        out = await self._hyprctl("-j", "clients")
        try:
            clients = json.loads(out)
        except ValueError as error:
            raise OSError(f"hyprctl clients said something that isn't JSON: {error}")
        return [client for client in clients if isinstance(client, dict)] if isinstance(clients, list) else []

    async def dispatch(self, dispatcher: str, address: str, fields: dict[str, object]) -> None:
        """One of DISPATCHERS, on the window at `address` (the terminal's), with `fields`."""
        if dispatcher not in DISPATCHERS:
            raise ValueError(f"{dispatcher} is not a dispatcher the terminal uses")
        if not ADDRESS.fullmatch(address):
            raise ValueError("not a window address")
        text = f"{dispatcher}({lua_table({'window': 'address:' + address, **fields})})"
        out = await self._hyprctl("dispatch", text)
        if out.strip() != "ok":
            raise OSError(f"Hyprland refused {dispatcher}: {out.strip()[:200]}")

    async def exec(self, command: str, rules: dict[str, object]) -> None:
        """Hyprland starts `command` (terminal_command()'s) with `rules` for the window it opens."""
        out = await self._hyprctl("eval", f"hl.exec_cmd({lua_string(command)}, {lua_table(rules)})")
        if out.strip() != "ok":
            raise OSError(f"Hyprland didn't start the terminal: {out.strip()[:200]}")

    async def events(self) -> AsyncIterator[str]:
        """Hyprland's events, one line each, for as long as its event socket stays open; first CONNECTED, once it is."""
        found = self.instance()
        if found is None:
            return
        reader, writer = await asyncio.open_unix_connection(str(found / ".socket2.sock"), limit=1 << 20)
        try:
            yield CONNECTED
            while True:
                line = await reader.readline()
                if not line:
                    return
                yield line.decode("utf-8", "replace").rstrip("\n")
        finally:
            writer.close()


# What events() says first, once Hyprland's event socket is open (not one of Hyprland's own events).
CONNECTED = "agora-connected>>"


def _hex(address: str) -> str:
    """A window address as events and the window list both give it, without the 0x."""
    return address.lower().removeprefix("0x")


# ---- the terminal -------------------------------------------------------------------------------------------------

class Terminal:
    """The building's terminal: one window, shown over the glass or hidden on its own special workspace (module doc)."""

    def __init__(self, broadcast: Callable[[dict], Awaitable[None]], *, worlds: Callable[[], int] = lambda: 0,
                 fake: bool = False, port: int = 8765, repo: Path = REPO_ROOT, environ=None, hypr: Hypr | None = None,
                 which=shutil.which, proc: Path = Path("/proc"), platform: str = sys.platform,
                 run: Callable[..., Awaitable[tuple[int, str]]] = run_program, sleep=asyncio.sleep):
        self.broadcast = broadcast
        self.worlds = worlds
        self.fake = fake
        self.port = port
        self.repo = repo
        self.environ = os.environ if environ is None else environ
        self.hypr = hypr or Hypr(self.environ, run)
        self.which = which
        self.proc = proc
        self.platform = platform
        self.run = run
        self.sleep = sleep
        self.address = ""       # the terminal's window, once open ("0x…")
        self.state = "hidden"   # "hidden" (on its special workspace, or not open) or "shown" (over the glass)
        self.reason = ""        # why it was last hidden (REASONS)
        self.focused = False    # the owner clicked into it since it was shown
        self.active = ""        # the focused window, from Hyprland's events (hex, no 0x)
        self.game: dict = {}    # the game's window as it was when the terminal was placed (geometry())
        self.box: tuple[int, int, int, int] | None = None  # where the terminal went, relative to the game's window
        self.asker = None       # the world's connection that asked to show it
        self.sessions: list[dict] = []
        self.sessions_note = "Claude Code's sessions aren't read yet."
        self.watching = False   # Hyprland's events are heard: nothing is shown without it (focus leaving must hide it)
        self._lock = asyncio.Lock()
        self._poke = asyncio.Event()
        self._tasks: list[asyncio.Task] = []

    # -- names --

    @property
    def app_id(self) -> str:
        return f"agora-terminal-{self.port}"

    @property
    def hidden_workspace(self) -> str:
        return f"special:agora-terminal-{self.port}"

    @property
    def socket_name(self) -> str:
        return f"agora-{self.port}"

    # -- whether it can be done here --

    def enabled(self) -> bool:
        setting = self.environ.get(SETTING, "").strip()
        if setting == "0":
            return False
        return setting == "1" or not self.fake

    def unavailable(self) -> str:
        """Why the terminal can't be laid on the glass here, in the owner's words, or ""."""
        if self.environ.get(SETTING, "").strip() == "0":
            return f"Your terminal is turned off on this Hyprtown server ({SETTING}=0)."
        if not self.enabled():
            return f"The offline test server doesn't open your terminal ({SETTING}=1 lets it)."
        if not self.platform.startswith("linux"):
            return ("Your terminal can be laid on this glass only under Hyprland on Linux. Here, open Claude Code in "
                    "your own terminal.")
        if self.hypr.instance() is None:
            return ("Your terminal can be laid on this glass only under Hyprland, and the Hyprtown server can't reach it "
                    "(it was started outside the desktop session).")
        missing = [program for program in PROGRAMS if not self.which(program)]
        if missing:
            return f"Your terminal needs {', '.join(missing)}, which the Hyprtown server can't find on its PATH."
        if not SHELL_RC.exists():
            return "The Hyprtown server's checkout is missing terminal_shell.bash."
        return ""

    def snapshot(self) -> dict:
        why = self.unavailable()
        return {"type": "terminal", "available": not why, "why": why, "state": self.state, "reason": self.reason,
                "focused": self.focused and self.state == "shown", "sessions": self.sessions,
                "sessions_known": self.sessions_note == "", "sessions_note": self.sessions_note}

    # -- the world's requests --

    async def handle(self, ws, message: dict) -> dict:
        """A world's {"type": "terminal", "action": "show", "rect": [x, y, w, h], "window": [w, h]} or
        {"action": "hide"}. Returns the answer for that world (every world also hears the new state)."""
        action = message.get("action")
        if action == "show":
            return await self.show(ws, message.get("rect"), message.get("window"))
        if action == "hide":
            async with self._lock:
                await self._hide("asked")
            return self.snapshot()
        return {**self.snapshot(), "answer": "refused", "detail": f"unknown terminal action {action!r}"}

    async def show(self, ws, rect: object, window: object) -> dict:
        why = self.unavailable() or ("" if self.watching else
                                     "The Hyprtown server isn't hearing Hyprland yet; try again in a moment.")
        if why:
            return {**self.snapshot(), "answer": "refused", "detail": why}
        try:
            async with self._lock:
                clients = await self.hypr.clients()
                game = self._game_window(ws, clients)
                if game is None:
                    raise Refused("The Hyprtown server couldn't find the game's window (it looks for the window of the "
                                  "process connected to it).")
                box = placement(rect, window, game)
                where = geometry(game)
                workspace = workspace_selector(where)
                own = self._own(clients) or await self._open()
                await self._place(own, workspace, box)
                self.game = where
                self.box = (box[0] - int(where["at"][0]), box[1] - int(where["at"][1]), box[2], box[3])
                self.asker = ws
                self.focused = False
                self.state = "shown"
                self.reason = ""
                log.info("the terminal is over the glass at %d,%d, %dx%d (the game's window at %s, %s, workspace %s)",
                         *box, where["at"], where["size"], workspace)
        except Refused as refusal:
            answer = {**self.snapshot(), "answer": "refused", "reason": refusal.reason, "detail": str(refusal)}
            return answer
        except (OSError, ValueError) as error:
            log.warning("the terminal couldn't be shown: %s", error)
            return {**self.snapshot(), "answer": "refused", "detail": f"Your terminal couldn't be shown: {error}"}
        self._poke.set()
        await self.broadcast(self.snapshot())
        return {**self.snapshot(), "answer": "shown"}

    async def left(self, ws) -> None:
        """A world's connection closed: the terminal it showed goes (nothing watches the glass any more)."""
        if self.asker is ws and self.state == "shown":
            async with self._lock:
                await self._hide("left")

    # -- the window --

    def _game_window(self, ws, clients: list[dict]) -> dict | None:
        """The game's window: the one whose process holds this world's connection to the server (largest if several)."""
        try:
            server_port = int(ws.local_address[1])
        except (AttributeError, TypeError, ValueError, IndexError):
            return None
        pids = {int(client.get("pid", 0) or 0) for client in clients if client.get("mapped", True)}
        pid = connection_pid(server_port, getattr(ws, "remote_address", None), pids, self.proc)
        if not pid:
            return None
        own = [client for client in clients if int(client.get("pid", 0) or 0) == pid and client.get("mapped", True)
               and str(client.get("class", "")) != self.app_id]
        if not own:
            return None
        return max(own, key=lambda client: (client.get("size") or [0, 0])[0] * (client.get("size") or [0, 0])[1])

    def _own(self, clients: list[dict]) -> dict | None:
        """The terminal's window, if it's open (adopted after a restart of the server by its app id)."""
        mine = [client for client in clients if str(client.get("class", "")) == self.app_id
                and ADDRESS.fullmatch(str(client.get("address", "")))]
        if not mine:
            self.address = ""
            return None
        chosen = next((client for client in mine if client.get("address") == self.address), mine[0])
        if self.address != chosen["address"]:
            self.address = str(chosen["address"])
        return chosen

    async def _open(self) -> dict:
        """Opens the window (terminal_command(), EXEC_RULES) on its special workspace, waits for it to map and sets
        PROPS on it."""
        rules = {**EXEC_RULES, "workspace": f"{self.hidden_workspace} silent"}
        await self.hypr.exec(terminal_command(self.app_id, self.socket_name, self.repo), rules)
        waited = 0.0
        while waited < OPEN_SECONDS:
            await self.sleep(0.1)
            waited += 0.1
            own = self._own(await self.hypr.clients())
            if own is not None:
                for prop, value in PROPS.items():
                    await self.hypr.dispatch("hl.dsp.window.set_prop", self.address, {"prop": prop, "value": value})
                log.info("the Workshop's terminal opened (%s)", self.address)
                return own
        raise Refused("Your terminal didn't open (foot didn't show a window within %g s)." % OPEN_SECONDS)

    async def _place(self, own: dict, workspace: str, box: tuple[int, int, int, int]) -> None:
        """Onto the game's workspace (silently: the focus stays where it is), then to the pixel over the glass, above."""
        address = self.address
        workspace_now = (own.get("workspace") or {}) if isinstance(own.get("workspace"), dict) else {}
        if str(workspace_now.get("id")) != workspace and str(workspace_now.get("name")) != workspace:
            await self.hypr.dispatch("hl.dsp.window.move", address, {"workspace": workspace, "follow": False})
        await self.hypr.dispatch("hl.dsp.window.resize", address, {"x": box[2], "y": box[3]})
        await self.hypr.dispatch("hl.dsp.window.move", address, {"x": box[0], "y": box[1]})
        await self.hypr.dispatch("hl.dsp.window.alter_zorder", address, {"mode": "top"})

    async def _hide(self, reason: str) -> None:
        """Back to its special workspace, still running (call with the lock held)."""
        if self.state != "shown":
            return
        self.state = "hidden"
        self.reason = reason
        self.focused = False
        self.asker = None
        if self.address:
            try:
                await self.hypr.dispatch("hl.dsp.window.move", self.address,
                                         {"workspace": self.hidden_workspace, "follow": False})
            except (OSError, ValueError) as error:
                log.warning("the terminal couldn't be hidden: %s", error)
        await self.broadcast(self.snapshot())

    # -- what Hyprland says --

    async def event(self, line: str) -> None:
        """One of Hyprland's events (name>>data)."""
        name, _, data = line.partition(">>")
        if name == "activewindowv2":
            self.active = _hex(data.strip())
            async with self._lock:
                await self._focus_moved()
        elif name == "closewindow":
            closed = _hex(data.strip())
            async with self._lock:
                if self.address and closed == _hex(self.address):
                    self.address = ""
                    was = self.state
                    self.state = "hidden"
                    self.reason = "closed"
                    self.focused = False
                    self.asker = None
                    if was == "shown":
                        await self.broadcast(self.snapshot())
                elif self.game and closed == _hex(self.game.get("address", "")):
                    await self._hide("game")
            self._poke.set()
        elif name == "configreloaded":
            async with self._lock:
                await self._props_again()
        elif name in ("movewindowv2", "fullscreen", "changefloatingmode", "openwindow", "moveworkspacev2",
                      "monitorremoved", "monitoradded", "workspacev2", "activespecialv2"):
            self._poke.set()

    async def _focus_moved(self) -> None:
        """Focus went to the terminal (the owner clicked it), or away from it, or from the game to anything else: the
        last two hide it (§3: it hides as soon as focus leaves it)."""
        if self.state != "shown":
            return
        if self.address and self.active == _hex(self.address):
            if not self.focused:
                self.focused = True
                await self.broadcast(self.snapshot())
            return
        if self.focused or self.active != _hex(self.game.get("address", "")):
            await self._hide("focus")

    async def _props_again(self) -> None:
        if not self.address:
            return
        try:
            for prop, value in PROPS.items():
                await self.hypr.dispatch("hl.dsp.window.set_prop", self.address, {"prop": prop, "value": value})
        except (OSError, ValueError) as error:
            log.warning("the terminal's looks couldn't be set again after a reload: %s", error)

    async def check(self) -> None:
        """While shown: the game's window as it is now. Moved (same size, same full screen) re-places the terminal;
        resized, made full screen or gone hides it (the world frames the glass again and asks once more)."""
        async with self._lock:
            if self.state != "shown":
                return
            try:
                clients = await self.hypr.clients()
            except OSError as error:
                log.warning("Hyprland's windows couldn't be read: %s", error)
                return
            game = next((client for client in clients if client.get("address") == self.game.get("address")), None)
            own = self._own(clients)
            if own is None:
                self.state, self.reason, self.focused, self.asker = "hidden", "closed", False, None
                await self.broadcast(self.snapshot())
                return
            if game is None:
                await self._hide("game")
                return
            now = geometry(game)
            if now == self.game and self.box is not None and self._where(own) == self._target(now):
                return
            if now["size"] != self.game["size"] or now["fullscreen"] != self.game["fullscreen"] or self.box is None:
                await self._hide("moved")
                return
            try:
                await self._place(own, workspace_selector(now), self._target(now))
                self.game = now
            except (Refused, OSError, ValueError) as error:
                log.warning("the terminal couldn't follow the game's window: %s", error)
                await self._hide("moved")

    def _target(self, game: dict) -> tuple[int, int, int, int]:
        assert self.box is not None
        return (int(game["at"][0]) + self.box[0], int(game["at"][1]) + self.box[1], self.box[2], self.box[3])

    @staticmethod
    def _where(own: dict) -> tuple[int, ...]:
        return tuple(int(value) for value in [*(own.get("at") or [0, 0]), *(own.get("size") or [0, 0])])

    # -- the sessions --

    async def read_sessions(self) -> None:
        """`claude agents --json` (read-only: it lists the live sessions); every world hears when the list changes."""
        claude = self.which("claude")
        if not claude:
            sessions, note = [], "Claude Code isn't on the Hyprtown server's PATH."
        else:
            env = {key: self.environ[key] for key in ("PATH", "HOME", "LANG", "USER", "XDG_RUNTIME_DIR",
                                                       "XDG_CONFIG_HOME") if key in self.environ}
            code, out = await self.run([claude, "agents", "--json"], env, 15.0)
            try:
                if code != 0:
                    raise ValueError(out.strip()[:160] or f"it exited with {code}")
                sessions, note = sessions_from(out, self.environ.get("HOME", "")), ""
            except ValueError as error:
                sessions, note = self.sessions, f"Claude Code's sessions couldn't be read: {error}"
        if (sessions, note) != (self.sessions, self.sessions_note):
            self.sessions, self.sessions_note = sessions, note
            await self.broadcast(self.snapshot())

    # -- running --

    def start(self) -> None:
        """The watches: on Linux, Hyprland's events (from whenever Hyprland can be reached: the login item may start
        before the desktop) and the game's window; and the sessions while a world is connected. On the offline test
        server, only with AGORA_TERMINAL=1."""
        if not self.enabled():
            return
        loop = asyncio.get_running_loop()
        if self.platform.startswith("linux"):
            self._tasks.append(loop.create_task(self._watch_events()))
            self._tasks.append(loop.create_task(self._watch_geometry()))
        self._tasks.append(loop.create_task(self._watch_sessions()))

    async def stop(self) -> None:
        async with self._lock:
            await self._hide("stopped")
        for task in self._tasks:
            task.cancel()
        for task in self._tasks:
            with contextlib.suppress(asyncio.CancelledError, Exception):
                await task
        self._tasks.clear()

    async def _tidy(self) -> None:
        """A terminal left over the glass by a server that stopped without hiding it goes back to its workspace."""
        try:
            clients = await self.hypr.clients()
        except OSError:
            return
        own = self._own(clients)
        workspace = (own or {}).get("workspace") or {}
        if own is not None and str(workspace.get("name", "")) != self.hidden_workspace:
            with contextlib.suppress(OSError, ValueError):
                await self.hypr.dispatch("hl.dsp.window.move", self.address,
                                         {"workspace": self.hidden_workspace, "follow": False})

    async def _watch_events(self) -> None:
        """Hyprland's events for as long as its socket is open, looked for again every 2 s. While nothing hears them,
        the terminal is hidden and isn't shown (show() asks for `watching`): nothing would see focus leave it."""
        while True:
            if self.hypr.instance() is not None:
                await self._tidy()
                try:
                    async for line in self.hypr.events():
                        self.watching = True
                        try:
                            await self.event(line)
                        except Exception:
                            log.exception("a Hyprland event (%s) couldn't be handled", line[:80])
                except (OSError, asyncio.IncompleteReadError, ValueError) as error:
                    log.warning("Hyprland's event socket closed: %s", error)
                self.watching = False
                async with self._lock:
                    await self._hide("stopped")
            await asyncio.sleep(2.0)

    async def _watch_geometry(self) -> None:
        while True:
            with contextlib.suppress(asyncio.TimeoutError):
                await asyncio.wait_for(self._poke.wait(), GEOMETRY_EVERY)
            self._poke.clear()
            try:
                await self.check()
            except Exception:
                log.exception("the terminal's check of the game's window failed")

    async def _watch_sessions(self) -> None:
        while True:
            if self.worlds() > 0:
                try:
                    await self.read_sessions()
                except Exception:
                    log.exception("reading Claude Code's sessions failed")
            await asyncio.sleep(SESSIONS_EVERY)
