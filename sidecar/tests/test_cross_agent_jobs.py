"""One goal across several agents, several jobs at once (DECISIONS 169): a job's listed steps run one after another as
each receiver's own job, carried on foot, opened from the step before's typed outcome; Genesis' dispatch; a declined
step rerouted; several runs per agent and a few Claude Code runs at once; a merge another run got in the way of goes
again.

No network and no model: scripted engines, the offline agent, a clock the test moves; every test its own AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import concurrency, jobs as jobs_module, workspace
from agora_sidecar.agent import FakeAgent, dispatch
from agora_sidecar.charter import JOB, Charter
from agora_sidecar.errands import Errands
from agora_sidecar.jobs import STEPS, JobError, Jobs, run_result

GOAL = {"title": "Alder County's delivery, checked", "goal": "Take Alder County's records, cross-check them and verify the "
        "two biggest claims", "deliverable": "What the data shows, checked against public sources."}


class Engine:
    """Each run as scripted, per engine; the briefs are kept."""

    def __init__(self, text):
        self.text = text
        self.briefs = []

    async def run(self, jobs, job, brief, entry):
        self.briefs.append(brief)
        await asyncio.sleep(0)
        return {"status": "completed", "text": self.text, "ref": ""}

    async def resume(self, jobs, job, entry):
        return {"status": "failed", "reason": "interrupted"}


class Presence:
    def __init__(self):
        self.finds = []

    def find_owner(self, agent_id, message, card=None, **options):
        self.finds.append({"agent_id": agent_id, "message": message, "card": card, **options})


class Counted(Jobs):
    """The check, as the background model would answer: done, with a headline count."""

    async def check(self, job, entry):
        return {"verdict": "done", "did": "Did it.", "found": entry.get("result") or "", "changed": "nothing",
                "next": "", "fix": "", "counts": [{"what": "rows", "n": 2418}]}


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        self.presence = Presence()
        self.engines = {"look": Engine("The delivery is PRR-2026-0042 from Alder County."),
                        "lab": Engine("Acme Supply Co. matched 3 flagged rows."),
                        "task": Engine("The two counts are on the Lab's wall.")}

        async def publish(_payload):
            pass
        self.jobs = Counted(self.charter, None, FakeAgent(self.charter), publish, fake=True, presence=self.presence,
                            engines=self.engines)
        poll = mock.patch.object(jobs_module, "STEP_POLL", 0.01)
        poll.start()
        self.addCleanup(poll.stop)

    async def until(self, check, clock=None, errands=None, rounds=400):
        for _ in range(rounds):
            if check():
                return
            if errands is not None:
                clock[0] += 60
                await errands.tick()
            await asyncio.sleep(0.01)
        self.fail("it never got there")


class DeskSteps(unittest.TestCase):
    def test_a_project_desks_agent_can_be_a_step_like_any_lead(self):
        # 14 Oct audit: "Mailman finds it, Noticer maps it" couldn't be filed: steps were routed only between the
        # agents the org file lists, which a desk the owner added later never is (DECISIONS 234).
        from agora_sidecar import errands
        desk = {"id": "rain-map", "agent": {"id": "noticer", "lives": "office", "reports_to": "genesis"}}
        with mock.patch("agora_sidecar.projects.for_agent", lambda agent_id: desk if agent_id == "noticer" else None):
            self.assertIsNotNone(errands.route_for("correspondent", "noticer", "step"))
            self.assertIsNotNone(errands.route_for("noticer", "lab", "step"))
            self.assertIsNotNone(errands.route_for("genesis", "noticer", "step"))
            self.assertEqual(errands.home_of("noticer"), "office")
        self.assertIsNone(errands.route_for("correspondent", "noticer", "step"))  # not a desk: no route


class StepChain(Base):
    async def test_steps_carried_on_foot_each_finding_in_the_jobs_log(self):
        from agora_sidecar.board import Board
        clock = [time.time()]
        errands = Errands(self.charter, None, jobs=self.jobs, clock=lambda: clock[0])
        self.jobs.errands = errands
        board = self.jobs.board = Board(self.charter)
        board.jobs = self.jobs
        board.on_entry.append(errands.from_entry)
        genesis = self.charter.get("genesis")
        # Every step's agent may do its part on its own (the founding agents are Trusted): no card at all.
        approval = self.jobs.propose_steps(genesis, {**GOAL, "steps": [
            {"agent": "correspondent", "purpose": "Find Alder County's records delivery and hand it over"},
            {"agent": "lab", "purpose": "Cross-check the delivery against the flagged rows"},
            {"agent": "builder", "purpose": "Put the two counts on the Lab's wall in the world"}]})
        self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
        parent = self.jobs.of_approval(approval["id"])
        self.assertEqual(parent["engine"], STEPS)
        self.assertEqual(approval["payload"]["engine"], "lab")  # a step on the data project: its words stay off the phone

        await self.until(lambda: parent["state"] not in jobs_module.LIVE, clock, errands)
        self.assertEqual(parent["state"], "done")
        children = [self.jobs.get(step["child_job_id"]) for step in parent["steps"]]
        self.assertEqual([c["agent_id"] for c in children], ["correspondent", "lab", "builder"])
        self.assertTrue(all(c["parent"]["job_id"] == parent["id"] and c["state"] == "done" for c in children))
        # Carried on foot: Genesis to the Mailman, the Mailman to the Analyst, the Analyst to the Mason.
        walks = [(e["from"], e["to"], e["purpose"]) for e in errands.items]
        self.assertEqual(walks, [("genesis", "correspondent", "step"), ("correspondent", "lab", "step"),
                                 ("lab", "builder", "step")])
        # What a step found travels as its finding in the job's board log (DECISIONS 201): the walk carries only ids.
        self.assertEqual(set(errands.items[2]["carries"]), {"job_id", "step", "item", "entry"})
        item = board.of_job(parent["id"])
        findings = [e for e in board.entries(item["id"]) if e["kind"] == "finding"]
        self.assertEqual([e["from"] for e in findings], ["correspondent", "lab", "builder"])
        self.assertEqual(errands.items[2]["carries"]["entry"], findings[1]["id"])
        # The Mailman's words reach the Analyst whole; the Analyst's leave the Lab as counts only.
        self.assertIn("PRR-2026-0042", self.engines["lab"].briefs[0])
        brief = self.engines["task"].briefs[0]
        self.assertIn("2418 rows", brief)
        self.assertNotIn("Acme", brief)
        self.assertNotIn("Acme", json.dumps(errands.items))
        self.assertIn("Acme", findings[1]["text"])  # the owner reads every entry
        self.assertTrue(findings[1]["tainted"])  # the project's data: a claim, never evidence
        # Each step was a board item its agent claimed, under the job's item.
        steps = [board.get(s["item_id"]) for s in parent["steps"]]
        self.assertEqual([(s["assignee"], s["parent"]) for s in steps],
                         [(a, item["id"]) for a in ("correspondent", "lab", "builder")])
        # One outcome, a lane per step; the Lab's lane has no words. Genesis brings it once; the steps don't.
        lanes = parent["outcome"]["lanes"]
        self.assertEqual([lane["state"] for lane in lanes], ["done"] * 3)
        self.assertEqual((lanes[1]["found"], lanes[1]["purpose"]), ("", ""))
        self.assertNotIn("Acme", parent["outcome"]["found"])
        self.assertEqual([f["agent_id"] for f in self.presence.finds], ["genesis"])
        self.assertIn("Step 2, Analyst: done (2418 rows)", self.presence.finds[0]["phone"]["body"])


class Dispatch(Base):
    async def test_genesis_dispatch_asks_once_and_unlisted_or_wrong_lines_are_refused(self):
        support.ask_first(self.charter, "builder", "world.change")  # the Mason's work asks: so the job has a card
        self.engines["task"] = Engine("The lamps are warmer.")
        genesis = self.charter.get("genesis")
        steps = [{"who": "correspondent", "purpose": "Find the owner's note about the jetty lamps"},
                 {"who": "builder", "purpose": "Make the jetty lamps warmer as the note says"}]
        result = dispatch(genesis, self.charter, {**GOAL, "steps": steps}, self.jobs, tainted=False)
        self.assertFalse(result.is_error, result.text)
        [card] = [a for a in self.charter.approvals() if a["kind"] == JOB]
        self.assertEqual(card["status"], "pending")  # one card for the whole job
        self.assertEqual([s["agent"] for s in card["payload"]["steps"]], ["correspondent", "builder"])
        # Asked after reading other people's words: filed, marked, never started on its own (a second one waits).
        self.charter.resolve(card["id"], "reject")
        tainted = dispatch(genesis, self.charter, {**GOAL, "steps": steps[:1] * 2}, self.jobs, tainted=True)
        self.assertFalse(tainted.is_error, tainted.text)
        latest = self.charter.approvals()[-1]
        self.assertEqual((latest["status"], latest["payload"]["after_reading"]), ("pending", True))
        # Only a manager lists other agents' steps; the Mason can't conscript the Analyst.
        with self.assertRaises(JobError):
            self.jobs.propose_steps(self.charter.get("builder"), {**GOAL, "steps": [
                {"agent": "builder", "purpose": "Make the jetty lamps warmer"},
                {"agent": "lab", "purpose": "Count the lamps in the project"}]})

    async def test_without_the_charters_cover_each_listed_step_asks_saying_why(self):
        support.ask_first(self.charter, "builder", "world.change")
        self.engines["task"] = Engine("The lamps are warmer.")
        genesis = self.charter.get("genesis")
        approval = self.jobs.propose_steps(genesis, {**GOAL, "steps": [
            {"agent": "genesis", "purpose": "Look up how Hyprtown stands with the jetty"},
            {"agent": "builder", "purpose": "Make the jetty lamps warmer"}]})
        parent = self.jobs.of_approval(approval["id"])
        real = self.charter.cover

        def without(step_id, job_id):  # a charter whose cover doesn't reach another agent's step (until its PR)
            step = next(a for a in self.charter.approvals() if a["id"] == step_id)
            return step if step["kind"] == JOB else real(step_id, job_id)
        with mock.patch.object(type(self.jobs), "covers_listed_steps", lambda _self: False), \
                mock.patch.object(self.charter, "cover", without):
            self.charter.resolve(approval["id"], "approve")
            await self.until(lambda: len(parent["steps"]) > 1 and parent["steps"][1].get("child_job_id"))
        child = self.jobs.get(parent["steps"][1]["child_job_id"])
        self.assertEqual(child["state"], "proposed")
        self.assertIn("doesn't yet let the job's one approval cover another agent's step", child["line"])
        await self.jobs.stop(parent["id"])
        self.assertEqual(child["state"], "stopped")  # the step under way stops with its job


class Reroute(Base):
    async def test_a_declined_step_goes_to_another_agent_that_can_do_it_and_asks_on_its_own_card(self):
        genesis = self.charter.get("genesis")
        approval = self.jobs.propose_steps(genesis, {**GOAL, "steps": [
            {"agent": "lab", "purpose": "Count the flagged rows in the delivery"},
            {"agent": "correspondent", "purpose": "Look for the agency's cover letter"}]})
        parent = self.jobs.of_approval(approval["id"])
        await self.jobs.stop(parent["id"])  # held still: the round's part only
        parent["state"] = "waiting"
        parent["steps"][1].update(state="declined", why="no mail access")
        moved = self.jobs.reroute_declined()
        self.assertEqual(moved, [{"job_id": parent["id"], "step": 2, "from": "correspondent", "to": "genesis"}])
        step = parent["steps"][1]
        self.assertEqual((step["agent"], step["state"], step["listed"], step["rerouted_from"]),
                         ("genesis", "waiting", False, "correspondent"))
        # Genesis may look on its own, but the card didn't list it: its step's job asks on its own card.
        self.jobs.file_step(parent, step)
        child_card = self.charter.approvals()[-1]
        self.assertEqual((child_card["requested_by"], child_card["status"], child_card["payload"]["unlisted"]),
                         ("genesis", "pending", True))
        self.assertIn("which the job's card didn't list", self.jobs.get(step["child_job_id"])["line"])


class Concurrency(Base):
    async def test_a_few_claude_code_runs_at_once_and_two_jobs_per_agent(self):
        slots = concurrency.Slots(lambda: 2)
        order = []

        async def run(name):
            async with slots:
                order.append(f"{name} in")
                await asyncio.sleep(0.02)
                order.append(f"{name} out")
        await asyncio.gather(run("a"), run("b"), run("c"))
        self.assertLess(order.index("a out"), order.index("c in"))  # the third waited for a slot
        self.assertEqual(order[:2], ["a in", "b in"])
        # Two jobs of the same agent at once, then it's busy; the owner's setting raises it.
        self.assertEqual(concurrency.max_parallel("lab"), 2)
        for _ in range(2):
            self.jobs.items.append({"id": "jb_00000000", "agent_id": "lab", "state": "running", "engine": "lab"})
        self.assertTrue(self.jobs.busy("lab"))
        (Path(os.environ["AGORA_HOME"]) / concurrency.FILE).write_text(json.dumps({"max_parallel": {"lab": 3}}))
        self.assertFalse(self.jobs.busy("lab"))


class MergeConflicts(Base):
    def test_a_change_that_no_longer_merges_is_a_conflict_and_goes_again_with_a_rebase_brief(self):
        repo = Path(tempfile.mkdtemp(prefix="agora-merge-"))
        git = lambda *args: subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args], cwd=repo,
                                           check=True, capture_output=True, text=True).stdout.strip()
        git("init", "-q", "-b", "main")
        (repo / "a.txt").write_text("one\n")
        git("add", "a.txt")
        git("commit", "-qm", "base")
        base = git("rev-parse", "HEAD")
        git("checkout", "-qb", "agora/run_1")
        (repo / "a.txt").write_text("two\n")
        git("commit", "-qam", "run 1")
        sha = git("rev-parse", "HEAD")
        git("checkout", "-q", "main")
        (repo / "a.txt").write_text("three\n")  # another run's change went in first
        git("commit", "-qam", "run 2 merged")
        with self.assertRaises(workspace.MergeConflict):
            workspace.merge(repo, "agora/run_1", sha, base, "Lamps", check=lambda *_: [])
        result = run_result({"id": "run_1", "status": "completed", "review": {"branch": "agora/run_1"},
                             "merge": {"status": "failed", "conflict": True, "detail": "no longer merges"}})
        self.assertEqual((result["status"], result["conflict"]), ("failed", True))
        self.assertIn("Start again from the branch as it is now", result["reason"])


if __name__ == "__main__":
    unittest.main()
