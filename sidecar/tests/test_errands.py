"""Errands (errands.py, DECISIONS 166): agents walk to each other along the org file's routes, from records.

No network and no model: the offline agent, a clock the test moves, every test its own AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import time
import tempfile
import unittest
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import drops
from agora_sidecar.agent import FakeAgent
from agora_sidecar.board import Board
from agora_sidecar.charter import Charter, Decision
from agora_sidecar.errands import ErrandError, Errands, NEXT, VERDICTS
from agora_sidecar.jobs import JobError, Jobs
from agora_sidecar.rounds import Rounds
from agora_sidecar.runs import Runs
from agora_sidecar.triggers import Triggers


class Engine:
    """A job's runs, as scripted."""

    def __init__(self, *results):
        self.results = list(results)

    async def run(self, jobs, job, brief, entry):
        return self.results.pop(0)

    async def resume(self, jobs, job, entry):
        return {"status": "failed", "reason": "interrupted"}


class Presence:
    def __init__(self):
        self.finds = []

    def find_owner(self, agent_id, message, card=None, **options):
        self.finds.append({"agent_id": agent_id, "message": message, "card": card})
        return {"id": "fnd_test"}


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        support.ask_first(self.charter, "lab", "project.change")  # the Lab's job waits for its card here
        self.agent = FakeAgent(self.charter)
        self.now = time.time()
        self.presence = Presence()

        async def publish(_payload):
            pass
        self.runs = Runs(publish)
        self.engine = Engine({"status": "completed", "text": "Loaded 3 rows; 1 flagged.", "ref": ""})
        self.jobs = Jobs(self.charter, None, self.agent, publish, fake=True, presence=self.presence,
                         engines={"lab": self.engine, "task": self.engine})
        self.errands = Errands(self.charter, publish, jobs=self.jobs, agent=self.agent, runs=self.runs,
                               presence=self.presence, clock=lambda: self.now)

    async def run_until(self, errand, state, step=5.0, limit=400):
        for _ in range(int(limit / step)):
            if errand["state"] == state:
                return
            self.now += step
            await self.errands.tick()
            await asyncio.sleep(0)  # the job's loop, if one runs
        self.fail(f"the errand stayed {errand['state']}, never {state}")


class Records(Base):
    async def test_state_machine_and_routes(self):
        errand = self.errands.file("genesis", "builder", "unstick", {"kind": "run", "id": "run_1"},
                                   {"run_id": "run_1", "title": "Smooth the boardwalk", "secret": "never carried"},
                                   "Builder's last two runs failed")
        self.assertEqual((errand["state"], errand["route_id"]), ("queued", "home-leads"))
        self.assertNotIn("secret", errand["carries"])  # only the route's declared fields cross
        with self.assertRaises(ErrandError):
            self.errands.move(errand, "talking")  # never skips the walk
        self.errands.move(errand, "walking")
        self.errands.move(errand, "talking")
        self.errands.move(errand, "declined")
        with self.assertRaises(ErrandError):
            self.errands.move(errand, "working")  # an end is an end
        # No route, no errand: Builder and the Analyst share none; no record, none either.
        with self.assertRaises(ErrandError):
            self.errands.file("builder", "lab", "handoff", {"kind": "run", "id": "run_1"}, {}, "Something")
        with self.assertRaises(ErrandError):
            self.errands.file("genesis", "builder", "unstick", {}, {}, "Something")

    async def test_foia_delivery_is_carried_to_the_lab_and_typed_for_genesis(self):
        case = {"id": "alder-county", "agency": "Alder County", "reference": "PRR-2026-0042"}
        saved = drops.save(case["id"], "rows.csv", b"record,city\n1,A\n2,B\n\n3,C\n", "attachment")
        record = drops.handoff(case, {"uid": 7, "at": "2026-10-09T12:00:00+00:00"}, [saved.record()])
        drops.deliver_to_lab(record)  # the Lab's intake, as the mail desk does

        errand = self.errands.from_handoff(record)
        self.assertEqual((errand["from"], errand["to"], errand["purpose"], errand["route_id"]),
                         ("correspondent", "lab", "handoff", "post-lab-delivery"))
        self.assertEqual(errand["carries"]["rows"], 3)
        self.assertGreater(errand["travel"]["seconds"], 0)

        await self.run_until(errand, "talking")
        self.assertEqual(errand["lines"][0], {"who": "correspondent", "at": errand["lines"][0]["at"],
                                              "text": "Alder County's list came in, 3 rows, PRR-2026-0042."})
        await self.run_until(errand, "accepted")
        self.assertEqual(errand["lines"][-1]["text"], "On it.")
        job = self.jobs.get(errand["child_job_id"])
        self.assertEqual((job["agent_id"], job["state"]), ("lab", "proposed"))  # the Lab's own job, its own card
        self.assertTrue(job["delivery"].startswith("lab_in_"))

        self.charter.resolve(job["approval_id"], "approve")
        await self.run_until(errand, "done", step=1.0)
        outcome = errand["outcome"]
        self.assertEqual(outcome["type"], "report")
        self.assertEqual(set(outcome["fields"]), {"job_id", "state", "verdict", "counts", "next_owner_decision"})
        self.assertIn(outcome["fields"]["verdict"], VERDICTS)
        self.assertIn(outcome["fields"]["next_owner_decision"], NEXT)
        # Genesis sees the typed outcome, not the agency or the job's words.
        genesis_sees = "\n".join(self.errands.context_lines(self.charter.get("genesis")))
        self.assertIn("verdict inconclusive", genesis_sees)
        self.assertNotIn("Alder", genesis_sees)

    async def test_the_lab_s_standing_trigger_fires_when_the_analyst_takes_it_not_before(self):
        triggers = Triggers(self.charter, self.jobs)
        self.errands.triggers = triggers
        triggers.carried = self.errands.carrying
        await triggers.tick()  # the drop box's baseline: empty
        case = {"id": "alder-county", "agency": "Alder County", "reference": "PRR-2026-0042"}
        saved = drops.save(case["id"], "rows.csv", b"record,city\n1,A\n", "attachment")
        record = drops.handoff(case, {"uid": 8, "at": "2026-10-09T12:00:00+00:00"}, [saved.record()])
        drops.deliver_to_lab(record)
        errand = self.errands.from_handoff(record)
        real = self.charter.decide
        at_tell = mock.patch.object(self.charter, "decide", side_effect=lambda contractor, capability: (
            Decision("act", report=True) if capability == "project.change" else real(contractor, capability)))
        with at_tell:
            await triggers.tick()
            self.assertEqual(self.jobs.items, [])  # he is still carrying it: the trigger waits for him
            await self.run_until(errand, "done", step=1.0)  # its job ran (the scripted engine is quick)
        self.assertEqual(errand["lines"][1]["text"], "On it.")
        self.assertEqual(errand["outcome"]["type"], "report")
        job = self.jobs.get(errand["child_job_id"])
        self.assertEqual((job["agent_id"], job["trigger"]["ref"]), ("lab", errand["delivery_id"]))
        self.assertEqual(len(self.jobs.items), 1)  # one job: the trigger's, not a second card

    async def test_one_visitor_carries_every_errand_for_its_host_and_the_next_waits_at_the_door(self):
        first = self.errands.file("genesis", "builder", "unstick", {"kind": "run", "id": "run_a"}, {}, "One")
        second = self.errands.file("genesis", "builder", "unstick", {"kind": "run", "id": "run_b"}, {}, "Two")
        await self.errands.tick()
        self.assertEqual([first["state"], second["state"]], ["walking", "walking"])
        self.assertEqual(first["travel"]["arrive_at"], second["travel"]["arrive_at"])  # one walk
        # The Mailman is talking with the Analyst when Genesis arrives there: Genesis waits at the door.
        talking = self.errands.file("correspondent", "lab", "handoff", {"kind": "foia_delivery", "id": "h1"}, {}, "A")
        self.errands.move(talking, "walking")
        self.errands.move(talking, "talking", talk_at=talking["created_at"])
        talking["answering"] = True  # the Analyst is still answering
        visitor = self.errands.file("genesis", "lab", "unstick", {"kind": "run", "id": "run_c"}, {}, "Three")
        self.errands.move(visitor, "walking", travel=dict(visitor["travel"], arrive_at=visitor["created_at"]))
        self.now += 1
        await self.errands.tick()
        self.assertEqual((visitor["state"], visitor["travel"]["waiting"]), ("walking", True))


class Unstick(Base):
    async def failed_twice(self, agent_id="builder", source="task"):
        for reason in ("The checks failed: the walk probe fell off the boardwalk.", "The same check failed again."):
            run = await self.runs.begin(agent_id, source, "Smooth the boardwalk by the post")
            await self.runs.emit(run, {"type": "run.finished", "status": "failed", "detail": reason})

    async def test_two_failures_send_genesis_over_and_the_agent_retries_with_its_own_job(self):
        await self.failed_twice()
        rounds = Rounds(self.charter, self.runs, self.agent, None, fake=True)
        rounds.errands = self.errands
        record = {"action": "", "contractor": "", "purpose": "", "report": "", "errand_id": ""}
        await rounds._decide(self.charter.get("genesis"), record)
        self.assertEqual((record["action"], record["contractor"]), ("unstick", "builder"))
        errand = self.errands.get(record["errand_id"])
        self.assertEqual((errand["from"], errand["purpose"]), ("genesis", "unstick"))
        self.assertEqual(self.errands.unstick_failures(), [])  # once per failure

        await self.run_until(errand, "accepted")
        self.assertIn("failed twice", errand["lines"][0]["text"])
        job = self.jobs.get(errand["child_job_id"])
        # Its own job, filed for the owner, and never started on its own from words its runs wrote.
        self.assertEqual((job["agent_id"], job["state"], job["after_reading"]), ("builder", "proposed", True))

    async def test_refers_to_the_owner_when_it_cant_retry(self):
        await self.failed_twice("lab", "lab")

        def no_job(*_args, **_kwargs):
            raise JobError("A job of yours is already waiting or running.")
        self.jobs.propose = no_job
        errand = self.errands.unstick_failures()[0]
        await self.run_until(errand, "done")
        self.assertEqual(errand["outcome"]["type"], "refer")
        self.assertEqual(len(self.presence.finds), 1)  # one card for the owner, from the record
        self.assertEqual(self.presence.finds[0]["agent_id"], "genesis")
        self.assertIn("data project failed twice", self.presence.finds[0]["message"])

    async def test_a_handled_failure_gets_no_check_in_and_a_later_run_ends_it(self):
        """16 Oct: the Lab's failure went to the owner the night before and a retry worked, yet two rounds asked the
        Analyst "why did your last two runs fail?" and each ran out its 120 minutes (DECISIONS 251)."""
        await self.failed_twice("lab", "lab")

        def no_job(*_args, **_kwargs):
            raise JobError("A job of yours is already waiting or running.")
        self.jobs.propose = no_job
        errand = self.errands.unstick_failures()[0]
        await self.run_until(errand, "done")
        [line] = [f for f in self.errands.round_facts() if f.startswith("Failed runs")]
        self.assertIn("Analyst: it went to the user", line)
        board = Board(self.charter, clock=lambda: self.now)
        rounds = Rounds(self.charter, self.runs, self.agent, board, fake=True)
        rounds.errands = self.errands
        genesis = self.charter.get("genesis")
        record = {"action": "check_in"}
        await rounds._ask(genesis, record, {"purpose": "Find out why the Analyst's last two runs failed",
                                            "message": "What is blocking them?"}, "lab")
        self.assertIn("already walked you over to Analyst about its failed runs (it went to the user)",
                      record["refused"])
        self.assertEqual(board.items, {})
        other = {"action": "check_in"}  # anything else it may still ask
        await rounds._ask(genesis, other, {"purpose": "How the intake is going", "message": "How is it going?"}, "lab")
        self.assertTrue(other.get("item_id"))
        # A run that completes since ends it: the failure leaves the facts, and Genesis' line says it's fixed.
        run = await self.runs.begin("lab", "lab", "Smooth the boardwalk by the post (retry)")
        await self.runs.emit(run, {"type": "run.finished", "status": "completed"})
        self.assertFalse([f for f in self.errands.round_facts() if f.startswith("Failed runs")])
        self.assertIn("fixed since: a later run completed", self.errands.line(errand, for_genesis=True))


if __name__ == "__main__":
    unittest.main()
