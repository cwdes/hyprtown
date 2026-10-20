"""Several runs at once (DECISIONS 169): per agent, across Claude Code, and on the machine's GPU.

Agents run concurrent tasks. What used to be one run per agent at a time is now a bound per agent and two shared queues:

- **Per agent** (`max_parallel`): the Mason's and the Lab lead's tasks, and any agent's jobs, run up to this many at once
  (default 2, at most 4; AGORA_HOME/concurrency.json {"max_parallel": {"lab": 3}} sets one). Each run already has its own
  worktree and branch; two runs whose changes collide find out at the merge (workspace.MergeConflict), and the job the
  later one belongs to goes again from the branch as it now is (jobs.py).
- **Claude Code at once** (`CLAUDE_CODE`, default 3, "claude_code_at_once"): a Claude Code run that would be the fourth
  waits for a slot before its process starts, and says so on its line; its own time limit starts with the process.
- **The GPU** (`gpu_slot`): Godot bakes and renders from the server hold GODOT_LOCK (one at a time in this server) and,
  when ~/.local/bin/gpu-slot exists, one of that machine-wide queue's slots too, taken the way the script takes them
  (a lock on $XDG_RUNTIME_DIR/gpu-slots/slot<n>, GPU_SLOTS of them, default 4), so the server's renders and anything
  else on the machine that goes through gpu-slot never pile onto the card together.

Nothing here grants anything: a run still starts only through its approval, its caps and its budget.
"""
from __future__ import annotations

import asyncio
import contextlib
import fcntl
import json
import os
from collections import deque
from pathlib import Path
from typing import Callable

from .store import agora_home

FILE = "concurrency.json"
DEFAULT_PARALLEL = 2
MOST_PARALLEL = 4
DEFAULT_CLAUDE_CODE = 3
MOST_CLAUDE_CODE = 8
GPU_SLOT_SCRIPT = Path.home() / ".local" / "bin" / "gpu-slot"
GPU_POLL = 2.0


def settings() -> dict:
    try:
        data = json.loads((agora_home() / FILE).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _whole(value: object, least: int, most: int) -> int | None:
    if isinstance(value, bool) or not isinstance(value, int):
        return None
    return max(least, min(most, value))


def max_parallel(agent_id: str) -> int:
    """How many runs (and jobs of its own) this agent may have going at once."""
    chosen = settings().get("max_parallel")
    value = chosen.get(agent_id) if isinstance(chosen, dict) else None
    return _whole(value, 1, MOST_PARALLEL) or DEFAULT_PARALLEL


def claude_code_at_once() -> int:
    return _whole(settings().get("claude_code_at_once"), 1, MOST_CLAUDE_CODE) or DEFAULT_CLAUDE_CODE


class Slots:
    """A counting semaphore whose bound is read each time (the settings can change) and which belongs to whichever event
    loop uses it (each test has its own). `async with slots:` holds one."""

    def __init__(self, limit: Callable[[], int]):
        self.limit = limit
        self.held = 0
        self.waiters: deque[asyncio.Future] = deque()
        self.loop: asyncio.AbstractEventLoop | None = None

    def _here(self) -> asyncio.AbstractEventLoop:
        loop = asyncio.get_running_loop()
        if loop is not self.loop:  # a new loop (a restart in tests): nothing from the old one is held here
            self.loop, self.held = loop, 0
            self.waiters.clear()
        return loop

    def full(self) -> bool:
        return self.held >= max(1, self.limit())

    async def acquire(self) -> None:
        loop = self._here()
        while self.full():
            waiter = loop.create_future()
            self.waiters.append(waiter)
            try:
                await waiter
            except asyncio.CancelledError:
                if waiter.done() and not waiter.cancelled():
                    self._wake()  # it was woken but won't take the slot: the next one may
                raise
            finally:
                with contextlib.suppress(ValueError):
                    self.waiters.remove(waiter)
        self.held += 1

    def release(self) -> None:
        self.held = max(0, self.held - 1)
        self._wake()

    def _wake(self) -> None:
        while self.waiters:
            waiter = self.waiters.popleft()
            if not waiter.done():
                waiter.set_result(None)
                return

    async def __aenter__(self) -> "Slots":
        await self.acquire()
        return self

    async def __aexit__(self, *exc) -> None:
        self.release()


CLAUDE_CODE = Slots(claude_code_at_once)


# ---- the machine's GPU queue (~/.local/bin/gpu-slot) ----------------------------------------------------------------

def gpu_slot_dir() -> Path:
    return Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "gpu-slots"


def gpu_slots() -> int:
    try:
        return max(1, int(os.environ.get("GPU_SLOTS", "4")))
    except ValueError:
        return 4


def _try_gpu_slot() -> int | None:
    """One free slot's lock file, held (its descriptor), or None while all are taken: as the gpu-slot script does."""
    folder = gpu_slot_dir()
    folder.mkdir(parents=True, exist_ok=True)
    for index in range(1, gpu_slots() + 1):
        fd = os.open(folder / f"slot{index}", os.O_WRONLY | os.O_CREAT | os.O_CLOEXEC, 0o600)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            os.close(fd)
            continue
        return fd
    return None


@contextlib.asynccontextmanager
async def gpu_slot(script: Path | None = None):
    """Holds one of the machine-wide GPU slots while the body runs, when the gpu-slot script is installed; otherwise
    nothing. The descriptor is close-on-exec, so no program the body starts keeps the slot."""
    if not (script or GPU_SLOT_SCRIPT).exists():
        yield
        return
    fd = None
    while fd is None:
        try:
            fd = await asyncio.to_thread(_try_gpu_slot)
        except OSError:  # the queue's folder can't be used: run without it rather than not at all
            break
        if fd is None:
            await asyncio.sleep(GPU_POLL)
    try:
        yield
    finally:
        if fd is not None:
            with contextlib.suppress(OSError):
                fcntl.flock(fd, fcntl.LOCK_UN)
            os.close(fd)


@contextlib.asynccontextmanager
async def godot_turn():
    """A Godot bake or render from the server: one at a time here (checks.GODOT_LOCK) and in the machine's GPU queue."""
    from .checks import GODOT_LOCK
    async with GODOT_LOCK:
        async with gpu_slot():
            yield
