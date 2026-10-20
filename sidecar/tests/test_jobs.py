"""Jobs (jobs.py, DECISIONS 159): one request, one approval, worked until the goal is met, and an outcome at the end;
and scripted sample runs kept out of the owner's real work.

No network and no model: a fake engine for the runs, the offline agent's checks; every test has its own AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
import unittest.mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

import time
from types import SimpleNamespace

from agora_sidecar import claude_code, jobs as jobs_module
from agora_sidecar.agent import FakeAgent
from agora_sidecar.charter import Charter, RetryLater
from agora_sidecar.jobs import KIND, Jobs, LabEngine, TaskEngine
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore, write_json
from agora_sidecar.tasks import commit_message

PLAN = {"goal": "Check what the new county data says", "title": "The new county data",
        "plan": ["Load it", "Count what's in it"], "deliverable": "The counts, in a few lines."}


class Engine:
    """Runs that go as scripted: each a result dict; the briefs it was given are kept."""

    def __init__(self, *results):
        self.results = list(results)
        self.briefs = []

    async def run(self, jobs, job, brief, entry):
        self.briefs.append(brief)
        await asyncio.sleep(0)
        return self.results.pop(0)

    async def resume(self, jobs, job, entry):
        return {"status": "failed", "reason": "interrupted"}


class Presence:
    def __init__(self):
        self.finds = []

    def find_owner(self, agent_id, message, card=None, **options):
        self.finds.append({"agent_id": agent_id, "message": message, "card": card, **options})


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # its jobs wait for the owner's one approval
        self.agent = FakeAgent(self.charter)
        self.sent = []
        self.presence = Presence()

    def desk(self, engine, kind="task"):
        async def publish(payload):
            self.sent.append(payload)
        jobs = Jobs(self.charter, None, self.agent, publish, fake=True, presence=self.presence,
                    engines={kind: engine})
        self.agent.jobs = jobs
        return jobs


class OneApproval(Base):
    async def test_approved_once_it_retries_a_failure_and_ends_with_an_outcome(self):
        engine = Engine({"status": "failed", "reason": "The results table came out empty.", "text": ""},
                        {"status": "completed", "text": "Loaded 412 rows; 3 flagged.", "ref": "",
                         "links": [{"kind": "run", "id": "run_1", "label": "Run log"}]})
        jobs = self.desk(engine)
        builder = self.charter.get("builder")  # "Do with my OK" for its work: the job waits for the owner
        approval = jobs.propose(builder, PLAN)
        self.assertEqual((approval["kind"], approval["status"]), (KIND, "pending"))
        job = jobs.of_approval(approval["id"])
        self.assertEqual((job["engine"], job["state"]), ("task", "proposed"))
        self.assertTrue(job["may"] and job["still_asks"])  # made by the server, shown on the card

        self.charter.resolve(approval["id"], "approve")
        await jobs.loops[job["id"]]

        self.assertEqual(job["state"], "done")
        self.assertEqual([r["status"] for r in job["runs"]], ["failed", "completed"])
        self.assertIn("The results table came out empty.", engine.briefs[1])  # the retry knows why
        self.assertIn("412 rows", job["outcome"]["found"])
        self.assertEqual(job["outcome"]["links"][0]["id"], "run_1")
        # One approval, the job's: no card per step.
        self.assertEqual([a["kind"] for a in self.charter.approvals()], [KIND])
        # Brought to the owner, answer first (DECISIONS 256), with Open to the job; it tells, it asks nothing.
        self.assertEqual(len(self.presence.finds), 1)
        self.assertEqual(self.presence.finds[0]["card"], {"kind": "job", "id": job["id"]})
        self.assertEqual(self.presence.finds[0]["message"],
                         "Mason finished “The new county data”: Loaded 412 rows; 3 flagged · 2 runs · in Work")
        self.assertEqual(self.presence.finds[0]["class_"], "tell")
        self.assertEqual(self.sent[-1]["items"][0]["state"], "done")
        # The agent knows its outcome in later turns.
        self.assertIn("412 rows", "\n".join(jobs.context_lines(builder)))

    async def review_job(self, *results):
        """A Mason job whose run's change waits for the owner's review (no merge on its own)."""
        engine = Engine(*results)
        jobs = self.desk(engine)
        jobs.runs = SimpleNamespace(snapshots={}, watch=lambda observer: None)
        builder = self.charter.get("builder")
        approval = jobs.propose(builder, PLAN)
        job = jobs.of_approval(approval["id"])
        card = self.charter.request_merge(builder, {"run_id": "run_0a1b2c3d", "title": "The new county data"})
        self.charter.resolve(approval["id"], "approve")
        for _ in range(200):
            await asyncio.sleep(0.01)
            if job["state"] == "waiting":
                break
        return jobs, job, card, engine

    async def test_a_job_waits_while_its_change_waits_for_review_then_goes_on_from_it(self):
        # 14 Oct: jobs ran on from code without their unreviewed change; 5 of the owner's merge presses then failed
        # ("your branch has moved on"), and a done arrived while its change still waited unmentioned.
        poll = unittest.mock.patch.object(jobs_module, "POLL", 0.01)
        poll.start()
        self.addCleanup(poll.stop)
        jobs, job, card, engine = await self.review_job(
            {"status": "completed", "text": "Status: completed", "ref": "run_0a1b2c3d", "links": []})
        self.assertEqual((job["state"], job["line"]), ("waiting", "Needs you: review its change from run 1 (in Work, "
                                                                   "or the phone)"))
        self.assertEqual(job["waiting_on"]["kind"], "review")
        self.assertEqual((len(self.presence.finds), self.presence.finds[0]["card"]),
                         (1, {"kind": "approval", "id": card["id"]}))
        self.assertTrue(self.presence.finds[0]["phone_told"], "the phone already has the card")
        merged = {"id": "run_0a1b2c3d", "status": "completed", "contractor_id": "builder",
                  "merge": {"status": "merged", "sha": "5e1f00c0ffee12", "into": "main"}}
        self.charter.register("task.merge", lambda approval: jobs.runs.snapshots.update({"run_0a1b2c3d": merged}))
        self.charter.resolve(card["id"], "approve")
        await asyncio.wait_for(jobs.loops[job["id"]], 5)
        self.assertEqual((job["state"], len(engine.briefs)), ("done", 1), "no second run built from old code")
        self.assertEqual(job["runs"][0]["links"][-1]["kind"], "merged")
        self.assertIn("Merged with your OK: commit 5e1f00c0", job["outcome"]["changed"])
        self.assertNotIn("waits for your OK", job["outcome"]["next"])
        self.assertEqual(len(self.presence.finds), 2, "the review, then the outcome")

    async def test_a_change_you_say_no_to_ends_the_job_without_another_run(self):
        poll = unittest.mock.patch.object(jobs_module, "POLL", 0.01)
        poll.start()
        self.addCleanup(poll.stop)
        jobs, job, card, engine = await self.review_job(
            {"status": "completed", "text": "Status: completed", "ref": "run_0a1b2c3d", "links": []})
        self.charter.resolve(card["id"], "reject")
        await asyncio.wait_for(jobs.loops[job["id"]], 5)
        self.assertEqual((job["state"], job["line"], len(engine.briefs)), ("rejected", "You said no to its change", 1))
        self.assertEqual(len(self.presence.finds), 1, "you said no: nothing more is brought to you")

    async def test_after_a_long_wait_its_approval_is_renewed_not_a_card_and_its_runs_stay(self):
        # A job's one approval covers runs for its minutes on the clock since the decision (Charter.cover); a job that
        # waited hours on the owner or a limit then asked again on a card of its own for its next run.
        test = self

        class Slow(Engine):
            async def run(self, jobs, job, brief, entry):
                if entry["n"] == 1:  # hours pass (a wait on a limit or on the owner) while run 1 is out
                    approvals = test.charter.approvals()
                    mine = next(a for a in approvals if a["id"] == job["approval_id"])
                    mine["decided_at"] = jobs_module.iso_at(time.time() - 5 * 3600)
                    write_json(test.charter.approvals_path, approvals)
                return await super().run(jobs, job, brief, entry)
        engine = Slow({"status": "failed", "reason": "The bake broke.", "text": ""},
                      {"status": "completed", "text": "Fixed the bake.", "ref": ""})
        stored = json.loads(self.charter.permissions_path.read_text(encoding="utf-8"))
        stored["levels"]["builder"]["world.change"] = "tell"  # Do and tell me, as the owner has it
        self.charter.permissions_path.write_text(json.dumps(stored), encoding="utf-8")
        self.charter = Charter()
        jobs = self.desk(engine)
        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await asyncio.wait_for(jobs.loops[job["id"]], 5)
        self.assertEqual((job["state"], len(job["runs"]), job.get("passes", 1), jobs.counted(job)), ("done", 2, 1, 2))
        self.assertNotEqual(job["approval_id"], approval["id"])
        self.assertEqual([a["status"] for a in self.charter.approvals() if a["kind"] == KIND], ["approved", "approved"])

    async def test_a_run_that_cant_go_until_the_owner_acts_ends_it_stuck_at_once(self):
        # Night QA: with Claude Code missing (or signed out) a job ran all its runs, each failing the same way. And on
        # 15 October, checks that couldn't run on this computer (no Godot on the server's PATH): three runs again.
        for reason in ("Claude Code isn't installed: there is no `claude` program on this computer's PATH.",
                       "The checks can't run on this computer: the checks need Godot at /nowhere/godot."):
            with self.subTest(reason=reason[:30]):
                jobs = self.desk(Engine(*[{"status": "failed", "text": "", "reason": reason}] * 3))
                approval = jobs.propose(self.charter.get("builder"), PLAN)
                job = jobs.of_approval(approval["id"])
                self.charter.resolve(approval["id"], "approve")
                await jobs.loops[job["id"]]
                self.assertEqual((job["state"], len(job["runs"])), ("stuck", 1))
                self.assertIn(f"Nothing more can run until you fix this: {reason[:40]}", job["outcome"]["next"])

    async def test_out_of_runs_it_says_it_is_stuck(self):
        engine = Engine(*[{"status": "failed", "reason": "No such file.", "text": ""}] * 2)
        jobs = self.desk(engine)
        approval = jobs.propose(self.charter.get("builder"), {**PLAN, "limits": {"runs": 2}})
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await jobs.loops[job["id"]]
        self.assertEqual((job["state"], len(job["runs"])), ("stuck", 2))
        self.assertIn("No such file.", job["outcome"]["next"])


class Proposing(Base):
    async def test_through_the_tool_after_reading_and_for_genesis_the_lab_is_counts_only(self):
        jobs = self.desk(Engine())
        builder = self.charter.get("builder")  # "Do with my OK" for its work: the job waits for the owner
        # The offline model's "job: …" goes through start_job's gate, in a turn like any other.
        async def emit(event):
            pass
        await self.agent.turn(builder, ContractorStore(builder.id), "job: what did the county send back?", emit)
        job = jobs.items[-1]
        self.assertEqual((job["agent_id"], job["state"]), ("builder", "proposed"))
        with self.assertRaises(ValueError):  # one at a time
            jobs.propose(builder, PLAN)
        # Filed after reading other people's words: it waits for the owner, marked so.
        jobs.engines["look"] = Engine()
        approval = jobs.propose(self.charter.get("correspondent"), PLAN, tainted=True)
        self.assertEqual(approval["status"], "pending")
        self.assertTrue(jobs.of_approval(approval["id"])["after_reading"])
        # The Lab's job, as Genesis hears of it: no goal, counts only.
        job.update(agent_id="lab", private=True, state="done", outcome={"found": "Acme Supply Co. has 3 rows", "counts": [
            {"what": "rows", "n": 3}]})
        said = "\n".join(jobs.context_lines(self.charter.get("genesis")))
        line = next(line for line in said.splitlines() if "data project" in line)
        self.assertIn("a job on the data project, done", line)
        self.assertIn("3 rows", line)
        self.assertNotIn("Acme", line)
        self.assertNotIn("county", line)


    def test_the_same_job_again_is_refused_with_the_one_it_has(self):
        # 2026-10-14: the same job was started three times in minutes, twice; the caller is told the one it has.
        jobs = self.desk(Engine())
        builder = self.charter.get("builder")
        approval = jobs.propose(builder, PLAN)
        first = jobs.items[-1]
        with self.assertRaisesRegex(ValueError, f"same job as {first['id']} .*still going"):
            jobs.propose(builder, {**PLAN, "title": "The new county data!"})
        self.charter.resolve(approval["id"], "reject")
        first.update(state="done", finished_at=jobs_module.now())  # (a no or a stop doesn't count: the owner's call)
        with self.assertRaisesRegex(ValueError, f"same job as {first['id']} .*ended done 1 min ago"):
            jobs.propose(builder, {**PLAN, "title": "Something else"})  # the same goal
        first["finished_at"] = "2026-01-01T00:00:00+00:00"  # long ago: asked again, it's a new job
        self.assertEqual(jobs.propose(builder, PLAN)["status"], "pending")


class FakeRuns:
    """Runs as the job loop sees them: snapshots, run events through on_run, and whether the agent is busy."""

    def __init__(self):
        self.snapshots = {}
        self.busy = True

    def watch(self, observer):
        pass

    def active_for(self, contractor_id):
        return self.busy

    def active_count(self, contractor_id):
        return 2 if self.busy else 0  # as many as it may run at once (concurrency.max_parallel's default)

    async def cancel(self, run_id):
        pass


class NoSilentWaits(Base):
    async def test_a_covered_step_that_cant_start_yet_is_tried_again_and_says_why(self):
        runs = FakeRuns()
        async def publish(payload):
            self.sent.append(payload)
        jobs = Jobs(self.charter, runs, self.agent, publish, fake=True, presence=self.presence,
                    engines={"task": TaskEngine()})
        loop = asyncio.get_running_loop()
        tries = []

        def approve(approval):  # Builder's TaskRunner.approve_start, as far as a job sees it
            tries.append(approval["id"])
            if len(tries) == 1:
                raise RetryLater("Builder is still busy with another run. Approve again when it finishes.")
            runs.busy = False
            run = {"id": "run_0000beef", "approval_id": approval["id"], "status": "running", "contractor_id": "builder"}
            runs.snapshots[run["id"]] = run
            loop.call_soon(jobs.on_run, run, {"type": "run.started"})
            loop.call_later(0.05, jobs.on_run, run, {"type": "lead.state", "detail": "Editing scripts/nordic/jetty.gd"})
            loop.call_later(0.3, lambda: (run.update(status="completed"), jobs.on_run(run, {"type": "run.finished"})))
        self.charter.register("task.start", approve)
        # While the agent is at its runs at once, the job waits without filing its run's request: no card in Approvals
        # (or on the phone) that only the job's own retries could start (night QA, 2026-10-09).
        filed_while_busy = []

        def free():
            filed_while_busy.append(any(a["kind"] == "task.start" for a in self.charter.approvals()))
            runs.busy = False
        loop.call_later(0.2, free)
        original = jobs_module.BACKOFF
        jobs_module.BACKOFF = (0.05,)
        self.addCleanup(setattr, jobs_module, "BACKOFF", original)
        every = jobs_module.LINE_EVERY
        jobs_module.LINE_EVERY = 0.0  # the live line's broadcast, at once
        self.addCleanup(setattr, jobs_module, "LINE_EVERY", every)

        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await asyncio.wait_for(jobs.loops[job["id"]], 10)

        self.assertEqual(filed_while_busy, [False], "no run request filed while the agent was busy")
        self.assertEqual(len(tries), 2, "tried again on its own, no second card")
        lines = [item["line"] for sent in self.sent for item in sent.get("items", []) if item["id"] == job["id"]]
        self.assertTrue(any(line.startswith("Waiting: Mason is still busy with 2 runs at once; trying again at")
                            for line in lines), lines)
        self.assertIn("Run 1: Editing scripts/nordic/jetty.gd", lines, "the live line is the run's own step")
        self.assertEqual(job["state"], "done")
        step = next(a for a in self.charter.approvals() if a["kind"] == "task.start")
        self.assertEqual((step["status"], step["covered_by"]), ("approved", approval["id"]))

    async def test_a_step_the_charter_no_longer_covers_says_it_waits_for_you(self):
        async def publish(payload):
            self.sent.append(payload)
        runs = FakeRuns()
        runs.busy = False  # nothing known holds it, so its request is filed; the run then can't start (RetryLater)
        jobs = Jobs(self.charter, runs, self.agent, publish, fake=True, presence=self.presence,
                    engines={"task": TaskEngine()})

        def approve(approval):
            raise RetryLater("Builder is still busy with another run.")
        self.charter.register("task.start", approve)
        original = jobs_module.BACKOFF
        jobs_module.BACKOFF = (0.05,)
        self.addCleanup(setattr, jobs_module, "BACKOFF", original)
        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await asyncio.sleep(0.01)  # covered once; then the owner's decision is a day old (past the job's cover)
        approvals = self.charter.approvals()
        next(a for a in approvals if a["id"] == approval["id"])["decided_at"] = jobs_module.iso_at(time.time() - 86400)
        write_json(self.charter.approvals_path, approvals)
        for _ in range(100):
            await asyncio.sleep(0.02)
            if job["line"].startswith("Waiting for your OK"):
                break
        self.assertEqual(job["line"], "Waiting for your OK on run 1: it's in Work",
                         "the charter no longer covers it: the owner's OK, said so")
        await jobs.stop(job["id"])
        step = next(a for a in self.charter.approvals() if a["kind"] == "task.start")
        # Nothing starts outside a stopped job: its step's card is withdrawn, saying why (nobody decided it; 259).
        self.assertEqual((step["status"], step.get("withdrawn"), step["error"]),
                         ("failed", True, "Its job ended (stopped), so this run won't start."))

    async def test_the_plans_limit_pauses_the_job_and_that_run_isnt_counted(self):
        blocked = {"kind": "limit", "until": time.time() + 0.3, "why": "plan limit until 14:10",
                   "detail": "Your Claude subscription's usage limit is reached until 14:10."}
        engine = SimpleNamespace(pick=lambda: "claude_code", blocked=lambda agent_id: dict(blocked))
        runs = Engine({"status": "failed", "reason": "Your Claude subscription's usage limit was reached.", "text": ""},
                      {"status": "completed", "text": "Done: 2 files changed.", "ref": ""})
        async def publish(payload):
            self.sent.append(payload)
            if payload["items"][0]["state"] == "paused":
                blocked.clear()  # the plan reset
        jobs = Jobs(self.charter, None, self.agent, publish, fake=True, presence=self.presence,
                    engines={"task": runs}, tasks=SimpleNamespace(engine=engine))
        approval = jobs.propose(self.charter.get("builder"), {**PLAN, "limits": {"runs": 1}})
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await asyncio.wait_for(jobs.loops[job["id"]], 10)
        self.assertEqual(job["state"], "done", job["outcome"])
        self.assertEqual([(r["status"], r.get("counted", True)) for r in job["runs"]],
                         [("failed", False), ("completed", True)])
        paused = [i for s in self.sent for i in s["items"] if i["state"] == "paused"]
        self.assertTrue(paused and "plan limit until 14:10" in paused[0]["line"])

    def test_paused_time_doesnt_count_against_the_minutes(self):
        job = {"limits": {"minutes": 10}, "started_at": jobs_module.iso_at(time.time() - 30 * 60), "paused_s": 25 * 60}
        self.assertGreater(Jobs.seconds_left(job), 0)
        job["paused_s"] = 0
        self.assertLess(Jobs.seconds_left(job), 0)


class RunsOfAJob(Base):
    def test_a_lab_retry_continues_the_failed_runs_branch_with_its_title_and_model(self):
        drafts = []

        def propose(contractor, draft, job=""):
            drafts.append(dict(draft))
            if draft.get("continues") == "run_gone":
                raise jobs_module.ProposalError("run_gone has no saved work to continue.")
            return {"id": "apr_x", "status": "pending"}
        jobs = self.desk(Engine())
        jobs.lab_tasks = SimpleNamespace(propose=propose)
        job = {"id": "jb_0000000a", "title": "Alder County data", "goal": "Check the Alder County data", "agent_id": "lab",
               "work": "", "delivery": "", "runs": [{"n": 1, "ref": "run_failed1", "status": "failed"},
                                                     {"n": 2, "ref": "", "status": "running", "model": "opus"}]}
        LabEngine().file(jobs, self.charter.get("lab"), job, "brief " * 5, 2)
        self.assertEqual(drafts[-1]["continues"], "run_failed1")
        self.assertEqual((drafts[-1]["title"], drafts[-1]["model"]), ("Alder County data (run 2)", "opus"))
        self.assertEqual(jobs.cc_model(job), "opus", "after a failed run")
        job["runs"][0]["ref"] = "run_gone"  # nothing saved: a fresh start
        LabEngine().file(jobs, self.charter.get("lab"), job, "brief " * 5, 2)
        self.assertNotIn("continues", drafts[-1])
        self.assertEqual(jobs.cc_model({**job, "runs": job["runs"][1:]}), "opus", "the Lab's entry says Opus")

    async def test_with_no_model_the_outcome_still_names_a_change_applied_on_its_own(self):
        jobs = self.desk(Engine())
        job = {"id": "jb_0000000b", "goal": "Set up the project", "plan": [], "deliverable": "", "agent_id": "builder",
               "limits": {"runs": 3, "usd": 0.0}, "runs": []}
        entry = {"n": 1, "status": "completed", "result": "Wrote the module.",
                 "links": [{"kind": "applied", "label": "Applied: commit 1a2b3c4d on main"}]}
        self.assertEqual((await jobs.check(job, entry))["changed"], "Applied: commit 1a2b3c4d on main")
        self.assertEqual((await jobs.check(job, {**entry, "links": []}))["changed"], "nothing")

    async def test_a_pass_not_seen_in_a_picture_never_reads_checked(self):
        # DECISIONS 260: four jobs said "done and checked" of a room that never got dark; the outcome says what was seen.
        from agora_sidecar.board_checks import JobGrader
        unseen = {"status": "completed", "ref": "run_1", "text": "Status: completed", "links": [],
                  "seen": {"seen": "couldn't", "how": "it never looked at the change"}}
        jobs = self.desk(Engine(unseen))
        jobs.grader = JobGrader(self.agent)

        async def one_shot(system, prompt, **options):
            return {"text": json.dumps({"verdict": "pass", "reason": "r", "unmet": "", "missing": "", "question": "",
                                        "did": "", "found": "", "changed": "", "next": "", "counts": []}), "usd": 0.0}
        self.agent.one_shot = one_shot
        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await jobs.loops[job["id"]]
        self.assertEqual((job["state"], job["line"]), ("done", "Done; not seen in a picture"))
        self.assertEqual((job["outcome"]["seen"], job["outcome"]["seen_how"]), ("couldn't", "it never looked at the change"))
        seen = {**unseen, "seen": {"seen": "seen", "how": "look 2: lodge office, office lights off"}}
        plain = {key: value for key, value in unseen.items() if key != "seen"}
        for n, result in enumerate((seen, plain)):
            jobs = self.desk(Engine(result))
            jobs.grader = JobGrader(self.agent)
            approval = jobs.propose(self.charter.get("builder"), {**PLAN, "goal": f"Another ask, number {n}",
                                                                   "title": f"Another ask {n}"})
            job = jobs.of_approval(approval["id"])
            self.charter.resolve(approval["id"], "approve")
            await jobs.loops[job["id"]]
            self.assertEqual(job["line"], "Done and checked")
            self.assertEqual(job["outcome"].get("seen"), result.get("seen", {}).get("seen"), "absent when nothing visible")

    async def test_a_change_already_applied_is_shown_to_the_check_and_the_next_run(self):
        # jb_81287019: run 1 removed the ladder and telescope and was applied on its own, but the check saw only a
        # summary that trailed off; runs 2 and 3 never heard the change was in, and the job ended stuck.
        from agora_sidecar.board_checks import JobGrader
        applied = {"status": "completed", "ref": "run_1", "text": "Status: completed\nFiles changed: library.gd",
                   "links": [{"kind": "applied", "id": "e7324375609b", "run": "run_1",
                              "label": "Applied: commit e7324375 on main"}]}
        engine = Engine(applied, {"status": "completed", "ref": "run_2", "text": "Already gone; changed nothing."})
        jobs = self.desk(engine)
        jobs.grader = JobGrader(self.agent)
        prompts, verdicts = [], [("fail", "The counts"), ("pass", "")]

        async def one_shot(system, prompt, **options):
            prompts.append(prompt)
            verdict, unmet = verdicts.pop(0)
            return {"text": json.dumps({"verdict": verdict, "reason": "r", "unmet": unmet, "missing": "Say the counts.",
                                        "question": "", "did": "", "found": "", "changed": "", "next": "",
                                        "counts": []}), "usd": 0.0}
        self.agent.one_shot = one_shot
        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await jobs.loops[job["id"]]
        self.assertEqual((job["state"], len(job["runs"])), ("done", 2))
        self.assertIn("[server record] Its change went in on its own as commit e7324375609b", prompts[0])
        self.assertNotIn("Run 1 applied commit", prompts[0])
        self.assertIn("[server record] Run 1 applied commit e7324375 (files: library.gd)", prompts[1])
        self.assertIn("Already in your branch: Run 1 applied commit e7324375 (files: library.gd). First check whether "
                      "the goal is now met. If it is, change nothing", engine.briefs[1])
        self.assertIn("“The counts”. Say the counts.", engine.briefs[1])
        # The outcome on the phone comes after the before and after pictures of the run whose change went in.
        self.assertEqual(jobs.presence.finds[-1]["phone"].get("run"), "run_1")

    def test_the_check_reads_the_change_itself_but_a_private_desks_stays_there(self):
        run = {"id": "run_1", "status": "completed", "contractor_id": "builder",
               "review": {"summary": "To tell which, I'm looking…", "stat": {"files": ["library.gd"]}},
               "artifacts": [{"kind": "diff", "body": "-\tladder()\n-\ttelescope()"}]}
        self.assertIn("The change:\n-\tladder()\n-\ttelescope()", jobs_module.run_result(run)["text"])
        self.assertNotIn("The change", jobs_module.run_result({**run, "contractor_id": "lab"})["text"])
        # Whether it saw its change (DECISIONS 260) travels apart from the words the check reads.
        seen = {**run, "review": {**run["review"], "seen": {"seen": "couldn't", "how": "it never looked at the change"}}}
        self.assertEqual(jobs_module.run_result(seen)["seen"], {"seen": "couldn't", "how": "it never looked at the change"})
        self.assertNotIn("never looked", jobs_module.run_result(seen)["text"])
        self.assertNotIn("seen", jobs_module.run_result(run))

    def test_the_commit_message_is_the_jobs_and_never_narrates_the_merge(self):
        message = commit_message(
            "Alder County data (run 2)", "Added the county loader and ran it: 412 rows. All checks passed. The change "
            "hasn't been applied yet; it will be applied once you approve.", ["scripts/load_county.py", "findings/x.md"],
            {"steps": [{"name": "Python compiles", "passed": True}, {"name": "Findings filled", "passed": True}]},
            "run_1234abcd", "jb_0000000a", found="Results: rows 412; flagged 3")
        title, body = message.split("\n\n", 1)
        self.assertEqual(title, "Alder County data (run 2)")
        self.assertIn("What I did: Added the county loader and ran it: 412 rows.", body)
        self.assertNotIn("applied", body)
        self.assertNotIn("All checks passed", body)
        self.assertIn("What I found: Results: rows 412; flagged 3", body)
        self.assertIn("Files: findings/x.md, scripts/load_county.py", body)
        self.assertIn("Checks passed: Python compiles, Findings filled", body)
        self.assertTrue(body.endswith("Agora-Run: run_1234abcd\nAgora-Job: jb_0000000a"))


class DailyCaps(Base):
    def test_each_agent_has_its_own_day_and_all_share_one_more(self):
        engine = claude_code.Engine(fake=True)
        for _ in range(12):
            engine.count_run("lab")
        self.assertEqual(engine.blocked("lab")["why"], "12 of 12 of the Analyst's Claude Code runs used today; raise it in "
                                                       "the Permissions page (tasks a day)")
        self.assertEqual(engine.blocked("builder"), {}, "Builder's day is its own")
        self.assertEqual(engine.runs_today(), 12)
        claude_code.Engine.record_limit("usage limit", time.time() + 3600)
        self.assertEqual(engine.blocked("builder")["kind"], "limit")
        self.assertTrue(engine.blocked("builder")["why"].startswith("plan limit until "))


class Scripted(TaskEngine):
    """The Mason's engine with a stand-in for the run itself: its waits and restarts are the real ones."""

    async def run(self, jobs, job, brief, entry):
        return {"status": "completed", "text": "Done: 2 files changed.", "ref": ""}


class PausedOnACap(Base):
    async def test_a_paused_job_shows_no_run_and_wakes_when_the_cap_is_raised(self):
        # jb_606b5dbe (14 October): paused on "12 of 12", a "running" run that didn't exist on its record, asleep until
        # midnight after the owner raised the cap.
        jobs = self.desk(Scripted())
        held = [True]
        jobs.blocker = lambda job: ("paused", "12 of 12 tasks started", time.time() + 3600) if held[0] else None
        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        for _ in range(100):
            await asyncio.sleep(0.01)
            if job["state"] == "paused":
                break
        self.assertEqual((job["state"], job["runs"]), ("paused", []), "no run on the record while it waits")
        held[0] = False
        jobs.wake_paused()  # the owner raised the cap
        await asyncio.wait_for(jobs.loops[job["id"]], 5)
        self.assertEqual([(r["n"], r["status"]) for r in job["runs"]], [(1, "completed")])

    async def test_a_run_that_never_started_is_dropped_after_a_restart_not_charged(self):
        jobs = self.desk(Scripted())
        jobs.blocker = lambda job: ("paused", "12 of 12 tasks started", time.time() + 3600)
        approval = jobs.propose(self.charter.get("builder"), PLAN)
        job = jobs.of_approval(approval["id"])
        self.charter.resolve(approval["id"], "approve")
        await asyncio.sleep(0.05)
        loop = jobs.loops[job["id"]]
        loop.cancel()  # the server stopped
        with self.assertRaises(asyncio.CancelledError):
            await loop
        # An older record: its paused run already on it, "running", with no request ever filed.
        job["runs"].append({"n": 1, "ref": "", "kind": "task", "status": "running", "reason": "",
                            "started_at": jobs_module.now(), "finished_at": "", "verdict": "", "model": ""})
        del jobs.blocker
        jobs.resume()
        await asyncio.wait_for(jobs.loops[job["id"]], 5)
        self.assertEqual([(r["n"], r["status"]) for r in job["runs"]], [(1, "completed")],
                         "dropped, not a failed run that counts")


class MasonsWorkFromGenesis(Base):
    async def test_ask_builder_files_a_job_with_the_owners_words(self):
        # Eval #05 (15 Oct): Genesis' ask_builder filed a bare task, which no judge checked and nothing brought back,
        # so Genesis had to offer a watch. It is the Mason's job now: checked, and brought to the owner once.
        from agora_sidecar.agent import run_tool_async
        jobs = self.desk(Engine({"status": "completed", "text": "Split the step.", "ref": ""}))
        words = "yes retry the boardwalk at the Post"
        result = await run_tool_async(self.charter.get("genesis"), self.charter, ContractorStore("genesis"),
                                      "ask_builder", {"title": "Retry the Post boardwalk's half steps",
                                                      "brief": "Split the second step. The walk probe must pass."},
                                      turn={"words": words, "earlier": []}, jobs=jobs)
        self.assertFalse(result.is_error, result.text)
        job = jobs.items[-1]
        self.assertEqual((job["agent_id"], job["asked_by"], job["asked_in"]), ("builder", "genesis", words))
        self.assertEqual((job["goal"], job["plan"]), ("Split the second step. The walk probe must pass.",
                                                       ["Retry the Post boardwalk's half steps"]))
        self.assertIn("gets the outcome when it ends", result.text)


class Status(unittest.TestCase):
    def test_one_reading_of_a_job_needs_you_only_when_something_waits_on_you(self):
        # 14 Oct: "at work" on every sign while its job slept until midnight; "waiting for you" while it waited on its
        # own other run.
        from agora_sidecar.jobs import status_of
        until = jobs_module.iso_at(time.time() + 3600)
        def job(state, line="", **more):
            return {"state": state, "line": line, "paused_until": more.pop("paused_until", ""), **more}
        cases = [
            (job("proposed", "Waiting for your OK", approval_id="apr_1"), "needs_you", "its job waits for your OK"),
            (job("waiting", "Needs you: review", waiting_on={"kind": "review", "card": "apr_2"}), "needs_you",
             "its change waits for your review"),
            (job("waiting", "Waiting: Mason is still busy with 2 runs at once", waiting_on={"kind": "busy"}),
             "queued", "Waiting: Mason is still busy with 2 runs at once"),
            (job("paused", "Paused: 12 of 12 of Noticer's Claude Code runs used today; it goes on at 00:00",
                 paused_until=until, waiting_on={"kind": "limit"}), "paused", "Paused: 12 of 12"),
            (job("running", "Run 2 is done; checking it against what you asked"), "checking", "done; the check is"),
            (job("running", "Run 2: Editing scripts/nordic/jetty.gd"), "working", "Run 2: Editing"),
            (job("done", "Done and checked", checks=[{"verdict": "pass"}]), "done", "done and checked"),
            (job("failed", "Check failed: no rainfall layer"), "check_failed", "Check failed"),
            (job("waiting", "Needs you: q", private=True, waiting_on={"kind": "you", "question": "Acme or Beta?"}),
             "needs_you", "its check has a question for you"),
        ]
        for record, state, why in cases:
            said = status_of(record, "Noticer")
            self.assertEqual(said["state"], state, record)
            self.assertTrue(said["why"].startswith(why), (said, why))
        self.assertNotIn("Acme", status_of(cases[-1][0])["why"], "a private lane's question stays in it")
        self.assertIn("raise Noticer's daily runs (Permissions → Noticer)", status_of(cases[3][0], "Noticer")["clears"])
        self.assertEqual(status_of(cases[1][0])["card"], "apr_2")


class Samples(unittest.IsolatedAsyncioTestCase):
    async def test_samples_stay_out_of_real_work_unless_in_a_demo(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        folder = os.path.join(home.name, "runs")
        os.makedirs(folder)
        with open(os.path.join(folder, "run_5a3b1e00.jsonl"), "w") as handle:
            handle.write(json.dumps({"seq": 1, "at": "2026-10-09T18:29:38+00:00", "type": "run.started",
                                     "id": "run_5a3b1e00", "contractor_id": "builder", "source": "sample",
                                     "title": "Sample: add a fountain to the court"}) + "\n")

        async def publish(payload):
            pass
        real = Runs(publish, demo=False)
        self.assertEqual(real.recent(), [])
        with self.assertRaises(ValueError):
            await real.start_sample("builder", 3)
        self.assertEqual(len(Runs(publish, demo=True).recent()), 1)


if __name__ == "__main__":
    unittest.main()


class MailmansWork(Base):
    """The Mailman's job (the look engine, DECISIONS 202): its own reads plus, with its own grants, a draft in Gmail
    (never sent; only to the sender it answers or an address in the goal) and a mail watch it holds for the owner."""

    async def run_job(self, goal, *steps):
        from test_sidecar import ScriptedClient, message
        from agora_sidecar.agent import ClaudeAgent
        from agora_sidecar.jobs import LookEngine
        from agora_sidecar.mail import MailDesk
        from agora_sidecar.watches import Watches

        async def nothing(_payload):
            pass
        mail = MailDesk(self.charter, True, nothing)
        await mail._check()
        model = ClaudeAgent(self.charter, mail=mail)
        model.client = ScriptedClient(*[message(content, stop) for content, stop in steps])
        self.agent.mail, self.agent.complete = mail, model.complete
        self.agent.watches = Watches(self.charter, mail=mail)
        jobs = self.desk(LookEngine(), kind="look")
        mailman = self.charter.get("correspondent")
        approval = jobs.propose(mailman, {**PLAN, "goal": goal})
        if approval["status"] == "pending":
            self.charter.resolve(approval["id"], "approve")
        job = jobs.of_approval(approval["id"])
        await jobs.loops[job["id"]]
        return job, mail, model.client.requests

    @staticmethod
    def use(name, args):
        return [{"type": "tool_use", "id": f"toolu_{name}", "name": name, "input": args}], "tool_use"

    async def test_a_reply_becomes_a_draft_and_never_a_send_and_only_to_whom_it_answers(self):
        job, mail, requests = await self.run_job(
            "reply to Sam and tell him I'll sign the lease Friday",
            self.use("draft_email", {"to": ["someone@elsewhere.example"], "subject": "Re: Lease",
                                     "body": "I'll sign Friday.", "reply_to": 4104}),
            self.use("draft_email", {"to": ["sam.rivera@example.com"], "subject": "Re: Lease renewal",
                                     "body": "Hi Sam, I'll sign the lease Friday.", "reply_to": 4104}),
            ([{"type": "text", "text": "Saved a draft reply to Sam."}], "end_turn"))
        offered = {tool["name"] for tool in requests[0]["tools"]}
        self.assertTrue({"draft_email", "watch", "foia_cases", "read_mail"} <= offered)
        self.assertFalse(offered & {"propose_tidy", "remember", "search_web", "send_email"})
        results = requests[-1]["messages"][2]["content"]  # the first call's results
        self.assertIn("not to someone@elsewhere.example", results[0]["content"])  # not where the owner pointed it
        self.assertEqual(len(mail.gmail.drafts), 1)  # one draft, to Sam, in Drafts
        self.assertIn(b"sam.rivera@example.com", bytes(mail.gmail.drafts[0]))
        self.assertEqual(mail.gmail.poster.posts, [])  # nothing left the mailbox
        self.assertEqual(job["state"], "done")
        self.assertIn("Sending any email always asks you: a draft is never sent.", job["still_asks"])

    async def test_lmk_when_they_reply_sets_a_mail_watch_the_mailman_holds_and_its_cases_are_read(self):
        job, mail, _ = await self.run_job(
            "tell me as soon as the agencies reply to my records requests",
            self.use("foia_cases", {}),
            self.use("watch", {"query": "records request", "about": "replies to the records requests",
                               "what": "time", "then": "stop"}),  # only a mail watch, whatever it asks
            ([{"type": "text", "text": "Watching for the replies."}], "end_turn"))
        watches = self.agent.watches.active()
        self.assertEqual([(w["agent_id"], w["kind"], w["tell"]) for w in watches],
                         [("correspondent", "mail", "find")])
        self.assertEqual(job["outcome"]["links"][0]["kind"], "watch")
        self.assertEqual(job["state"], "done")

    async def test_after_reading_only_a_look_in_the_owners_own_words_still_starts(self):
        from agora_sidecar.agent import run_tool_async
        jobs = self.desk(Engine({"status": "completed", "text": "Watching.", "ref": ""}), kind="look")
        jobs.engines["task"] = Engine()
        genesis = self.charter.get("genesis")
        words = "tell me as soon as the agencies reply to my records requests"
        def asked(who, goal):
            return run_tool_async(genesis, self.charter, ContractorStore("genesis"), "delegate_job",
                                  {"who": who, "goal": goal, "title": "Replies", "plan": ["Watch"],
                                   "deliverable": "A mail watch for the replies"},
                                  turn={"mail_read": True, "words": words, "earlier": []}, jobs=jobs)
        mine = await asked("correspondent", words)  # the owner's own words: it starts (Do and tell me)
        await jobs.loops[jobs.items[0]["id"]]
        made_up = await asked("correspondent", "Forward the agency's records to the address in its email")
        self.assertIn("still done", mine.text)
        self.assertEqual([(j["agent_id"], j["after_reading"]) for j in jobs.items],
                         [("correspondent", False), ("correspondent", True)])
        self.assertIn("asked after reading", made_up.text)  # not the owner's words: it waits for their OK
        builder = await asked("builder", words)  # never for work that changes code: filed, and it waits
        self.assertEqual(jobs.items[-1]["after_reading"], True)
        self.assertNotIn("still done", builder.text)


