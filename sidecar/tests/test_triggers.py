"""Standing triggers (triggers.py): a new FOIA delivery in the Lab's drop box starts the Lab's own job without a card,
only while its work is at Do and tell me, paused when the owner says, at most a few a day, queued while it's busy.

No network and no model: a fake engine for the runs, the drop box as a list; every test has its own AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import tempfile
import unittest
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar.agent import FakeAgent
from agora_sidecar.charter import Charter, Decision
from agora_sidecar.jobs import Jobs
from agora_sidecar.triggers import Triggers

KEY = "lab/foia_delivery"


class Engine:
    def __init__(self):
        self.briefs = []
        self.gate = asyncio.Event()

    async def run(self, jobs, job, brief, entry):
        self.briefs.append(brief)
        await self.gate.wait()
        return {"status": "completed", "text": "Loaded 412 rows; 3 match flagged rows.", "ref": ""}

    async def resume(self, jobs, job, entry):
        return {"status": "failed", "reason": "interrupted"}


def delivery(n: int) -> dict:
    return {"id": f"in_{n:04d}", "case_id": f"case-{n}", "agency": "Alder County", "state": "new",
            "handed_at": f"2026-10-09T1{n}:00:00+00:00"}


class TriggerTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        self.engine = Engine()

        async def publish(payload):
            pass
        self.jobs = Jobs(self.charter, None, FakeAgent(self.charter), publish, fake=True, engines={"lab": self.engine})
        self.drop = [delivery(1)]  # there before the trigger: its baseline
        self.triggers = Triggers(self.charter, self.jobs, deliveries=lambda: list(self.drop))
        self.jobs.on_end.append(self.triggers.job_ended)

    def level(self, outcome: str):
        """The Lab lead's "Works on your project" at `outcome` ("act": Do and tell me), whatever the charter says."""
        real = self.charter.decide
        return mock.patch.object(self.charter, "decide", side_effect=lambda contractor, capability: (
            Decision(outcome, report=outcome == "act") if capability == "project.change"
            else real(contractor, capability)))

    async def test_a_new_delivery_starts_the_labs_job_on_its_own(self):
        with self.level("act"):
            await self.triggers.tick()
            self.assertEqual(self.jobs.items, [], "what was there already is the baseline")
            self.drop.append(delivery(2))
            await self.triggers.tick()
            [job] = self.jobs.items
            self.assertEqual(job["state"], "running", "no card: it started on its own")
            self.assertEqual(job["goal"], "Take in case-2 and cross-check it against the flagged rows; report what "
                                          "you find")
            self.assertEqual((job["delivery"], job["private"]), ("in_0002", True))
            self.assertEqual(job["trigger"]["id"], KEY)
            approval = self.charter.approvals()[-1]
            self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
            self.assertTrue(approval.get("report_id"), "and the owner is told")
            # Another delivery while it works starts beside it (two jobs at once, DECISIONS 169); a third waits its
            # turn, then starts when one ends.
            self.drop.append(delivery(3))
            await self.triggers.tick()
            self.assertEqual(len(self.jobs.items), 2)
            self.drop.append(delivery(4))
            await self.triggers.tick()
            self.assertEqual(len(self.jobs.items), 2)
            self.assertEqual(len(self.triggers.state["queue"]), 1)
            self.engine.gate.set()
            await self.jobs.loops[job["id"]]
            await asyncio.sleep(0.05)
            self.assertEqual(len(self.jobs.items), 3)
            self.assertEqual(self.jobs.items[-1]["delivery"], "in_0004")
            await self.triggers.tick()
            self.assertEqual(len(self.jobs.items), 3, "each delivery once")

    async def test_it_doesnt_fire_when_asked_paused_or_past_the_days_limit(self):
        await self.triggers.tick()
        self.drop.append(delivery(2))
        with self.level("ask"):
            await self.triggers.tick()
            [item] = self.triggers.snapshot()["items"]
            self.assertFalse(item["ready"])
            self.assertIn("Do and tell me", item["why"])
        self.assertEqual(self.jobs.items, [])
        await self.triggers.handle({"action": "pause", "id": KEY})
        with self.level("act"):
            self.drop.append(delivery(3))
            await self.triggers.tick()
            self.assertEqual(self.jobs.items, [])
            self.assertEqual(self.triggers.snapshot()["items"][0]["why"], "You paused it.")
            await self.triggers.handle({"action": "resume", "id": KEY})
            for _ in range(3):
                self.triggers.record(self.triggers.definitions()[0], "x", "started")
            self.assertIn("today's 3 jobs from triggers", self.triggers.blocked(self.triggers.definitions()[0]))
        lines = "\n".join(self.triggers.context_lines(self.charter.get("lab")))
        self.assertIn("When a records delivery reaches its drop box", lines)


if __name__ == "__main__":
    unittest.main()
