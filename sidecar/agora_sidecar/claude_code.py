"""Builder's engine: Claude Code in headless mode, on the owner's own Claude subscription (DECISIONS 136).

Builder can run a task two ways, the owner's choice in About → Builder:

    "claude_code"  the owner's own Claude Code (`claude -p`), signed in with their own account, runs in the task's
                   private worktree with file tools only. Its streamed steps become the run's events; when it stops,
                   the Agora server runs the sandboxed checks, commits and files the review, as for the API engine.
    "api"          the lead/helper loop in tasks.py on the Anthropic API key (the fallback; the behaviour before).

With no choice made, Builder uses Claude Code when the CLI is installed and signed in, else the API, and About says
which and why. What each layer guarantees (ARCHITECTURE "Builder's engine"):

- The CLI's own settings, which Claude Code enforces, not the Agora server: `--restricted` (no shell, no code-running
  tools, no WebFetch, file tools confined to the working directory, the user's and project's settings files not
  read), `--safe-mode` (no CLAUDE.md, hooks, plugins, MCP servers, skills or auto memory), `--strict-mcp-config`
  with no servers, `--tools` naming only the file tools and subagents, `--permission-mode dontAsk` with edits
  allowed only on the paths `workspace.WRITABLE` names (anything else is denied, nobody is asked), WebFetch,
  WebSearch, Bash and MCP tools disallowed, a turn cap and the working directory set to the private worktree.
- The Agora server's own gates, unchanged and the real ones: every changed path is re-checked against the allowlist
  before the checks, before the commit and on the committed range before the merge (workspace.py); the task's code
  runs only in the sandbox (checks.py, sandbox*.py); a merge needs the owner's approval of that exact commit.
- The CLI process itself, on Linux where bubblewrap works (`confined()`, sandbox_linux.claude_code_command,
  DECISIONS 137): writes only to the worktree and a config folder of its own, the rest of the home folder and every
  other program shut out, the network kept. Where bubblewrap can't run, Claude Code doesn't run: the task fails
  saying why and About offers the API (the owner's decision).
- Its config (DECISIONS 171): CLAUDE_CONFIG_DIR is a folder the Agora server makes empty for each run
  (`task_config`) and removes when it ends, holding only the owner's sign-in file, bound in; the owner's own
  ~/.claude and ~/.claude.json (settings, hooks, MCP servers, transcripts) aren't in the sandbox at all.

The Agora server never reads Claude Code's credentials (it binds the owner's sign-in file into the sandbox, never
opening it) and never passes the Anthropic API key (or any other secret in its environment) to the CLI: the child
gets a short allowlist of variables, and Claude Code signs in with the owner's own login. Usage is shared with the
owner's own Claude Code, so a run has a turn cap and a time cap and the day has a run budget; when the subscription's
limit is hit the run says so and About offers the API instead.

    AGORA_HOME/builder.json        {"engine": "claude_code"|"api"|"", "caps": {...}, "limit": {...}}
    AGORA_HOME/builder_runs.json   {"2026-10-08": {"total": 3, "builder": 2, "lab": 1}, ...}   Claude Code runs
                                   started per local day, in all and per agent (an older day's plain number: the total)
    AGORA_HOME/claude-task-home/<run id>/   a run's own Claude Code config while it runs (removed when it ends)
    runs/<id>/claude_code.jsonl    every line the CLI streamed, for audit (beside the API engine's lead.jsonl)
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from datetime import date, datetime, timezone
from pathlib import Path
from typing import TYPE_CHECKING

from . import concurrency
from . import workspace as ws_module
from .eyes import COULDNT, SEEN_LINE, VIEWS_UNSWITCHED, seen_verdict
from .runs import speed
from .spend import USAGE_KEYS, cost
from .store import agora_home, write_json

if TYPE_CHECKING:
    from .tasks import TaskRun

ENGINES = ("claude_code", "api")
SETTINGS = "builder.json"
LEDGER = "builder_runs.json"
# Per run: turns of the main session (subagents' own steps aren't counted by the CLI either) and minutes of wall time,
# set in About. Per day (DECISIONS 216): each agent's runs have one number, where its other limits live: a project desk
# agent's in its registry entry (limits.runs_per_day), everyone else's in the charter as the Permissions page sets it
# (tasks_per_day; budgets.limits reads both). All agents together may start the sum of those numbers, so one agent's
# runs can never use up another's; an agent with no limit leaves the total unlimited (the plan's own limit still holds).
# About's old per-day caps (daily_runs, builder_runs, lab_runs in builder.json) are no longer read.
DEFAULT_CAPS = {"max_turns": 80, "max_minutes": 45}
CAP_RANGES = {"max_turns": (5, 400), "max_minutes": (5, 240)}
# The seed agents whose tasks run on Claude Code; every project desk's agent does too (projects.agents()).
CLAUDE_CODE_AGENTS = ("builder", "lab")
WHO = {"builder": "the Mason", "lab": "the Analyst"}  # in a refusal; a desk's agent goes by its own name
# Security fix D (DECISIONS 168): every engine that starts a Claude Code run takes it with claim(), which checks the caps
# above (the agent's and all agents' together) and counts the run in one step under this lock, as its approval is
# decided, so two approvals decided together can't both take the last run of the day.
_LEDGER_LOCK = threading.Lock()
KEEP_DAYS = 60
PROBE_SECONDS = 15.0
STATUS_TTL = 600.0
STREAM_LIMIT = 32 * 1024 * 1024  # one streamed line can carry a whole file a tool read
MAX_QUESTIONS = 3
# Turns with a QUESTION: line a run is sent back with, unasked (it can't ask, or has asked its MAX_QUESTIONS), before
# such a turn is taken as its summary after all, with the question named (DECISIONS 217).
MAX_UNASKED = 2
MAX_UNDO = 2
MAX_LOOKS = 8  # pictures of its private copy a run may ask for (LOOK: lines, DECISIONS 187)
# Done means seen (DECISIONS 260): with less than this left of a run's minutes, an unseen summary isn't sent back to look
# (a bake and a render, then its summary again, could run past the cap and lose a finished change), only to say so;
# with less than SEEN_NO_TURN, not at all (the outcome says "couldn't" from the record either way).
SEEN_LOOK_MINUTES = 6.0
SEEN_NO_TURN_MINUTES = 2.0
MAX_VIEWS_LOOK = 4
CONFINE = True  # the CLI runs only inside bubblewrap; tests alone turn this off, for their stand-in script
STOP_GRACE = 5.0  # seconds the CLI gets to exit once its input closes, and again after SIGTERM
# What the CLI's environment may hold: where its home, config and locale are, and nothing else. No API key, no token.
PASS_ENV = ("HOME", "USER", "LOGNAME", "PATH", "SHELL", "LANG", "LANGUAGE", "LC_ALL", "LC_CTYPE", "TERM", "TMPDIR",
            "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_RUNTIME_DIR",
            "CLAUDE_CONFIG_DIR")
SUBAGENT_TOOLS = ("Agent", "Task")
READ_TOOLS = ("Read", "Glob", "Grep", "LS")
EDIT_TOOLS = ("Edit", "Write", "MultiEdit", "NotebookEdit")
LIMIT_WORDS = re.compile(r"usage limit|hit your limit|limit reached|limit will reset|out of (?:extra )?usage", re.I)
LOGIN_WORDS = re.compile(r"not logged in|please run /login|invalid api key|authentication[_ ]error|"
                         r"oauth token (?:has )?expired|unauthori[sz]ed", re.I)


class EngineFailed(Exception):
    """A Claude Code run that could not go on, with the plain words the run's detail shows."""


# ---- settings, the CLI's state and the daily budget ------------------------------------------------------

def _read(name: str) -> dict:
    try:
        data = json.loads((agora_home() / name).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _valid_cap(name: str, value: object) -> bool:
    low, high = CAP_RANGES[name]
    return isinstance(value, int) and not isinstance(value, bool) and low <= value <= high


def caps() -> dict[str, int]:
    stored = _read(SETTINGS).get("caps")
    stored = stored if isinstance(stored, dict) else {}
    return {name: stored[name] if _valid_cap(name, stored.get(name)) else default
            for name, default in DEFAULT_CAPS.items()}


def runs_cap(agent_id: str) -> int | None:
    """An agent's Claude Code runs a day: its one number (budgets.limits: a desk's entry, else the charter and the
    Permissions page). None is no limit."""
    from . import budgets
    most = budgets.limits(agent_id).get("tasks_per_day") if agent_id else None
    return most if isinstance(most, int) and not isinstance(most, bool) else None


def claude_code_agents() -> list[str]:
    """The agents whose tasks run on Claude Code that the charter knows: the Mason, the Analyst, each desk's agent."""
    from . import budgets
    from .projects import agents
    return [a for a in dict.fromkeys([*CLAUDE_CODE_AGENTS, *agents()]) if budgets.known(a)]


def pool_cap() -> int | None:
    """All agents' Claude Code runs a day together: the sum of each one's own number, so no agent can use up another's
    share; None (no shared limit) once any of them has none, or before the charter has loaded any."""
    agents = claude_code_agents()
    if not agents:
        return None
    total = 0
    for agent_id in agents:
        most = runs_cap(agent_id)
        if most is None:
            return None
        total += most
    return total


def chosen() -> str:
    """The owner's choice, or "" for the default (Claude Code when it is ready, else the API)."""
    value = _read(SETTINGS).get("engine")
    return value if value in ENGINES else ""


def child_env(environ=None) -> dict[str, str]:
    """The CLI's environment: PASS_ENV only. Never the Anthropic API key (Claude Code would bill it instead of the
    owner's subscription), the Telegram token or anything else the server holds."""
    environ = os.environ if environ is None else environ
    env = {name: environ[name] for name in PASS_ENV if name in environ}
    env["DISABLE_AUTOUPDATER"] = "1"  # a task run never updates the owner's CLI underneath them
    return env


def cli_path(fake: bool) -> str | None:
    """AGORA_CLAUDE (tests point it at a stand-in), else `claude` on PATH. The offline test server looks nowhere else:
    it never runs the owner's real CLI."""
    configured = os.environ.get("AGORA_CLAUDE")
    if configured:
        return configured if os.access(configured, os.X_OK) else None
    return None if fake else shutil.which("claude")


def probe(path: str | None) -> dict:
    """Whether the CLI is there and signed in: `claude --version` and `claude auth status --json`. Only three facts of
    the status are kept (signed in, how, which plan); never the account's address, and never its credentials."""
    if not path:
        return {"state": "missing", "detail": "Claude Code isn't installed: there is no `claude` program on this "
                                              "computer's PATH."}
    env = child_env()
    try:
        version = subprocess.run([path, "--version"], capture_output=True, text=True, timeout=PROBE_SECONDS,
                                 env=env, stdin=subprocess.DEVNULL).stdout.strip().split(" ")[0]
        auth = subprocess.run([path, "auth", "status", "--json"], capture_output=True, text=True,
                              timeout=PROBE_SECONDS, env=env, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired) as error:
        return {"state": "error", "detail": f"Claude Code didn't answer ({type(error).__name__})."}
    try:
        status = json.loads(auth.stdout or "{}")
    except ValueError:
        status = {}
    status = status if isinstance(status, dict) else {}
    method = str(status.get("authMethod") or "")
    plan = str(status.get("subscriptionType") or "")
    out = {"version": version[:20], "method": method[:20], "plan": plan[:20]}
    if not status.get("loggedIn"):
        return {**out, "state": "signed_out", "detail": "Claude Code is installed but not signed in. Sign in with "
                                                         "`claude auth login` in a terminal."}
    if method in ("api_key", "api_key_helper"):
        return {**out, "state": "ready", "detail": "Claude Code is signed in with an API key, not a subscription, "
                                                    "so its runs are billed to that key."}
    plan_words = f" ({plan.capitalize()} plan)" if plan else ""
    return {**out, "state": "ready", "detail": f"Claude Code {version} is signed in with your Claude "
                                                f"subscription{plan_words}."}


class Engine:
    """Builder's engine setting, the CLI's state as last probed, and today's Claude Code runs."""

    def __init__(self, fake: bool):
        self.fake = fake
        self.status: dict = {"state": "checking", "detail": "Checking for Claude Code…"}
        self.checked = 0.0

    # The CLI is probed off the event loop (it takes a second); callers use refresh() in a thread.
    def refresh(self, force: bool = False) -> dict:
        if force or time.monotonic() - self.checked > STATUS_TTL or self.status.get("state") == "checking":
            self.status = probe(cli_path(self.fake))
            problem = confinement_problem() if self.status.get("state") == "ready" else ""
            if problem:  # signed in, but it could only run unconfined: it doesn't run at all (DECISIONS 137)
                self.status = {**self.status, "state": "unconfinable", "detail": refused_text(problem)}
            self.checked = time.monotonic()
        return self.status

    def path(self) -> str | None:
        return cli_path(self.fake)

    def pick(self) -> str:
        """The engine a task starting now runs on."""
        return chosen() or ("claude_code" if self.status.get("state") == "ready" else "api")

    def set(self, message: dict) -> None:
        """From About: {"engine"?: "claude_code"|"api"|"auto", "caps"?: {...}}. Anything else changes nothing."""
        settings = _read(SETTINGS)
        engine = message.get("engine")
        if engine in ENGINES:
            settings["engine"] = engine
        elif engine == "auto":
            settings.pop("engine", None)
        changes = message.get("caps")
        current = caps()
        if isinstance(changes, dict):
            for name, value in changes.items():
                if name in current and _valid_cap(name, value):
                    current[name] = value
        settings["caps"] = current
        write_json(agora_home() / SETTINGS, settings)

    # ---- the day's budget and the subscription's limit -----------------------------------------------------

    @staticmethod
    def day_counts(day: str | None = None) -> dict[str, int]:
        """{"total": n, <agent id>: n, ...} for a local day; an older ledger's plain number is the day's total."""
        entry = _read(LEDGER).get(day or date.today().isoformat())
        if isinstance(entry, int) and not isinstance(entry, bool):
            return {"total": max(entry, 0)}
        if not isinstance(entry, dict):
            return {"total": 0}
        counts = {key: value for key, value in entry.items()
                  if isinstance(value, int) and not isinstance(value, bool) and value >= 0}
        counts.setdefault("total", 0)
        return counts

    @classmethod
    def runs_today(cls, day: str | None = None, agent_id: str = "") -> int:
        """Claude Code runs started on a local day (today by default): by all agents, or by `agent_id`."""
        return cls.day_counts(day).get(agent_id or "total", 0)

    def blocked(self, agent_id: str = "builder") -> dict:
        """{} when a Claude Code run may start now for this agent; else {"kind": "limit" (the plan's) | "day" (a day's
        cap), "why": a few words for a job's line, "detail": the plain sentence, "until": when it lifts (epoch s)}."""
        limit = self.limit()
        resets = limit.get("resets_at") if limit else None
        if isinstance(resets, (int, float)) and not isinstance(resets, bool) and resets > time.time():
            at = datetime.fromtimestamp(resets).strftime("%H:%M")
            return {"kind": "limit", "until": float(resets), "why": f"plan limit until {at}",
                    "detail": f"Your Claude subscription's usage limit is reached until {at} (your own Claude Code "
                              "shares it), so this waits until then."}
        from . import budgets
        tomorrow = datetime.combine(date.today(), datetime.min.time()).timestamp() + 86400
        cap = runs_cap(agent_id)
        if cap is not None:
            used = self.runs_today(agent_id=agent_id)
            if used >= cap:
                who = WHO.get(agent_id) or budgets.name_of(agent_id)
                return {"kind": "day", "until": tomorrow,
                        "why": f"{used} of {cap} of {who}'s Claude Code runs used today; raise it in "
                               f"{budgets.where(agent_id)}",
                        "detail": f"{who[0].upper()}{who[1:]} has used today's {cap} Claude Code "
                                  f"run{'s' if cap != 1 else ''}. Raise it in {budgets.where(agent_id)} (the one "
                                  "place it's set), or it goes on tomorrow."}
        cap = pool_cap()
        used = self.runs_today()
        if cap is not None and used >= cap:
            return {"kind": "day", "until": tomorrow, "why": f"{used} of {cap} Claude Code runs used today",
                    "detail": f"Today's {cap} Claude Code run{'s' if cap != 1 else ''} (all agents together: the sum "
                              "of each agent's own runs a day) are used. Raise one agent's runs a day where it's set "
                              "(the Permissions page, or a desk's entry in ~/.agent-agora/projects.json), or it goes "
                              "on tomorrow."}
        return {}

    def may_start(self, agent_id: str = "builder") -> str:
        """"" if a Claude Code run may start now for this agent, else why not, in plain words."""
        return self.blocked(agent_id).get("detail", "")

    def claim(self, agent_id: str = "builder") -> str:
        """Count one Claude Code run for this agent now if every cap allows it; else why not (nothing is counted)."""
        with _LEDGER_LOCK:
            refused = self.may_start(agent_id)
            if not refused:
                self._count(agent_id)
            return refused

    def count_run(self, agent_id: str = "builder") -> None:
        with _LEDGER_LOCK:
            self._count(agent_id)

    def _count(self, agent_id: str) -> None:
        ledger = _read(LEDGER)
        key = date.today().isoformat()
        counts = self.day_counts(key)
        counts["total"] = counts.get("total", 0) + 1
        if agent_id:
            counts[agent_id] = counts.get(agent_id, 0) + 1
        ledger[key] = counts
        for old in sorted(ledger)[:-KEEP_DAYS]:
            del ledger[old]
        write_json(agora_home() / LEDGER, ledger)

    @staticmethod
    def limit() -> dict:
        """The subscription limit a run last hit, until it resets (or a later run gets through)."""
        stored = _read(SETTINGS).get("limit")
        if not isinstance(stored, dict) or not stored.get("at"):
            return {}
        resets = stored.get("resets_at")
        if isinstance(resets, (int, float)) and resets < time.time():
            return {}
        return stored

    @staticmethod
    def record_limit(detail: str, resets_at: float | None) -> None:
        settings = _read(SETTINGS)
        settings["limit"] = {"at": datetime.now(timezone.utc).isoformat(timespec="seconds"), "detail": detail[:300],
                             **({"resets_at": resets_at} if resets_at else {})}
        write_json(agora_home() / SETTINGS, settings)

    @staticmethod
    def clear_limit() -> None:
        settings = _read(SETTINGS)
        if settings.pop("limit", None) is not None:
            write_json(agora_home() / SETTINGS, settings)

    def snapshot(self) -> dict:
        """The world's "builder" message: which engine a task would run on now and why, the caps and today's runs."""
        engine = self.pick()
        status = dict(self.status)
        if engine == "claude_code":
            note = (status.get("detail", "") if status.get("state") == "ready" else
                    f"You chose Claude Code, but it isn't ready: {status.get('detail', '')} Tasks fail until it is, "
                    "or switch to the API.")
        elif chosen() == "api":
            note = "The Mason uses the API: your Anthropic API key, billed per task within the budget you approve."
        else:
            note = (f"The Mason uses the API because Claude Code isn't ready. {status.get('detail', '')}"
                    if status.get("state") != "checking" else "Checking for Claude Code…")
        # The day's runs as they're enforced (blocked()), shown here, set elsewhere: -1 is no limit.
        def shown(most: int | None) -> int:
            return -1 if most is None else most
        day = {"builder_runs": shown(runs_cap("builder")), "lab_runs": shown(runs_cap("lab")),
               "daily_runs": shown(pool_cap())}
        return {"type": "builder", "engine": engine, "chosen": chosen(), "cli": status, "note": note.strip(),
                "caps": {**caps(), **day}, "date": date.today().isoformat(), "runs_today": self.runs_today(),
                "runs_by_agent": {agent: self.runs_today(agent_id=agent) for agent in claude_code_agents()},
                "limit": self.limit()}


# ---- the engine in plain words (the task card, the phone, Genesis' notes) -----------------------------------
# A task on Claude Code is not billed per token: it uses the owner's plan, so what is said about it is the real limits,
# not a dollar cap. These read the "builder" snapshot above; the world's records.gd says the same in the same words.

def account_words(snapshot: dict) -> str:
    """"your Claude Code subscription (Claude Max)"; signed in with an API key it says that instead."""
    cli = snapshot.get("cli") if isinstance(snapshot.get("cli"), dict) else {}
    if str(cli.get("method", "")).startswith("api_key"):
        return "your Claude Code (signed in with an API key)"
    plan = str(cli.get("plan") or "").strip()
    return f"your Claude Code subscription (Claude {plan.capitalize()})" if plan else "your Claude Code subscription"


def limits_words(snapshot: dict) -> str:
    """"Up to 80 turns · 45 min · task 2 of 12 today" for Builder's task about to start (its day's tasks used: it
    waits): Builder's own cap when the snapshot has one, else the day's cap for all agents."""
    limits = snapshot.get("caps") if isinstance(snapshot.get("caps"), dict) else caps()
    own = snapshot.get("runs_by_agent") if isinstance(snapshot.get("runs_by_agent"), dict) else {}
    if "builder_runs" in limits:
        daily, number = int(limits.get("builder_runs", 0)), int(own.get("builder", 0)) + 1
    else:
        daily, number = int(limits.get("daily_runs", 0)), int(snapshot.get("runs_today", 0)) + 1
    today = (f"task {number} today" if daily < 0 else f"task {number} of {daily} today" if number <= daily
             else f"today's {daily} tasks are used, so this waits")
    return f"Up to {limits.get('max_turns', 0)} turns · {limits.get('max_minutes', 0)} min · {today}"


# ---- the work order ------------------------------------------------------------------------------------------

# When a task may change a test (DECISIONS 163), in both engines' rules (tasks.py's too).
TESTS_RULE = ("Change what an existing test checks only when the owner's request changes the behaviour it pins down "
              "(they asked for what the test forbids), and then say in your summary which test, what it checked and "
              "why it changed. A change that edits or deletes an existing assertion always waits for the owner's "
              "review, whatever your level, with what the test used to check and now checks; adding new tests doesn't. "
              "Never loosen a test to make a check pass. The checks run every test you add or change (tests/*_test.gd) "
              "and the few that cover the files you touch (e.g. lab_test for the Lab, nordic_buildings_test and "
              "mason_buildings_test for scripts/nordic/layout.gd), headless in the sandbox; a check that fails the same "
              "way on the code before your change is reported as already failing on main and doesn't block it.")

# Done means seen (DECISIONS 260; 16 Oct: four jobs said "done and checked" of a room that never got dark, and the run
# admitted it "never saw it rendered"), in both engines' rules (tasks.py's too). eyes.seen_verdict reads the SEEN: line.
SEEN_RULE = ("When the owner's ask is about something they'll see (a light, a colour, a shape, darker or brighter), "
             "look at the change after your last edit, in the state they asked about (lights off, blinds down, at "
             "dusk: the view says it after a \"|\"), before your summary, and end the summary with a line \"SEEN: "
             "<the picture, as your look numbered it> - what it shows\". When no picture can show it, say so plainly: "
             "\"SEEN: couldn't - why\". Never say a change is done and checked against what they asked when you "
             "haven't seen it.")

# New buildings (DECISIONS 187), in both engines' rules (tasks.py's too).
BUILDINGS_RULE = ("New buildings: read tools/blender/mason/GUIDE.md first. You may write Blender scripts as "
                  "tools/blender/mason/<name>.py (lower-case, no subfolders) built from tools/blender/nordic_kit.py and "
                  "tools/blender/mason_parts.py, which you can read but not change; the server builds each changed "
                  "script in the sandbox into assets/nordic/mason/<model>.glb (you never write a .glb), before every "
                  "look and check. Place the building in scripts/nordic/layout.gd (BUILDINGS under the model's name, a "
                  "plot's used_by, MODEL_FLOORS, ROOM_FLOORS, MODEL_MARKERS, DOORWAYS), furnish it with "
                  "scripts/nordic/interiors/<name>.gd if it needs furniture, and keep at least one plot free for the "
                  "next agent Genesis drafts (add a plot with its path and PLOT_WAYS entry if yours takes the last). A "
                  "change to a building is timed at Ultra 2560x1440 and must keep 66 fps (the owner's 60 with a tenth "
                  "to spare).")


def rules_text(task: "TaskRun", caps_now: dict, can_ask: bool) -> str:
    """The system prompt's addition: the rules as the server enforces them, and how this run talks to the server."""
    writable = ", ".join(ws_module.WRITABLE)
    ask = ("- Where to stop and ask: if you need a decision only the owner can make (a preference, something only "
           "they know), end your turn with a message whose first line starts with \"QUESTION:\" and the question, "
           "then up to 3 short options, each on its own line starting with \"- \". Genesis answers or brings it to "
           f"the owner, and the answer comes back as the next message. At most {MAX_QUESTIONS} questions; otherwise "
           "decide and say what you assumed in your summary. A turn with a QUESTION: line anywhere in it is a "
           "question, never your summary: ask before you finish, not in the summary.\n" if can_ask else
           "- You can't ask anyone mid-task: decide, and say what you assumed in your summary (no QUESTION: line: a "
           "turn with one is sent back).\n")
    return f"""You are the engine of {task.contractor.name}, the {task.contractor.role} in Hyprtown: a spatial world \
on the owner's computer where contractors do real, approved work. The owner approved the task in the first message. \
You work in a private copy (a git worktree) of the owner's repository, on branch {task.ws.branch}. Nothing reaches the \
owner's world until they review your finished change and approve that exact commit.

Rules. The Hyprtown server checks them again before the checks, the commit and the merge; a change that breaks them is \
refused, so don't try to work around them:
- Change only .gd, .gdshader, .gdshaderinc, .md and .txt files under {writable}: all of the game's code, the player, \
its movement and the interface included, except {", ".join(sorted(ws_module.GAME_CODE_OFF_LIMITS))} (what shows or \
decides permissions and approvals, the connection to the Hyprtown server, what starts it or loads merged code, the \
owner's browser and microphone); and the world's Godot tests (tests/*.gd, except \
{", ".join(sorted(ws_module.TESTS_OFF_LIMITS))}). Everything else is read-only: the charter (data/charter.json), the \
Hyprtown server (sidecar/) and its tests, tools/run_tests.sh, project settings and scenes. If the task needs them, say so \
in your summary instead.
- {BUILDINGS_RULE}
- {TESTS_RULE}
- Code under {", ".join(ws_module.RUNS_IN_GAME)} runs in the owner's game: it may not run \
programs, reach the network, read or write files beyond the project's resources, read the environment, reach classes \
by name or make code from text (no OS.execute, HTTPRequest, FileAccess.open, DirAccess, ClassDB, \
Engine.get_singleton, GDScript.new, user://), nor make the owner's decisions through the game's connection to the \
server (approving, Undo, permissions, the phone, publishing, answering for them, an agent's caps or models).
- No links, nothing under .git. Don't commit, branch or open pull requests: the server commits for you.
- You have no shell and no network: you can't run Godot, git or the tests. When you end your turn, the Hyprtown server \
bakes the world, runs the smoke test (tests/nordic_test.gd) and walks the player between the landmarks \
(tools/walk_probe.gd) in a sandbox, and tells you if anything fails; then fix it and end your turn again.
- The project is a Godot 4.7 game in GDScript (Forward+). Match the surrounding style (tabs, typed GDScript, short \
comments that say why, no class_name: preload scripts by path). scripts/nordic/layout.gd is the world's plan; the walk \
probe's landmarks must stay reachable.
- Before you edit, write your plan in a few short lines, starting with "PLAN:"; the owner sees it in the world.
- For independent pieces of work you may run subagents with the Agent tool, in the foreground, up to \
{task.benches} at once, each on different files; the owner sees each one at a bench.
{ask}- To see your work, end your turn with a message whose last line starts with "LOOK:" and up to {MAX_VIEWS_LOOK} \
views separated by ";": a place as the owner names it, seen at eye level from a side and distance \
("place:lodge front stair from west 6m"; a building is seen whole with what's round it, a room by its name, \
"place:lodge office", a building's main room "from inside"; scripts/nordic/places.gd lists the places and what the \
owner calls them), a named view ("view:interior_home_office"; tools/nordic_views.gd) or a camera \
("-24.5,4.4,14.5 > -28.5,3.1,9.8 @60": where it stands > what it looks at; @ is the picture's height in degrees, and \
pictures are 16:9, so 60 is about 90 across). The world is pictured as it starts (lights on, blinds up, by day) unless \
a view ends with another state after a "|": "place:lodge office | lights off, blinds down", "view:interior_home_office \
| dusk" (things that switch: the office's lights and blinds; times of day: day, dusk; the pictures come back saying \
what each showed switched). Add "preview" for a Blender render of each building whose script you \
changed. The server \
builds your changed Blender scripts in the sandbox, bakes the Nordic world and photographs it; the pictures come back \
as the next message. At most {MAX_LOOKS} looks; look before you finish whenever the change is visible.
- {SEEN_RULE}
- When the work is done, end your turn with a short summary for the owner: what changed, why, and anything to \
look at. It becomes the commit message's body, so say what the change does; don't narrate the checks or whether it \
has been applied or merged (the server adds which checks passed, and the merge happens after you). End it with a line \
"VIEWS: …" of up to 4 views written as on a LOOK: line, framed on what you changed as the owner would want to see \
it: the first wide, the change in its setting (the whole room, or the building with what's round it), the others \
nearer on the change itself. They become the before-and-after pictures the owner sees, on the change's card and on \
their phone; without one, the views of your last look are used. A change that shows only when switched (a light off, \
blinds down) is pictured in that state: end its views with it ("place:lodge office | lights off"), and the before \
picture is taken in the same state.
- This runs on the owner's own Claude subscription, shared with their own use: at most {caps_now['max_turns']} turns \
and {caps_now['max_minutes']} minutes in all. Read only what you need and keep the change focused."""


def argv(path: str, task: "TaskRun", caps_now: dict, can_ask: bool) -> list[str]:
    """The CLI's command line. Edits are allowed only where workspace.WRITABLE allows them, by absolute path into this
    worktree; in dontAsk mode anything else that would need permission is denied without asking anyone."""
    root = str(task.ws.root).rstrip("/")
    edits = [f"Edit(/{root}/{folder}**/*{suffix})" for folder in ws_module.WRITABLE
             for suffix in sorted(ws_module.WRITABLE_SUFFIXES)] + [f"Edit(/{root}/{ws_module.TESTS}*.gd)",
                                                                  f"Edit(/{root}/{ws_module.BLENDER_SCRIPTS}*.py)"]
    # The tests and the game's code a task may not write, refused by name (a deny rule wins over the allow above;
    # DECISIONS 163, 169).
    denied = [f"Edit(/{root}/{path})" for path in sorted(ws_module.TESTS_OFF_LIMITS | ws_module.GAME_CODE_OFF_LIMITS)]
    return [path, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--restricted", "--safe-mode", "--strict-mcp-config", "--no-chrome", "--disable-slash-commands",
            "--no-session-persistence", "--permission-mode", "dontAsk", "--permission-prompts", "none",
            "--tools", "Read,Glob,Grep,Edit,Write,Agent",
            "--allowedTools", "Read", "Glob", "Grep", "Agent", *edits,
            "--disallowedTools", "Bash", "WebFetch", "WebSearch", "mcp__*", "Agent(isolation:worktree)", *denied,
            "--max-turns", str(caps_now["max_turns"]), *model_args(task),
            "--settings", json.dumps({"autoMemoryEnabled": False}),
            "--append-system-prompt", rules_text(task, caps_now, can_ask)]


def model_args(task) -> list[str]:
    """["--model", <alias>] for the model this task runs on (models.claude_code_model, chosen when it was filed: Sonnet
    for analysis and write-ups, Opus for substantial code or after a Sonnet run failed); [] leaves the CLI's own."""
    model = str(getattr(task, "cc_model", "") or "")
    return ["--model", model] if re.fullmatch(r"[a-z0-9][a-z0-9.\-\[\]]{1,60}", model) else []


def confinement_problem() -> str:
    """Why Claude Code can't be confined here, or "" when it can. Where it can't, it doesn't run (the owner's
    decision on DECISIONS 137): Builder says why and offers the API."""
    if not CONFINE:
        return ""
    if not sys.platform.startswith("linux"):
        return "the confinement uses bubblewrap, which is Linux only"
    from . import sandbox_linux
    return sandbox_linux.problem()


def refused_text(problem: str) -> str:
    return (f"Claude Code didn't run: the Mason runs it only inside bubblewrap, and that can't run here ({problem}). "
            "Switch the Mason to the API in About → Mason.")


TASK_CONFIG = "claude-task-home"


def task_config(name: str) -> Path:
    """A run's own Claude Code config folder (DECISIONS 171): AGORA_HOME/claude-task-home/<name>, made empty (anything
    an earlier run of that name left is removed first), private to the owner. Nothing of the owner's is copied in:
    sandbox_linux.claude_code_command binds the sign-in file into it."""
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,99}", name):
        raise ValueError(f"not a run's name: {name!r}")
    base = agora_home() / TASK_CONFIG
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder = base / name
    remove_task_config(folder)
    folder.mkdir(mode=0o700)
    return folder


def remove_task_config(folder: Path) -> None:
    """Remove a run's config folder once its CLI has gone. The sign-in was bound in only inside the sandbox, so here the
    file of that name is the empty one it was bound over."""
    if folder.is_symlink() or folder.is_file():
        folder.unlink()
    elif folder.exists():
        shutil.rmtree(folder, ignore_errors=True)


def confined(command: list[str], worktree: Path, env: dict, config: Path) -> tuple[list[str], dict]:
    """The CLI's command inside bubblewrap (sandbox_linux.claude_code_command: writes only to the worktree and `config`,
    the run's own config folder with the owner's sign-in bound in, the rest of the home folder hidden, no other
    programs), with bwrap's own empty environment. Never unconfined: where bubblewrap can't run, EngineFailed says why."""
    if not CONFINE:
        return command, env
    problem = confinement_problem()
    if problem:
        raise EngineFailed(refused_text(problem))
    from . import sandbox_linux
    return sandbox_linux.claude_code_command(command, worktree=worktree, env=env, config=config,
                                             sign_in=sandbox_linux.claude_sign_in()), {}


def first_message(task: "TaskRun") -> str:
    return task.kickoff(ending="Read what you need, write your PLAN:, make the change, then end your turn with your "
                               "summary for the owner.")


_QUESTION = re.compile(r"^[*_#>\s]*QUESTION\s*:[*_]*\s*", re.I)


def parse_question(text: str) -> tuple[str, list[str]] | None:
    """A turn that asks the owner something: (question, options) from its last line starting "QUESTION:" (bold or a
    heading too) anywhere in the turn, outside code, and the "- " options after it. Anywhere, not only first: a question
    after a summary of the work is still a question, never the run's summary (one was once committed as a summary and
    never reached the owner as a choice, DECISIONS 217)."""
    lines = [line.strip() for line in text.strip().splitlines()]
    at, fenced = None, False
    for index, line in enumerate(lines):
        if line.startswith("```"):
            fenced = not fenced
        elif not fenced and _QUESTION.match(line):
            at = index
    if at is None:
        return None
    question = [_QUESTION.sub("", lines[at], count=1).strip()]
    options = []
    for line in lines[at + 1:]:
        if line.startswith(("- ", "* ")):
            options.append(line[2:].strip()[:120])
        elif line and not options:
            question.append(line)
    words = " ".join(part for part in question if part)[:1000]
    return (words, [option for option in options if option][:3]) if words else None


def parse_look(text: str) -> dict | None:
    """A turn that ends asking to see its work: {"views": [...], "blender_preview": bool}
    from a line "LOOK: view:a, view:b [preview]" (the views checked later, by eyes.cameras), first or
    last in the turn: a turn that says why it looks ("…To tell which, I'm looking…\n\nLOOK: …") or writes its PLAN:
    first is still a look, never taken for the run's summary (a job once looped three times on such turns)."""
    lines = [line.strip() for line in text.strip().splitlines() if line.strip()]
    line = next((line for line in (lines[:1] + lines[-1:]) if line.upper().startswith("LOOK:")), None)
    if line is None:
        return None
    words = line[5:]
    preview = re.search(r"(?:^|[\s,])preview\b", words, re.I) is not None
    words = re.sub(r"(?:^|(?<=[\s,]))preview\b", "", words, flags=re.I)
    views = _views(words)
    views = views[:MAX_VIEWS_LOOK]
    return {"views": views, "blender_preview": preview}


def _views(words: str) -> list[str]:
    """The views on a LOOK: or VIEWS: line. Cameras ("0.5,1.7,11 > 0,1,-2") and states ("| lights off, blinds down")
    hold commas, so with either the views are split by ";" only."""
    return [view.strip() for view in re.split(r";" if ">" in words or "|" in words else r"[;,]", words) if view.strip()]


def split_views(text: str) -> tuple[str, list[str]]:
    """The summary, and the views named on a trailing "VIEWS:" line (validated later, by eyes.cameras), split as a
    LOOK: line's are: cameras hold commas, so with one the views are split by ";" only."""
    views: list[str] = []
    kept = []
    for line in text.strip().splitlines():
        if line.strip().upper().startswith("VIEWS:"):
            views = _views(line.split(":", 1)[1])[:4]
        else:
            kept.append(line)
    return "\n".join(kept).strip(), views


def text_of(content: object) -> str:
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(str(block.get("text", "")) for block in content
                         if isinstance(block, dict) and block.get("type") == "text").strip()
    return ""


API_HINT = "switch the Mason to the API in About → Mason"


def failure(result: dict | None, limit_info: dict, stderr: str, who: str = "Mason",
            hint: str = API_HINT, code: int | None = None) -> tuple[str, str]:
    """(kind, plain words) for a run the CLI ended with an error: "limit", "login", "turns", "exited" (no result at
    all: the CLI quit, `code` its exit status) or "error". `who` stopped; `hint` is what the owner can do instead
    (Builder's: its API engine)."""
    said = (text_of((result or {}).get("result")) or " ".join(str(e) for e in (result or {}).get("errors", []) or [])
            ).strip()
    text = said or stderr.strip()
    status = (result or {}).get("api_error_status")
    if limit_info.get("status") == "rejected" or status == 429 or LIMIT_WORDS.search(text):
        resets = limit_info.get("resetsAt")
        when = ""
        if isinstance(resets, (int, float)):
            when = f" It resets at {datetime.fromtimestamp(resets).strftime('%H:%M')}."
        return "limit", (f"Your Claude subscription's usage limit was reached, so {who} stopped.{when} Your own "
                         f"Claude Code shares that limit. To carry on now, {hint}.")
    if status in (401, 403) or LOGIN_WORDS.search(text):
        return "login", ("Claude Code isn't signed in (or its sign-in expired). Sign in with `claude auth login` in a "
                         f"terminal, or {hint}.")
    if (result or {}).get("subtype") == "error_max_turns":
        return "turns", f"{who} reached its cap of turns before finishing."
    words = " ".join(text.split())
    # The CLI's own message ends its error output: keep the end, never cut the reason off (it once was).
    shown = (words[:300] if said else ("…" + words[-300:] if len(words) > 300 else words)) or "no details"
    if result is None:
        status = f" (exit status {code})" if code is not None else ""
        return "exited", f"Claude Code exited{status} before finishing: {(shown if text else 'it printed no error').rstrip('.')}."
    return "error", f"Claude Code stopped with an error: {shown}"


def revert_outside(ws: ws_module.Workspace, may_change=ws_module.may_change) -> list[str]:
    """Put back what the change may not contain (a path outside the allowlist, a link, a nested repository) as the
    base commit has it, and return those paths. The CLI's own permission rules should have refused each of these
    writes; this keeps a slip out of the review. The server's checks before the commit and the merge stay the gate."""
    reverted = []
    for relative in ws.changes():
        clean = relative.rstrip("/")
        target = ws.root / clean
        if may_change(clean) and not target.is_symlink() and not (target / ".git").exists():
            continue
        if target.is_symlink() or target.is_file():
            target.unlink()
        elif target.is_dir():
            shutil.rmtree(target, ignore_errors=True)
        if ws._git("cat-file", "-e", f"{ws.base}:{clean}", check=False) == "":
            ws._git("checkout", ws.base, "--", clean, check=False)
        reverted.append(clean)
    return reverted


# ---- one run -------------------------------------------------------------------------------------------------

class ClaudeCodeLead:
    """Drives one task through the owner's Claude Code: the work order in, the stream mapped onto run events as it
    happens, and each time it stops, the server's own steps (an answer from Genesis, the sandboxed checks, the commit
    and the review) exactly as the API engine's finish takes them."""

    who = "Mason"  # who stops, in the words of a failure
    hint = API_HINT  # what the owner can do instead
    can_look = True  # LOOK: lines (the world's pictures); another project's tasks have no world to look at

    def __init__(self, task: "TaskRun", engine: Engine):
        self.task = task
        self.engine = engine
        self.caps = caps()
        self.proc: asyncio.subprocess.Process | None = None
        self.config: Path | None = None  # the run's own Claude Code config folder, while it runs (task_config)
        self.helpers: dict[str, dict] = {}  # Agent tool_use id -> {"id", "label", "bench", "open"}
        self.message_ids: set[str] = set()
        self.usage_by_message: dict[str, tuple[str, dict]] = {}
        self.reported_usd = 0.0
        self.model = ""
        self.limit_info: dict = {}
        self.planned = False
        self.questions = 0
        self.unasked = 0  # turns sent back because they asked what nobody could answer (MAX_UNASKED)
        self.looks = 0
        self.seen_asked = False  # sent back once to see its change, or to say it couldn't (unseen())
        self.deadline: float | None = None  # the loop's clock when the run's minutes end (_run)
        self.undo = 0
        self.denials: list[str] = []
        self.stderr_path = task.folder / "claude_code.stderr"
        self.last_text = ""  # Claude Code's latest words of its own, so a run that ends badly still says them

    # ---- the whole run ---------------------------------------------------------------------------------------

    async def run(self) -> tuple[str, str]:
        path = self.engine.path()
        if not path:
            raise EngineFailed("Claude Code isn't installed: there is no `claude` program on this computer's PATH. "
                               f"Install it, or {self.hint}.")
        status = await asyncio.to_thread(self.engine.refresh, True)
        if status.get("state") != "ready":
            raise EngineFailed(f"{status.get('detail', 'Claude Code is not ready.')} Or {self.hint}.")
        # At most a few Claude Code runs at once, across agents (concurrency.CLAUDE_CODE, DECISIONS 169): one past that
        # waits for a slot before its process starts, and its line says so; its time limit starts with the process.
        if concurrency.CLAUDE_CODE.full():
            await self.task.lead_state("reviewing", f"Waiting its turn: {concurrency.claude_code_at_once()} Claude "
                                                    "Code runs are going at once")
        async with concurrency.CLAUDE_CODE:
            try:
                return await self._run(path)
            finally:
                await self.stop()
                if self.config is not None:
                    await asyncio.to_thread(remove_task_config, self.config)

    async def _run(self, path: str) -> tuple[str, str]:
        task = self.task
        # The time cap counts Claude Code's working time from its start; the server's own steps (the checks, the
        # commit, a question waiting for its answer) are never cut off halfway.
        deadline = asyncio.get_running_loop().time() + self.caps["max_minutes"] * 60
        self.deadline = deadline
        can_ask = task.charter_refuses_asking() is False and task.runner.questions is not None
        self.config = await asyncio.to_thread(task_config, task.folder.name)
        command, env = confined(self.command_line(path, can_ask), Path(task.ws.root), child_env(), self.config)
        await task.lead_state("reviewing", "Starting Claude Code")
        await self.emit_usage()
        with self.stderr_path.open("wb") as stderr:
            self.proc = await asyncio.create_subprocess_exec(
                *command, cwd=str(task.ws.root), env=env,
                stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=stderr,
                start_new_session=True, limit=STREAM_LIMIT)
        message = first_message(task)
        while True:
            await self.send(message)
            try:
                left = deadline - asyncio.get_running_loop().time()
                result = await asyncio.wait_for(self.read_until_result(), timeout=max(left, 0.01))
            except asyncio.TimeoutError:
                raise EngineFailed(f"{self.who} ran out of its {self.caps['max_minutes']}-minute limit{self.doing()} "
                                   f"before finishing.{self.last_words()}") from None
            for denial in result.get("permission_denials") or [] if result else []:
                if isinstance(denial, dict):
                    self.denials.append(self.describe(str(denial.get("tool_name", "")),
                                                      denial.get("tool_input") if isinstance(
                                                          denial.get("tool_input"), dict) else {}))
            if result is None or result.get("is_error") or result.get("subtype", "success") != "success":
                code = await self.exit_status() if result is None else None
                kind, detail = failure(result, self.limit_info, self.stderr_tail(), self.who, self.hint, code)
                if kind == "limit":
                    self.engine.record_limit(detail, self.limit_info.get("resetsAt"))
                raise EngineFailed(detail + self.last_words())
            self.engine.clear_limit()
            await self.close_helpers()
            message = await self.after_turn(text_of(result.get("result")))
            if task.finished:
                return task.outcome

    async def after_turn(self, text: str) -> str:
        """Claude Code ended its turn with `text`. Returns what to tell it next, unless the task is now finished."""
        task = self.task
        question = parse_question(text)
        unasked = ""  # a question nobody could answer, named in the summary when the run insists on it
        if question:
            cannot = task.charter_refuses_asking() or task.runner.questions is None
            if not cannot and self.questions < MAX_QUESTIONS:
                self.questions += 1
                answer = await task.ask_genesis("claude_code", {"question": question[0],
                                                                "options": question[1] or None})
                content = answer.get("content")
                return "[Hyprtown] " + (text_of(content) if isinstance(content, list) else str(content or ""))
            # A turn that still asks is never the summary: back to the run, a few times, to decide (DECISIONS 217).
            self.unasked += 1
            if self.unasked <= MAX_UNASKED:
                why = ("You can't ask anyone mid-task" if cannot else
                       f"This task has asked its {MAX_QUESTIONS} questions")
                return (f"[Hyprtown] Not finished: {why}, so a turn with a QUESTION: line can't be your summary. Decide, "
                        "finish the work, and end your turn with your summary, saying what you assumed, without a "
                        "QUESTION: line.")
            unasked = question[0]
        look = parse_look(text) if self.can_look else None
        if look is not None:
            self.looks += 1
            if self.looks > MAX_LOOKS:
                return f"[Hyprtown] This run has had its {MAX_LOOKS} looks: finish the work and end with your summary."
            try:
                seen = await task.look("claude_code", look)
            except ws_module.PolicyError as error:
                return f"[Hyprtown] Couldn't look: {error}"
            content = seen.get("content")
            blocks = content if isinstance(content, list) else [{"type": "text", "text": str(content or "")}]
            return [{"type": "text", "text": "[Hyprtown] What you asked to see:"}, *blocks]
        reverted = await asyncio.to_thread(revert_outside, task.ws, self.may_change)
        problems = await asyncio.to_thread(task.ws.violations)
        if problems:
            self.undo += 1
            if self.undo > MAX_UNDO:
                task.finished = True
                task.outcome = ("failed", "The change still breaks the rules for code that runs in your game: "
                                + "; ".join(problems[:6]))
                return ""
            await task.lead_state("reviewing", "Asked to fix code the rules refuse")
            return ("[Hyprtown] Not finished: the server refuses these lines, because code that runs in the owner's "
                    "game may not make such calls: " + "; ".join(problems[:12]) + ". Change them, keep the rest, and "
                    "end your turn with your summary again.")
        if reverted:
            self.undo += 1
            if self.undo <= MAX_UNDO:
                await task.lead_state("reviewing", "Set aside changes tasks may not make")
                return ("[Hyprtown] Not finished: tasks may not change " + ", ".join(reverted[:12]) + ", so the server "
                        "put those back as they were. Check the rest of the change still works without them (say in "
                        "your summary if the task needs them), then end your turn with your summary again.")
        summary, views = split_views(text)
        nudge = await self.unseen(summary, views)
        if nudge:
            await task.lead_state("reviewing", "Asked to look at its change before saying it's done")
            return nudge
        if unasked:
            summary += (f"\n\n[Hyprtown] It still asks: “{unasked[:300]}” Nobody could answer that during the run, so the "
                        "change is as the run left it; reply with your answer to have it changed.")
        if self.denials:  # what Claude Code's own rules refused, so a refusal is never silent in the review
            shown = sorted(set(self.denials))
            summary += (f"\n\n(Claude Code's rules refused {len(self.denials)} step{'s' if len(self.denials) != 1 else ''}"
                        f": {'; '.join(shown[:5])}{' …' if len(shown) > 5 else ''}.)")
        result = await task.finish("claude_code", {"summary": summary or "(Claude Code left no summary.)",
                                                   **({"views": views} if views else {})})
        if task.finished:
            return ""
        content = result.get("content")
        return "[Hyprtown] " + (text_of(content) if isinstance(content, list) else str(content or ""))

    async def unseen(self, summary: str, views: list[str] | None = None) -> str:
        """Done means seen (DECISIONS 260): a summary of a change to the world for an ask about something visible, whose
        looks haven't seen the change as it ends (or not in the state asked about), whose VIEWS: would picture a switched
        ask unswitched, or that doesn't say what it saw, goes back once: to look, or to say plainly that no picture could
        show it; near the run's time cap only to say so, and at the very end not at all. "" to go on to the checks."""
        task = self.task
        if self.seen_asked or not self.can_look or task.ws is None:
            return ""
        left = (self.deadline - asyncio.get_running_loop().time()) / 60 if self.deadline is not None else float("inf")
        if left < SEEN_NO_TURN_MINUTES:
            return ""
        changes = await asyncio.to_thread(task.ws.changes)
        if not any(path.startswith(("scripts/", "shaders/")) or ws_module.mason_art(path)
                   or ws_module.blender_script(path) for path in changes):
            return ""
        verdict = seen_verdict(f"{task.title}\n{task.brief}", task.seen_looks, await asyncio.to_thread(task.work_print),
                               summary, views or list(task.last_views))
        said = SEEN_LINE.findall(summary)
        if not verdict or (said and (verdict["seen"] == "seen" or COULDNT.match(said[-1].strip()))):
            return ""
        self.seen_asked = True
        how = verdict["how"]
        if verdict["seen"] == "seen":
            why = "Your summary doesn't say what you saw"
        elif how.startswith("it never"):
            why = "You haven't looked at this change"
        elif how.startswith("it didn't"):
            why = "Your last look was before your last edit"
        elif how == VIEWS_UNSWITCHED:
            why = ("Your VIEWS: would picture it as the world starts, so the owner's before and after would both show "
                   "it unswitched: end a view with the state they asked about (\"place:lodge office | lights off\")")
        else:
            why = ("Your last look showed the world as it starts, but the ask is about it switched: a view can end "
                   "with \"| lights off, blinds down\" or \"| dusk\"")
        look = ("" if verdict["seen"] == "seen" or how == VIEWS_UNSWITCHED else
                f" LOOK at it now as they asked, in the state they asked about, then end your turn with your summary"
                if self.looks < MAX_LOOKS and left >= SEEN_LOOK_MINUTES else
                " There's no room left to look, so end your turn with your summary")
        return (f"[Hyprtown] Not finished: the owner asked about something they'll see, and your summary must say what "
                f"you saw. {why}.{look or ' End your turn with your summary'} again, with a line \"SEEN: <the "
                "picture, as your look numbered it> - what it shows\"; if no picture can show it, write \"SEEN: "
                "couldn't - why\" instead. " + ("Put the state on your VIEWS: line." if how == VIEWS_UNSWITCHED
                                                 else "Keep your VIEWS: line."))

    # ---- what differs for another project's tasks (lab_tasks.py overrides these) ---------------------------

    def command_line(self, path: str, can_ask: bool) -> list[str]:
        return argv(path, self.task, self.caps, can_ask)

    def may_change(self, relative: str) -> bool:
        return ws_module.may_change(relative)

    # ---- talking to the CLI ----------------------------------------------------------------------------------

    async def send(self, text: str | list) -> None:
        """A user message: text, or content blocks (a look's pictures, as base64 images)."""
        line = json.dumps({"type": "user", "message": {"role": "user", "content": text}}, ensure_ascii=False)
        logged = text if isinstance(text, str) else [block if block.get("type") != "image" else
                                                     {"type": "image", "source": "(picture saved in the run's looks folder)"}
                                                     for block in text]
        self.task.log("claude_code", {"sent": logged})
        assert self.proc and self.proc.stdin
        self.proc.stdin.write((line + "\n").encode("utf-8"))
        await self.proc.stdin.drain()

    async def read_until_result(self) -> dict | None:
        assert self.proc and self.proc.stdout
        while True:
            raw = await self.proc.stdout.readline()
            if not raw:
                return None
            try:
                event = json.loads(raw)
            except ValueError:
                continue
            if not isinstance(event, dict):
                continue
            self.task.log("claude_code", event)
            if event.get("type") == "result":
                self.reported_usd = max(self.reported_usd, float(event.get("total_cost_usd") or 0.0))
                await self.emit_usage()
                return event
            await self.map(event)

    async def stop(self) -> None:
        """Close the CLI's input and let it go; a CLI that won't is stopped, with everything it started."""
        proc = self.proc
        if proc is None or proc.returncode is not None:
            return
        try:
            if proc.stdin and not proc.stdin.is_closing():
                proc.stdin.close()
            await asyncio.wait_for(proc.wait(), timeout=STOP_GRACE)
            return
        except (asyncio.TimeoutError, OSError, BrokenPipeError):
            pass
        for sig in (signal.SIGTERM, signal.SIGKILL):
            try:
                os.killpg(proc.pid, sig)
            except (ProcessLookupError, PermissionError):
                return
            try:
                await asyncio.wait_for(proc.wait(), timeout=STOP_GRACE)
                return
            except asyncio.TimeoutError:
                continue

    def stderr_tail(self) -> str:
        try:
            return self.stderr_path.read_text(encoding="utf-8", errors="replace")[-1200:]
        except OSError:
            return ""

    async def exit_status(self) -> int | None:
        """The CLI's exit status once its output has ended, if it has quit within a few seconds."""
        if self.proc is None:
            return None
        try:
            return await asyncio.wait_for(self.proc.wait(), timeout=5.0)
        except (asyncio.TimeoutError, OSError):
            return None

    def doing(self) -> str:
        """ " while reading x.gd": what the lead was last seen doing, for a cap that stopped it."""
        state = " ".join(self.task.last_state.split())
        return f" while {state[0].lower()}{state[1:]}" if state else ""

    def last_words(self) -> str:
        """Claude Code's own latest words, quoted, so a run that ends badly never loses them."""
        words = " ".join(self.last_text.split())
        if not words:
            return ""
        return f" Its last words: “{words[:800]}{'…' if len(words) > 800 else ''}”"

    # ---- the stream as run events ----------------------------------------------------------------------------

    async def map(self, event: dict) -> None:
        kind = event.get("type")
        if kind == "system" and event.get("subtype") == "init":
            self.model = str(event.get("model") or "")[:60]
            await self.task.lead_state("reviewing", "Reading the work order")
        elif kind == "rate_limit_event":
            info = event.get("rate_limit_info")
            self.limit_info = info if isinstance(info, dict) else {}
        elif kind == "assistant":
            await self.assistant(event)
        elif kind == "user":
            await self.tool_results(event)

    async def assistant(self, event: dict) -> None:
        message = event.get("message") if isinstance(event.get("message"), dict) else {}
        parent = event.get("parent_tool_use_id")
        message_id = str(message.get("id") or "")
        if message_id and isinstance(message.get("usage"), dict):
            self.usage_by_message[message_id] = (str(message.get("model") or self.model), message["usage"])
        if parent is None and message_id and message_id not in self.message_ids:
            self.message_ids.add(message_id)
            await self.emit_usage()
            if len(self.message_ids) > self.caps["max_turns"]:
                raise EngineFailed(f"{self.who} reached its cap of {self.caps['max_turns']} turns{self.doing()} before "
                                   f"finishing.{self.last_words()}")
        for block in message.get("content") or []:
            if not isinstance(block, dict):
                continue
            if block.get("type") == "text" and parent is None and str(block.get("text", "")).strip():
                self.last_text = str(block.get("text", "")).strip()
            if block.get("type") == "text" and parent is None and not self.planned:
                text = str(block.get("text", "")).strip()
                if text.upper().startswith("PLAN:"):
                    self.planned = True
                    await self.task.artifact("", "plan", "Plan", text[5:].strip()[:3000])
            elif block.get("type") == "tool_use":
                await self.tool_use(block, parent)

    async def tool_use(self, block: dict, parent: object) -> None:
        name = str(block.get("name") or "")
        args = block.get("input") if isinstance(block.get("input"), dict) else {}
        helper = self.helpers.get(str(parent)) if parent else None
        if name in SUBAGENT_TOOLS and parent is None:
            await self.spawn(str(block.get("id") or ""), args)
            return
        words = self.describe(name, args)
        if helper is not None:
            await self.task.helper_state(helper["id"], "working", words)
        elif name in EDIT_TOOLS:
            await self.task.lead_state("working", words)
        else:
            await self.task.lead_state("reviewing", words)

    async def tool_results(self, event: dict) -> None:
        if event.get("parent_tool_use_id") is not None:
            return
        message = event.get("message") if isinstance(event.get("message"), dict) else {}
        content = message.get("content")
        for block in content if isinstance(content, list) else []:
            if isinstance(block, dict) and block.get("type") == "tool_result":
                helper = self.helpers.get(str(block.get("tool_use_id") or ""))
                if helper is not None and helper["open"] and not helper["background"]:
                    await self.finish_helper(helper, text_of(block.get("content")) or str(block.get("content", "")),
                                             bool(block.get("is_error")))

    def describe(self, name: str, args: dict) -> str:
        path = self.relative(args.get("file_path") or args.get("notebook_path") or args.get("path") or "")
        pattern = " ".join(str(args.get("pattern", "")).split())[:40]
        return {"Read": f"Reading {path or 'a file'}", "Edit": f"Editing {path}", "MultiEdit": f"Editing {path}",
                "Write": f"Writing {path}", "NotebookEdit": f"Editing {path}", "Glob": f"Looking for {pattern}",
                "Grep": f"Searching for '{pattern}'", "LS": f"Looking through {path or 'the repository'}"}.get(
            name, f"Using {name[:30]}")

    def relative(self, value: object) -> str:
        text = str(value or "")
        if not text:
            return ""
        try:
            return str(Path(text).resolve().relative_to(self.task.ws.real_root))
        except (ValueError, OSError):
            return text if not text.startswith("/") else "a file outside the private copy"

    async def spawn(self, use_id: str, args: dict) -> None:
        from .tasks import helper_name
        task = self.task
        task.helper_count += 1
        index = task.helper_count
        label = helper_name(args.get("description") or args.get("subagent_type"), index)
        bench = task.free_benches.pop(0) if task.free_benches else (index - 1) % task.benches
        helper = {"id": f"h{index}", "label": label, "bench": bench, "open": True,
                  "background": bool(args.get("run_in_background"))}
        self.helpers[use_id] = helper
        await task.lead_state("delegating", f"Briefing {label}")
        await task.emit({"type": "helper.spawned", "helper_id": helper["id"],
                         "role": re.sub(r"[^a-z]+", "-", label.lower()), "label": label, "bench": bench,
                         "detail": f"Walking to bench {bench + 1}"})
        await task.helper_state(helper["id"], "thinking", "Reading its brief")
        await task.lead_state("overseeing", "Waiting for helpers")

    async def finish_helper(self, helper: dict, report: str, failed: bool) -> None:
        task = self.task
        helper["open"] = False
        if helper["bench"] not in task.free_benches and helper["bench"] < task.benches:
            task.free_benches.append(helper["bench"])
            task.free_benches.sort()
        await task.helper_state(helper["id"], "failed" if failed else "done", "Stopped" if failed else "Report ready")
        await task.artifact(helper["id"], "report", f"{helper['label']}'s report", report.strip()[:6000] or "(no report)")
        await task.helper_state(helper["id"], "returning", f"Bringing the report to {task.contractor.name}")
        asyncio.get_running_loop().call_later(16.0 / (speed() if task.runner.fake else 1.0), lambda: asyncio.ensure_future(
            task.runner.runs._leave(task.run, helper["id"])))
        if not any(other["open"] for other in self.helpers.values()):
            await task.lead_state("reviewing", "Reviewing the helpers' work")

    async def close_helpers(self) -> None:
        """At the end of a turn every subagent has reported, background ones included."""
        for helper in self.helpers.values():
            if helper["open"]:
                await self.finish_helper(helper, f"Its report went to {self.task.contractor.name}'s session.", False)

    # ---- usage ---------------------------------------------------------------------------------------------------

    def estimate(self) -> float:
        own = sum(cost(model, usage) for model, usage in self.usage_by_message.values())
        return round(max(own, self.reported_usd), 4)

    async def emit_usage(self) -> None:
        tokens = {key: sum(int(usage.get(key) or 0) for _, usage in self.usage_by_message.values())
                  for key in USAGE_KEYS}
        await self.task.emit({"type": "run.usage", "usage": {
            "engine": "claude_code", "spent_usd": 0.0, "limit_usd": self.task.budget.limit,
            "estimate_usd": self.estimate(), "calls": len(self.message_ids), "turns": len(self.message_ids),
            "turn_cap": self.caps["max_turns"], "minutes_cap": self.caps["max_minutes"],
            "tokens": sum(tokens.values()), "output_tokens": tokens["output_tokens"], "model": self.model}})
