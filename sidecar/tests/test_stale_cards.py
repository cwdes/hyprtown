"""Cards whose subject ended are withdrawn, saying why (stale_cards.py, DECISIONS 259): "more room" for an item that
ended, a change that certainly no longer merges, a step's start card when its job ends; and only kinds the charter's
WITHDRAWABLE list allows (the owner's, enforcement), so without it every card stays as it was."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from agora_sidecar import charter as charter_module
from agora_sidecar.board import Board
from agora_sidecar.charter import Charter
from agora_sidecar.jobs import Jobs
from agora_sidecar.stale_cards import ITEM_ENDED, NO_LONGER_MERGES, StaleCards

ALLOWED = (*charter_module.WITHDRAWABLE, "board.extend", "task.merge", "task.start")


def git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, check=True).stdout.strip()


def commit(repo, text, message):
    (Path(repo) / "lamps.txt").write_text(text)
    git(repo, "add", "lamps.txt")
    git(repo, "-c", "user.name=T", "-c", "user.email=t@example.invalid", "commit", "-qm", message)
    return git(repo, "rev-parse", "HEAD")


class StaleCardTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.charter = Charter()

        async def told(_payload):
            pass
        self.board = Board(self.charter, told, fake=True)

    def card(self, kind, payload):
        return self.charter.file(kind, self.charter.get("builder"), f"A {kind} card", payload)

    def status(self, card):
        return next(a for a in self.charter.approvals() if a["id"] == card["id"])

    async def test_more_room_for_an_item_that_ended_is_withdrawn(self):
        stale = StaleCards(self.charter, self.board)
        item = self.board.post("owner", "Dashboard", "Build the dashboard")
        card = self.card("board.extend", {"item_id": item["id"]})
        with mock.patch.object(charter_module, "WITHDRAWABLE", ALLOWED):
            self.board.append(item["id"], "owner", "stop", "enough")
            self.assertEqual(self.status(card)["status"], "pending", "Once the step that ended it is over.")
            await asyncio.sleep(0)
        gone = self.status(card)
        self.assertEqual((gone["status"], gone["withdrawn"], gone["decided_by"]), ("failed", True, "Hyprtown"))
        self.assertEqual(gone["error"], ITEM_ENDED.format(state="stopped"))
        # A card left from before (its item ended while nothing watched): the sweep takes it.
        other = self.board.post("owner", "Map", "Draw the map")
        left = self.card("board.extend", {"item_id": other["id"]})
        self.board.on_state.remove(stale.item_changed)
        self.board.append(other["id"], "owner", "stop", "enough")
        self.assertEqual(self.status(left)["status"], "pending")
        with mock.patch.object(charter_module, "WITHDRAWABLE", ALLOWED):
            self.assertEqual(await stale.sweep(), 1)
        self.assertTrue(self.status(left)["withdrawn"])

    @mock.patch.object(charter_module, "WITHDRAWABLE", ("repo.publish", "repo.sync"))
    async def test_without_the_charter_s_list_every_card_stays(self):
        StaleCards(self.charter, self.board)
        item = self.board.post("owner", "Dashboard", "Build the dashboard")
        card = self.card("board.extend", {"item_id": item["id"]})
        live = self.board.post("owner", "Lamps", "Warmer lamps")
        waiting = self.card("board.extend", {"item_id": live["id"]})
        self.board.append(item["id"], "owner", "stop", "enough")
        await asyncio.sleep(0)
        self.assertEqual(self.status(card)["status"], "pending")  # the owner's list doesn't name it (yet)
        with mock.patch.object(charter_module, "WITHDRAWABLE", ALLOWED):
            self.board.append(live["id"], "owner", "question", "how is it going?")
        self.assertEqual(self.status(waiting)["status"], "pending", "A live item's card stays.")

    async def test_the_charter_lets_exactly_these_kinds_go(self):
        """The owner's list (enforcement): the kinds this server withdraws on a record, and no other."""
        self.assertEqual(set(charter_module.WITHDRAWABLE), {"repo.publish", "repo.sync", "board.extend", "task.merge",
                                                            "task.start", "lab.start"})
        StaleCards(self.charter, self.board)
        item = self.board.post("owner", "Dashboard", "Build the dashboard")
        card = self.card("board.extend", {"item_id": item["id"]})
        self.board.append(item["id"], "owner", "stop", "enough")
        await asyncio.sleep(0)
        self.assertTrue(self.status(card)["withdrawn"])
        tidy = self.charter.file("mail.tidy", self.charter.get("correspondent"), "Tidy", {})
        with self.assertRaises(ValueError):
            self.charter.withdraw(tidy["id"], "no")

    async def test_rejecting_more_room_stays_the_owner_s_rejection(self):
        """The owner's Reject stops the item, which ends it: the card is theirs, rejected, never withdrawn too."""
        StaleCards(self.charter, self.board)
        item = self.board.post("owner", "Dashboard", "Build the dashboard")
        with mock.patch.object(charter_module, "WITHDRAWABLE", ALLOWED):
            self.board.pause(item, "its 120 minutes are up")
            [card] = [a for a in self.charter.approvals() if a["kind"] == "board.extend"]
            told = []
            self.charter.watch(lambda approval: told.append(dict(approval)))
            self.charter.resolve(card["id"], "reject")
            await asyncio.sleep(0)
        decided = self.status(card)
        self.assertEqual((decided["status"], decided.get("withdrawn"), decided["decided_by"]), ("rejected", None, "you"))
        self.assertFalse(any(a.get("withdrawn") for a in told), "Nobody (the phone, the world) heard it withdrawn.")
        self.assertEqual(self.board.get(item["id"])["state"], "stopped")

    async def test_a_change_that_no_longer_merges_is_withdrawn_and_one_that_does_stays(self):
        repo = Path(tempfile.mkdtemp(prefix="agora-stale-"))
        git(repo, "init", "-q", "-b", "main")
        base = commit(repo, "warm\n", "lamps")
        git(repo, "checkout", "-q", "-b", "build/run_1")
        clash = commit(repo, "warmer\n", "warmer lamps")
        git(repo, "checkout", "-q", "main")
        git(repo, "checkout", "-q", "-b", "build/run_2")
        (repo / "other.txt").write_text("blinds\n")
        git(repo, "add", "other.txt")
        git(repo, "-c", "user.name=T", "-c", "user.email=t@example.invalid", "commit", "-qm", "blinds")
        clean = git(repo, "rev-parse", "HEAD")
        git(repo, "checkout", "-q", "main")
        commit(repo, "cold\n", "cold lamps")  # main moves on, touching the same line as run_1's change
        emitted = []

        async def emit(run, event):
            emitted.append((run["id"], event))
        runs = SimpleNamespace(snapshots={"run_1": {"id": "run_1"}, "run_2": {"id": "run_2"}}, emit=emit)
        stale = StaleCards(self.charter, repo=repo, runs=runs)
        first = self.card("task.merge", {"run_id": "run_1", "branch": "build/run_1", "sha": clash, "base": base,
                                         "started_on": "main", "title": "Warmer lamps"})
        second = self.card("task.merge", {"run_id": "run_2", "branch": "build/run_2", "sha": clean, "base": base,
                                          "started_on": "main", "title": "Blinds"})
        # Another branch out: nothing certain, nothing withdrawn.
        git(repo, "checkout", "-q", "build/run_2")
        with mock.patch.object(charter_module, "WITHDRAWABLE", ALLOWED):
            self.assertEqual(await stale.merges(), 0)
            git(repo, "checkout", "-q", "main")
            self.assertEqual(await stale.merges(), 1)
        gone = self.status(first)
        self.assertEqual((gone["status"], gone["error"]), ("failed", NO_LONGER_MERGES.format(branch="build/run_1")))
        self.assertEqual(self.status(second)["status"], "pending", "A change that still merges is the job's output.")
        self.assertEqual(git(repo, "status", "--porcelain"), "", "The checkout is untouched.")
        self.assertEqual(git(repo, "rev-parse", "build/run_1"), clash, "The change stays on its branch.")
        # Its run hears what a failed press would have told it: a merge that failed on a conflict.
        self.assertEqual(emitted, [("run_1", {"type": "run.merge", "merge": {
            "status": "failed", "conflict": True, "detail": NO_LONGER_MERGES.format(branch="build/run_1")}})])

    async def test_a_step_s_start_card_goes_with_its_job(self):
        card = self.card("task.start", {"title": "Run 2", "brief": "b", "job": "jb_1"})
        jobs = SimpleNamespace(charter=self.charter, approval=lambda i: self.status({"id": i}))
        with mock.patch.object(charter_module, "WITHDRAWABLE", ALLOWED):
            Jobs.drop_step(jobs, {"id": "jb_1", "state": "failed", "step_approval_id": card["id"]})
        gone = self.status(card)
        self.assertEqual((gone["withdrawn"], gone["error"]), (True, "Its job ended (failed), so this run won't start."))
        # Not on the charter's list: turned down as before.
        other = self.card("task.start", {"title": "Run 3", "brief": "b", "job": "jb_2"})
        with mock.patch.object(charter_module, "WITHDRAWABLE", ("repo.publish", "repo.sync")):
            Jobs.drop_step(jobs, {"id": "jb_2", "state": "stopped", "step_approval_id": other["id"]})
        self.assertEqual((self.status(other)["status"], self.status(other)["decided_by"]), ("rejected", "job jb_2"))


if __name__ == "__main__":
    unittest.main()
