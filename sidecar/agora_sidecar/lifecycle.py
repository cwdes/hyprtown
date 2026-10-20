"""The Agora server's own life: how it was started, what code it runs, where it logs, and restarting when idle.

- Started by the login item (launchd or systemd sets AGORA_STARTED_BY=login-item), by the world
  (AGORA_STARTED_BY=world) or by hand in a terminal. launchd or systemd brings a login item back after it exits to
  restart; the world starts one it started again.
- Its log is AGORA_HOME/logs/server.log however it was started: launchd, systemd and the world send its output
  there, and a server started in a terminal writes it there too. It is set aside as server.log.1 at a start once it passes 5 MB.
  Every line goes through credentials.redact().
- Its code: the commit it started on, and whether the files it runs from (the sidecar's code and lock file, the
  charter, the seed and the personas) changed since it started. Checked every few seconds by content, so switching
  branches and back is no change.
- Restart when idle (asked by the world): it waits until nothing is under way (a reply, a run, a merge's bake, a
  preview window, a round), refuses new work, tells the world, closes its connections with RESTART_CLOSE and stops
  with RESTART_EXIT. A running task is never interrupted by it.
- AGORA_HOME/server.json says which server runs: its pid, port, start, how it started, its checkout and commit, and
  the uv that runs it (the world starts the server with the same uv).
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import logging
import os
import subprocess
import sys
from pathlib import Path

from . import credentials, loginitem
from .charter import now
from .store import REPO_ROOT, agora_home, write_json

log = logging.getLogger("agora")

RESTART_EXIT = 75
# The close code that says "restarting, back in a moment": a private one (4000-4999), as the auth refusals are. Godot's
# WebSocket client takes the registered 1012 (service restart) for a protocol error and reports 1002.
RESTART_CLOSE = 4012
LOG_NAME = "server.log"
ROTATE_AT = 5 * 1024 * 1024
WATCH_SECONDS = 10.0
IDLE_POLL = 0.5
STARTERS = ("login-item", "world")
RESTARTING = "The Hyprtown server is restarting"


def started_by(environ=os.environ) -> str:
    value = environ.get("AGORA_STARTED_BY", "")
    return value if value in STARTERS else "terminal"


def log_path() -> Path:
    return agora_home() / "logs" / LOG_NAME


# ---- the log -------------------------------------------------------------------------------------------------------

class Redacting(logging.Formatter):
    """Formats as usual, then takes out anything that could be the API key (tracebacks included)."""

    def format(self, record: logging.LogRecord) -> str:
        return credentials.redact(super().format(record))


def _same_file(stream, path: Path) -> bool:
    try:
        return os.path.samestat(os.fstat(stream.fileno()), os.stat(path))
    except (OSError, ValueError, AttributeError):
        return False


def setup_logging() -> Path:
    """Logs to stderr, and to AGORA_HOME/logs/server.log unless stderr already is that file (launchd, systemd and
    the world send the server's output there)."""
    path = log_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    into_log = _same_file(sys.stderr, path)
    try:
        if path.stat().st_size > ROTATE_AT:
            os.replace(path, path.with_name(LOG_NAME + ".1"))
            if into_log:
                # Our output still goes to the file just set aside: point it at the new one.
                sys.stdout.flush()
                sys.stderr.flush()
                fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o644)
                os.dup2(fd, 1)
                os.dup2(fd, 2)
                os.close(fd)
    except FileNotFoundError:
        pass
    formatter = Redacting("%(asctime)s %(message)s")
    handlers: list[logging.Handler] = [logging.StreamHandler(sys.stderr)]
    if not into_log:
        handlers.append(logging.FileHandler(path, encoding="utf-8"))
    for handler in handlers:
        handler.setFormatter(formatter)
    logging.basicConfig(level=logging.INFO, handlers=handlers, force=True)
    return path


# ---- the code it runs ----------------------------------------------------------------------------------------------

def watched(repo: Path = REPO_ROOT) -> list[Path]:
    """The files the running server was loaded from: a change to any of them takes a restart."""
    sidecar = repo / "sidecar"
    files = sorted((sidecar / "agora_sidecar").rglob("*.py"))
    files += [sidecar / "pyproject.toml", sidecar / "uv.lock", repo / "data" / "charter.json",
              repo / "data" / "world_seed.json"]
    files += sorted((repo / "data" / "personas").glob("*.md"))
    return files


def fingerprint(repo: Path = REPO_ROOT) -> dict[str, str]:
    prints = {}
    for path in watched(repo):
        try:
            prints[path.relative_to(repo).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
        except OSError:
            continue
    return prints


def changed_files(before: dict[str, str], after: dict[str, str]) -> list[str]:
    return sorted(name for name in set(before) | set(after) if before.get(name) != after.get(name))


def commit_info(repo: Path = REPO_ROOT) -> dict:
    """The commit the server started on, its subject, and whether its own files had uncommitted changes."""
    env = {**os.environ, "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0"}

    def git(*args: str) -> str:
        try:
            result = subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, timeout=5,
                                    stdin=subprocess.DEVNULL, env=env)
        except (OSError, subprocess.TimeoutExpired):
            return ""
        return result.stdout.strip() if result.returncode == 0 else ""

    sha = git("rev-parse", "HEAD")
    if not sha:
        return {"commit": "", "sha": "", "subject": "", "dirty": False}
    own = [path.relative_to(repo).as_posix() for path in (repo / "sidecar", repo / "data")]
    return {"commit": git("rev-parse", "--short", "HEAD") or sha[:7], "sha": sha,
            "subject": git("log", "-1", "--format=%s")[:120], "dirty": bool(git("status", "--porcelain", "--", *own))}


# ---- the server's life ---------------------------------------------------------------------------------------------

class Lifecycle:
    def __init__(self, sidecar, fake: bool, repo: Path = REPO_ROOT) -> None:
        self.sidecar = sidecar
        self.fake = fake
        self.repo = repo
        self.started_at = now()
        self.started_by = started_by()
        self.commit = commit_info(repo)
        self.code = fingerprint(repo)
        self.changed: list[str] = []
        self.port = 0
        # {} or {"state": "waiting" | "now", "waiting_for": [...], "asked_at"}
        self.restart: dict = {}
        self.waiter: asyncio.Task | None = None
        self.watcher: asyncio.Task | None = None
        self.stopping = asyncio.Event()
        self.exit_code = 0

    @property
    def managed(self) -> bool:
        """launchd (macOS) or systemd (Linux) brings it back when it exits to restart."""
        return self.started_by == "login-item"

    def status(self) -> dict:
        key = credentials.current()
        return {"type": "server", "pid": os.getpid(), "started_at": self.started_at, "started_by": self.started_by,
                "managed": self.managed, "fake": self.fake, **self.commit, "repo": str(self.repo),
                "login_item": loginitem.summary(),
                "key": key.public() if key else {"state": "unknown"},
                "code": {"changed": bool(self.changed), "files": self.changed},
                "restart": self.restart or {"state": ""}, "log": str(log_path())}

    # ---- running ---------------------------------------------------------------------------------------------------

    def started(self, port: int) -> None:
        self.port = port
        write_json(agora_home() / "server.json", {
            "pid": os.getpid(), "port": port, "started_at": self.started_at, "started_by": self.started_by,
            "repo": str(self.repo), "commit": self.commit["commit"], "uv": os.environ.get("UV", "")})
        self.watcher = asyncio.get_running_loop().create_task(self._watch_code())

    def stopped(self) -> None:
        for task in (self.watcher, self.waiter):
            if task is not None:
                task.cancel()
        path = agora_home() / "server.json"
        try:
            if json.loads(path.read_text(encoding="utf-8")).get("pid") == os.getpid():
                path.unlink()
        except (OSError, ValueError, AttributeError):
            pass

    async def _watch_code(self) -> None:
        while True:
            await asyncio.sleep(WATCH_SECONDS)
            changed = changed_files(self.code, await asyncio.to_thread(fingerprint, self.repo))
            if changed == self.changed:
                continue
            self.changed = changed
            if changed:
                log.info("Its code changed since it started (%s): restart it to run the new code.",
                         ", ".join(changed[:6]) + (" …" if len(changed) > 6 else ""))
            await self.sidecar.broadcast(self.status())

    # ---- restarting when idle --------------------------------------------------------------------------------------

    def busy(self) -> list[str]:
        """What is under way that a restart would cut short, as what it waits for ("waiting for …")."""
        sidecar = self.sidecar

        def name(contractor_id: str) -> str:
            contractor = sidecar.charter.get(str(contractor_id or ""))
            return contractor.name if contractor else str(contractor_id or "a contractor")

        reasons = [f"{name(contractor_id)}'s reply" for contractor_id in sorted(sidecar.busy)]
        texting = getattr(sidecar, "texting", None)
        if texting and texting.waiting:
            reasons.append("your texts to Genesis")
        for run in sidecar.runs.snapshots.values():
            title = run.get("title", "")
            if run.get("status") == "running":
                what = "sample run" if run.get("source") == "sample" else "task"
                reasons.append(f"{name(run.get('contractor_id'))}'s {what} “{title}”")
            if (run.get("merge") or {}).get("baking"):
                reasons.append(f"the world being built with “{title}”")
        if any(not task.done() for task in sidecar.tasks.tasks.values()) and not any(
                run.get("status") == "running" and run.get("source") == "task" for run in sidecar.runs.snapshots.values()):
            reasons.append("a task finishing up")
        if sidecar.tasks.previewing:
            reasons.append("the preview window to close")
        if getattr(sidecar, "checkins", None) and sidecar.checkins.writing:
            reasons.append("Genesis' check-in note")
        talks = getattr(sidecar, "conversations", None)
        if talks is not None and any(not t.done() for t in talks.running.values()):
            reasons.append("agents talking on the board")
        rounds = getattr(sidecar, "rounds", None)
        if rounds is not None and rounds.busy:
            reasons.append("Genesis' round")
        publishing = getattr(getattr(sidecar, "publisher", None), "busy", "")
        if publishing:
            reasons.append({"pushing": "the push to GitHub", "syncing": "merging GitHub's changes"}.get(
                publishing, "reading GitHub"))
        return reasons

    @property
    def restarting_now(self) -> bool:
        return self.restart.get("state") == "now"

    def ask_restart(self) -> bool:
        """Restart once nothing is under way. False if a restart is already on its way."""
        if self.restart.get("state") in ("waiting", "now"):
            return False
        self.restart = {"state": "waiting", "waiting_for": self.busy(), "asked_at": now()}
        log.info("Restart asked for: it restarts once nothing is running%s.",
                 f" (waiting for {'; '.join(self.restart['waiting_for'])})" if self.restart["waiting_for"] else "")
        self.waiter = asyncio.get_running_loop().create_task(self._restart_when_idle())
        return True

    def cancel_restart(self) -> bool:
        if self.restart.get("state") != "waiting":
            return False
        if self.waiter is not None:
            self.waiter.cancel()
        self.restart = {}
        log.info("Restart called off.")
        return True

    async def _restart_when_idle(self) -> None:
        await self.sidecar.broadcast(self.status())
        while True:
            reasons = self.busy()
            if not reasons:
                break
            if reasons != self.restart.get("waiting_for"):
                self.restart["waiting_for"] = reasons
                await self.sidecar.broadcast(self.status())
            await asyncio.sleep(IDLE_POLL)
        # From here new work is refused (server.dispatch), so nothing can start between the check and the exit.
        self.restart = {"state": "now", "waiting_for": [], "asked_at": self.restart.get("asked_at", "")}
        log.info("Restarting: nothing is running. %s", "launchd starts it again." if self.managed else
                 "The world starts it again." if self.started_by == "world" else
                 "It was started by hand, so the world starts the new one.")
        await self.sidecar.broadcast(self.status())
        await asyncio.sleep(0.2)  # let the news reach the world before the connection closes
        await self.sidecar.close_clients(RESTART_CLOSE, RESTARTING)
        while self.busy():  # background work (a round, agents talking on the board) may have begun meanwhile
            await asyncio.sleep(IDLE_POLL)
        self.exit_code = RESTART_EXIT
        self.stopping.set()
