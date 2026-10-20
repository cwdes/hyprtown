"""Cards whose subject ended are withdrawn, with a plain reason (DECISIONS 259; the handback's rule 7: "A card is filed
only when your press is the next thing that can happen … A card whose subject ended is withdrawn").

Which cards, by kind, and on what record (STALE_KINDS; nothing else is touched here):
  board.extend   "More room" for a board item: once the item has ended (verified, failed, declined, stopped). Approving
                 it then could only fail ("That item has ended"). On 16 Oct apr_13ab9c47 waited 9 hours after its
                 item was stopped, until the owner pressed Reject.
  task.merge     a change of the Mason's waiting for review: only when it no longer merges into the owner's branch,
                 read with `git merge-tree` (the merge the press would make, worked out without touching the checkout
                 or the index): the press could only fail, "Your branch has moved on and the change no longer merges
                 cleanly". Nothing is withdrawn on a guess: another branch checked out, the starting commit missing or
                 an unreadable repository say nothing certain, and the card stays. Never because its job ended: a
                 change waiting for review is the job's output, and it stays while it can still go in. The run then
                 hears what a failed press would have told it (a `run.merge` that failed on a conflict), so a job
                 waiting on it goes on at once from the branch as it is now.
Elsewhere, the same rule: a step's start card when its job ends (jobs.Jobs.drop_step), and the publish cards
(publish.py's check_stale: one whose commits moved, or that a newer one replaces).

A withdrawal is not a decision: Charter.withdraw records the card as failed and withdrawn, decided by "Hyprtown",
with the reason; no handler runs (the change stays on its branch); the phone's message says "No longer needed: …" and
the world drops its toast. Only a kind on the charter's WITHDRAWABLE list (the owner's, enforcement: AGENTS.md) can be
withdrawn: until a kind is on it, its cards stay as they were and this module only logs that it would have.
"""
from __future__ import annotations

import asyncio
import logging
import subprocess
from pathlib import Path
from typing import Callable

from . import charter as charter_module
from . import workspace as ws_module

log = logging.getLogger("agora")

EXTEND = "board.extend"
MERGE = "task.merge"
STALE_KINDS = (EXTEND, MERGE)
SWEEP_SECONDS = 300.0  # the whole look again (cards left from before a restart, a branch moved by the owner's pull)
LOCAL_TIMEOUT = 20.0
ITEM_ENDED = "Its work ended ({state}) before you decided, so there's no more room to give."
ITEM_GONE = "Its board item is gone, so there's no more room to give."
NO_LONGER_MERGES = ("Your branch moved on and this change no longer merges cleanly, so merging it would fail. It stays "
                    "on branch {branch}.")


class StaleCards:
    def __init__(self, charter, board=None, repo: Path | None = None,
                 runner: Callable[..., subprocess.CompletedProcess] | None = None, runs=None) -> None:
        self.charter = charter
        self.board = board
        self.runs = runs  # runs.Runs: a withdrawn change's run hears that its merge failed
        self.repo = Path(repo) if repo else None  # the owner's checkout task.merge cards merge into
        self.runner = runner or self._run
        self.watcher: asyncio.Task | None = None
        self.on_withdrawn: list[Callable[[], object]] = []  # e.g. the server's approvals broadcast
        if board is not None:
            board.on_state.append(self.item_changed)

    # ---- withdrawing ---------------------------------------------------------------------------------------------

    def withdraw(self, approval: dict, reason: str) -> bool:
        """Withdraws one waiting card with the reason, if its kind may be withdrawn (the charter's list)."""
        if approval.get("kind") not in charter_module.WITHDRAWABLE:
            log.info("stale card %s (%s) stays: the charter doesn't let it be withdrawn (%s)", approval.get("id"),
                     approval.get("kind"), reason)
            return False
        try:
            self.charter.withdraw(approval["id"], reason)
        except (KeyError, ValueError):
            return False  # decided meanwhile
        log.info("stale card %s withdrawn: %s", approval["id"], reason)
        for hook in list(self.on_withdrawn):
            try:
                made = hook()
                if asyncio.iscoroutine(made):
                    asyncio.get_running_loop().create_task(made)
            except Exception:
                log.exception("telling of a withdrawn card failed")
        return True

    def waiting(self, kind: str) -> list[dict]:
        return [a for a in self.charter.approvals() if a.get("status") == "pending" and a.get("kind") == kind]

    # ---- "more room" for an item that ended ----------------------------------------------------------------------

    def item_changed(self, item: dict) -> None:
        """Board.on_state: an item that ended takes its "more room" card with it, once the step that ended it is over:
        the owner's Reject on that very card stops the item, and the card is then theirs, rejected, not withdrawn."""
        from .board import ENDS
        if item.get("state") not in ENDS:
            return
        try:
            asyncio.get_running_loop().call_soon(self.ended_item, item)
        except RuntimeError:  # no event loop (a script): at once
            self.ended_item(item)

    def ended_item(self, item: dict) -> int:
        count = 0
        for approval in self.waiting(EXTEND):  # read now: one decided meanwhile isn't waiting any more
            if (approval.get("payload") or {}).get("item_id") == item.get("id"):
                count += self.withdraw(approval, ITEM_ENDED.format(state=item.get("state")))
        return count

    def extend_cards(self) -> int:
        """Every "more room" card whose item has ended or is gone (left from before a restart, say)."""
        if self.board is None:
            return 0
        from .board import ENDS
        count = 0
        for approval in self.waiting(EXTEND):
            item = self.board.get((approval.get("payload") or {}).get("item_id"))
            if item is None:
                count += self.withdraw(approval, ITEM_GONE)
            elif item.get("state") in ENDS:
                count += self.withdraw(approval, ITEM_ENDED.format(state=item["state"]))
        return count

    # ---- a change that can no longer merge -------------------------------------------------------------------------

    @staticmethod
    def _run(argv: list[str], cwd: Path, timeout: float) -> subprocess.CompletedProcess:
        return subprocess.run([*ws_module.GIT, *argv], cwd=cwd, env=ws_module._env(), stdin=subprocess.DEVNULL,
                              capture_output=True, text=True, timeout=timeout)

    def _git(self, *argv: str) -> subprocess.CompletedProcess | None:
        try:
            return self.runner(list(argv), self.repo, LOCAL_TIMEOUT)
        except (OSError, subprocess.SubprocessError):
            return None

    def conflicts(self, payload: dict) -> bool:
        """Whether the reviewed commit certainly no longer merges into the owner's branch as the press would merge it
        (workspace.merge: on the branch the task started from, holding its starting commit). False whenever that
        can't be said for sure. Local reads only; a thread."""
        sha, base, started_on = (str(payload.get(k) or "") for k in ("sha", "base", "started_on"))
        if self.repo is None or not sha or not base:
            return False
        branch = self._git("symbolic-ref", "--quiet", "--short", "HEAD")
        if branch is None or branch.returncode != 0 or (started_on and branch.stdout.strip() != started_on):
            return False  # another branch out: the press says to switch back (it waits), nothing certain
        holds = self._git("merge-base", "--is-ancestor", base, "HEAD")
        if holds is None or holds.returncode != 0:
            return False
        ahead = self._git("merge-base", "--is-ancestor", "HEAD", sha)
        if ahead is not None and ahead.returncode == 0:
            return False  # a fast-forward always goes in
        merged = self._git("merge-tree", "--write-tree", "--quiet", "HEAD", sha)
        return merged is not None and merged.returncode == 1  # 1: conflicts; 0: clean; anything else: an error

    async def merges(self) -> int:
        """Every waiting task.merge card whose change certainly no longer merges is withdrawn, saying why."""
        cards = self.waiting(MERGE)
        if not cards or self.repo is None:
            return 0
        found = await asyncio.to_thread(lambda: [a for a in cards if self.conflicts(a.get("payload") or {})])
        count = 0
        for approval in found:
            payload = approval.get("payload") or {}
            reason = NO_LONGER_MERGES.format(branch=str(payload.get("branch") or "its branch"))
            if not self.withdraw(approval, reason):
                continue
            count += 1
            # What a press would have told the run (tasks.approve_merge on a MergeConflict): its merge failed on a
            # conflict, so a job waiting on it starts again from the branch as it is now (jobs.run_result).
            run = self.runs.snapshots.get(str(payload.get("run_id") or "")) if self.runs is not None else None
            if run is not None:
                await self.runs.emit(run, {"type": "run.merge",
                                           "merge": {"status": "failed", "conflict": True, "detail": reason}})
        return count

    def observe(self, snapshot: dict, event: dict) -> None:
        """Runs.watch: a change went into the owner's branch, so a change still waiting may no longer merge."""
        merge = event.get("merge") if isinstance(event.get("merge"), dict) else {}
        if event.get("type") == "run.merge" and merge.get("status") == "merged" and self.waiting(MERGE):
            try:
                asyncio.get_running_loop().create_task(self.merges())
            except RuntimeError:
                pass

    # ---- the sweep -------------------------------------------------------------------------------------------------

    async def sweep(self) -> int:
        return self.extend_cards() + await self.merges()

    def start(self) -> None:
        if self.watcher is None or self.watcher.done():
            self.watcher = asyncio.get_running_loop().create_task(self._watch())

    async def _watch(self) -> None:
        while True:
            try:
                await self.sweep()
            except Exception:
                log.exception("the stale cards' sweep failed")
            await asyncio.sleep(SWEEP_SECONDS)
