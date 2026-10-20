"""The charter's part of jobs (DECISIONS 159): one approval covering a job's runs (Charter.cover) and a job starting on
its own at Do and tell me (Charter.propose_job). Enforcement: its own pull request for the owner's review.

No network and no model; every test has its own AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import tempfile
import unittest
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import jobs as jobs_module
from agora_sidecar.agent import FakeAgent
from agora_sidecar.charter import JOB, Charter, RetryLater
from agora_sidecar.jobs import Jobs

PLAN = {"goal": "Make the lamps on the jetty warmer", "title": "Warmer jetty lamps", "plan": ["Change the lamps"],
        "deliverable": "Warmer lamps, waiting for your review.", "limits": {"runs": 2}}


class Covered:
    """Runs that file their own task.start and ask the job to cover it, as TaskEngine does."""

    def __init__(self):
        self.steps = []

    async def run(self, jobs, job, brief, entry):
        contractor = jobs.charter.get(job["agent_id"])
        step = jobs.charter.file("task.start", contractor, "a run", {"title": "Lamps", "brief": brief,
                                                                       "budget_usd": 1.0, "job": job["id"]})
        step = jobs.cover(job, step)
        self.steps.append(step)
        if step["status"] != "approved":
            return {"status": "stopped", "reason": "not covered"}
        return {"status": "completed", "text": "The lamps are warmer."}

    async def resume(self, jobs, job, entry):
        return {"status": "failed", "reason": "interrupted"}


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # its runs ask: the job's approval covers them
        self.started = []
        self.charter.register("task.start", self.started.append)
        self.charter.register("task.merge", lambda approval: None)

        async def publish(payload):
            pass
        self.engine = Covered()
        self.jobs = Jobs(self.charter, None, FakeAgent(self.charter), publish, fake=True,
                         engines={"task": self.engine, "look": self.engine})


class OneApprovalCovers(Base):
    async def test_the_jobs_approval_covers_its_own_runs(self):
        builder = self.charter.get("builder")
        approval = self.jobs.propose(builder, PLAN)
        self.assertEqual(approval["status"], "pending")  # world.change is "Do with my OK": the owner decides once
        job = self.jobs.of_approval(approval["id"])
        self.assertTrue(approval["payload"]["covers_steps"])
        self.charter.resolve(approval["id"], "approve")
        await self.jobs.loops[job["id"]]
        self.assertEqual(job["state"], "done")
        [step] = self.engine.steps
        self.assertEqual((step["status"], step["decided_by"], step["covered_by"]),
                         ("approved", f"job {approval['id']}", approval["id"]))
        self.assertEqual(len(self.started), 1)

    def test_what_a_job_never_covers(self):
        builder = self.charter.get("builder")
        approval = self.jobs.propose(builder, PLAN)
        job_id = approval["payload"]["job_id"]
        # Not before the owner's decision.
        early = self.charter.file("task.start", builder, "a run", {"title": "L", "brief": "b" * 20, "job": job_id})
        self.assertEqual(self.charter.cover(early["id"], approval["id"])["status"], "pending")
        self.charter.handlers.pop(JOB)  # decide it without starting the loop
        self.charter.register(JOB, lambda approval: None)
        self.charter.resolve(approval["id"], "approve")
        # A merge, another agent's run, another job's run: never.
        merge = self.charter.file("task.merge", builder, "merge", {"title": "L", "job": job_id})
        self.assertEqual(self.charter.cover(merge["id"], approval["id"])["status"], "pending")
        mailman = self.charter.get("correspondent")
        other = self.charter.file("task.start", mailman, "a run", {"title": "L", "brief": "b" * 20, "job": job_id})
        self.assertEqual(self.charter.cover(other["id"], approval["id"])["status"], "pending")
        stray = self.charter.file("task.start", builder, "a run", {"title": "L", "brief": "b" * 20, "job": "jb_other"})
        self.assertEqual(self.charter.cover(stray["id"], approval["id"])["status"], "pending")
        # Its runs, up to its limit (two), then no more; a covered run that couldn't start yet (its handler said not
        # yet) is covered again when the job retries it, without counting twice, even as its last run.
        tries = []

        def not_yet_once(step):
            tries.append(step["id"])
            if len(tries) == 2:
                raise RetryLater("Builder is still busy with another run.")
        self.charter.register("task.start", not_yet_once)
        for expected in ("approved", "pending"):
            run = self.charter.file("task.start", builder, "a run", {"title": "L", "brief": "b" * 20, "job": job_id})
            self.assertEqual(self.charter.cover(run["id"], approval["id"])["status"], expected)
        self.assertEqual(self.charter.cover(run["id"], approval["id"])["status"], "approved", "the retry")
        extra = self.charter.file("task.start", builder, "a run", {"title": "L", "brief": "b" * 20, "job": job_id})
        self.assertEqual(self.charter.cover(extra["id"], approval["id"])["status"], "pending")
        # Lowered to Suggest, it covers nothing.
        builder.grants["world.change"] = "suggest"
        later = self.charter.file("task.start", builder, "a run", {"title": "L", "brief": "b" * 20, "job": job_id})
        self.assertNotEqual(self.charter.cover(later["id"], approval["id"]).get("decided_by"), f"job {approval['id']}")


class Looks:
    """A step that only reads: done at once."""

    async def run(self, jobs, job, brief, entry):
        return {"status": "completed", "text": "The jetty has six lamps."}

    async def resume(self, jobs, job, entry):
        return {"status": "failed", "reason": "interrupted"}


ACROSS = {"title": "Warmer jetty lamps", "goal": "Look how the jetty stands, then make its lamps warmer",
          "deliverable": "Warmer lamps on the jetty.", "steps": [
              {"agent": "genesis", "purpose": "Look up how the jetty stands in Hyprtown"},
              {"agent": "builder", "purpose": "Make the jetty lamps warmer", "limits": {"runs": 2}}]}


class CoversListedSteps(Base):
    """A job across agents (DECISIONS 169): its one approval covers each step it lists, exactly as listed."""

    async def test_the_jobs_approval_covers_another_agents_listed_step(self):
        async def publish(payload):
            pass
        jobs = Jobs(self.charter, None, FakeAgent(self.charter), publish, fake=True,
                    engines={"task": self.engine, "look": Looks()})
        with mock.patch.object(jobs_module, "STEP_POLL", 0.01):
            approval = jobs.propose_steps(self.charter.get("genesis"), ACROSS)
            self.assertEqual(approval["status"], "pending")  # the Mason's work asks: one card for the whole job
            self.assertTrue(approval["payload"]["covers_steps"])
            parent = jobs.of_approval(approval["id"])
            self.charter.resolve(approval["id"], "approve")
            for _ in range(300):
                if parent["state"] not in jobs_module.LIVE:
                    break
                await asyncio.sleep(0.01)
        self.assertEqual(parent["state"], "done")
        child = jobs.get(parent["steps"][1]["child_job_id"])
        card = next(a for a in self.charter.approvals() if a["id"] == child["approval_id"])
        self.assertEqual((card["requested_by"], card["status"], card["decided_by"], card["covered_by"]),
                         ("builder", "approved", f"job {approval['id']}", approval["id"]))
        # The step's own runs ride on its own job's approval, as any job's do.
        self.assertEqual([s["status"] for s in self.engine.steps], ["approved"])
        self.assertEqual([a["kind"] for a in self.charter.approvals() if a["status"] == "pending"], [])

    def test_only_a_listed_step_exactly_as_listed(self):
        self.jobs.engines["look"] = Looks()
        approval = self.jobs.propose_steps(self.charter.get("genesis"), ACROSS)
        self.charter.handlers.pop(JOB)  # decide it without starting a loop
        self.charter.register(JOB, lambda approval: None)
        listed = approval["payload"]["steps"][1]
        exact = {"job_id": "jb_00000001", "goal": listed["purpose"], "engine": "task", "capability": "world.change",
                 "limits": dict(listed["limits"]),
                 "parent": {"job_id": approval["payload"]["job_id"], "approval_id": approval["id"], "step": 2}}
        builder = self.charter.get("builder")

        def filed(who=builder, **changes):
            return self.charter._filed(JOB, who, "a step", {**exact, **changes})

        def covered(step):
            return self.charter.cover(step["id"], approval["id"]).get("decided_by") == f"job {approval['id']}"
        self.assertFalse(covered(filed()), "not before the owner's decision")
        self.charter.resolve(approval["id"], "approve")
        self.assertFalse(covered(filed(self.charter.get("correspondent"))), "another agent than the one listed")
        self.assertFalse(covered(filed(goal="Make the jetty lamps red")), "another purpose")
        self.assertFalse(covered(filed(limits={**listed["limits"], "runs": 5})), "other limits")
        self.assertFalse(covered(filed(parent={**exact["parent"], "step": 1})), "the wrong step")
        self.assertFalse(covered(filed(unlisted=True)), "a step moved to it: its own card")
        self.assertFalse(covered(filed(grant="github.publish")), "never with an extra grant")
        self.assertFalse(covered(filed(after_reading=True)), "never after reading")
        self.assertTrue(covered(filed()), "exactly as listed")
        self.assertFalse(covered(filed()), "each step once")
        builder.grants["world.change"] = "suggest"
        approvals = self.charter.approvals()
        for item in approvals:
            item.pop("covered_by", None)
        from agora_sidecar.store import write_json
        write_json(self.charter.approvals_path, approvals)
        self.assertFalse(covered(filed()), "lowered to Suggest, it covers nothing")


class StartsOnItsOwn(Base):
    def test_at_do_and_tell_me_a_job_starts_and_is_reported_but_not_after_reading(self):
        builder = self.charter.get("builder")
        builder.grants["world.change"] = "allow"  # Do and tell me
        self.charter.handlers.pop(JOB)
        self.charter.register(JOB, lambda approval: None)
        read_first = self.jobs.propose(builder, PLAN, tainted=True)
        self.assertEqual(read_first["status"], "pending")
        self.charter.resolve(read_first["id"], "reject")
        self.jobs.items[-1]["state"] = "rejected"
        approval = self.jobs.propose(builder, PLAN)
        self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
        self.assertTrue(approval.get("report_id"))
        # A job that only reads starts on its own too (the Mailman's look).
        look = self.jobs.propose(self.charter.get("correspondent"), PLAN)
        self.assertEqual(look["status"], "approved")


if __name__ == "__main__":
    unittest.main()
