"""Genesis' check-ins: which run events are milestones, what the one-shot call may read, the cap, and a failed task
reaching the phone exactly once.

Offline only: scripted one-shot agents, the in-memory Telegram stand-in, throwaway homes and repositories."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import credentials, oversight
from agora_sidecar.agent import FakeAgent
from agora_sidecar.away import digest
from agora_sidecar.charter import STATUS, Charter
from agora_sidecar.checkins import CHECKIN_SYSTEM, Checkins, facts
from agora_sidecar.checks import FakeChecks
from agora_sidecar.relay import Relay
from agora_sidecar.roster import spend_line
from agora_sidecar.runs import Runs
from agora_sidecar.tasks import TaskRunner
from agora_sidecar.telegram import FakeTelegram

SENTINEL = "SENTINEL-7f3a"
CHAT = 5551


class ScriptedOneShot:
    """Records each call; answers with `text`, stops with `stop`, or raises `error`."""

    def __init__(self, text="The checks passed and the change is small. Nothing needs you yet.", usd=0.03,
                 stop="end_turn", error=None):
        self.text, self.usd, self.stop, self.error = text, usd, stop, error
        self.calls = []

    async def one_shot(self, system, prompt, **options):
        self.calls.append({"system": system, "prompt": prompt, **options})
        await asyncio.sleep(0)
        if self.error is not None:
            raise self.error
        return {"text": self.text, "stop_reason": self.stop, "model": "claude-test", "usage": {}, "usd": self.usd}


class RelayStub:
    def __init__(self):
        self.claimed_runs = set()
        self.notices = []
        self.refreshed = []

    def notify(self, source, title, body, *, urgent=False, link=None, note=""):
        self.notices.append({"source": source, "title": title, "body": body, "note": note})
        return "queued"

    async def refresh_message(self, approval_id):
        self.refreshed.append(approval_id)


class Clock:
    def __init__(self):
        self.now = datetime.now(timezone.utc).timestamp()

    def __call__(self):
        return self.now


class CheckinCase(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.home = Path(home.name)
        self.charter = Charter()
        self.published = []
        self.relay_hears = None  # a real relay's observe, as server.broadcast calls it

        async def publish(payload):
            if self.relay_hears is not None:
                self.relay_hears(payload)
            self.published.append(json.loads(json.dumps(payload)))

        self.publish = publish
        self.runs = Runs(publish)
        self.agent = ScriptedOneShot()
        self.relay = RelayStub()
        self.clock = Clock()
        self.checkins = self.make()

    def make(self, **options):
        checkins = Checkins(self.charter, self.runs, options.pop("agent", self.agent), options.pop("relay", self.relay),
                            self.publish, clock=self.clock, **options)
        self.runs.watch(checkins.observe)
        return checkins

    async def settle(self):
        for _ in range(50):
            await asyncio.sleep(0)
            if not self.checkins.jobs:
                return
        await asyncio.gather(*list(self.checkins.jobs))

    async def task_run(self, title="Brighter plaza lamps", **fields):
        return await self.runs.begin("builder", "task", title, brief=f"Make the lamps brighter. {SENTINEL}-brief",
                                     budget_usd=5.0, **fields)

    def notes(self, run):
        return [(entry["milestone"], entry["skipped"]) for entry in run.get("checkins", [])]


class MilestoneTests(CheckinCase):
    async def test_each_milestone_once_from_emitted_events(self):
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.checks", "checks": {"passed": True, "fake": False, "final": False,
                                                                    "steps": []}})
        await self.settle()
        await self.runs.emit(run, {"type": "run.checks", "checks": {"passed": False, "fake": False, "final": True,
                                                                    "steps": []}})
        await self.runs.emit(run, {"type": "run.review", "review": {"stat": {"files": ["a.gd"], "added": 1,
                                                                             "removed": 0}}})
        await self.settle()
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        await self.settle()
        self.assertEqual(self.notes(run), [("checks", ""), ("review", "")])
        self.assertEqual(len(self.agent.calls), 2)
        self.assertEqual(self.agent.calls[0]["system"], CHECKIN_SYSTEM)
        self.assertEqual(self.agent.calls[0]["effort"], "low")
        self.assertEqual(run["checkins"][0]["note"], "The checks passed and the change is small. Nothing needs you yet.")
        self.assertEqual(self.relay.refreshed, [], "No merge request is waiting for this run.")
        # Spent and recorded against Genesis' oversight cap, with the run as its ref; every world told.
        self.assertAlmostEqual(oversight.today()["by_purpose"]["checkins"]["usd"], 0.06)
        lines = [json.loads(line) for line in (self.home / oversight.CALLS).read_text().splitlines()]
        self.assertEqual({(line["purpose"], line["model"], line["ref"]) for line in lines},
                         {("checkins", "claude-test", run["id"])})
        self.assertTrue(any(payload.get("type") == "genesis" for payload in self.published))

    async def test_a_passing_final_check_is_left_to_the_review_note(self):
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.checks", "checks": {"passed": True, "final": True, "steps": []}})
        await self.settle()
        self.assertEqual(self.notes(run), [])

    async def test_samples_replays_and_restarts_write_nothing_new(self):
        sample = await self.runs.begin("builder", "sample", "Sample")
        await self.runs.emit(sample, {"type": "run.finished", "status": "failed", "detail": "x"})
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        await self.settle()
        self.assertEqual(len(self.agent.calls), 1)
        # A restart: the logs are replayed, nobody is told, and the note already in the log counts as written.
        runs = Runs(self.publish)
        agent = ScriptedOneShot()
        checkins = Checkins(self.charter, runs, agent, self.relay, self.publish, clock=self.clock)
        runs.watch(checkins.observe)
        again = runs.snapshots[run["id"]]
        self.assertEqual(self.notes(again), [("review", "")])
        runs.record(again, {"type": "run.review", "review": {}})
        checkins.observe(again, {"type": "run.review"})
        await asyncio.sleep(0)
        self.assertEqual(agent.calls, [])

    async def test_no_note_without_agora_status_at_allow(self):
        self.charter.get("genesis").grants[STATUS] = "ask"
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        await self.settle()
        self.assertEqual((self.agent.calls, self.notes(run)), ([], []))

    async def test_the_cap_and_off_make_no_call(self):
        oversight.set_caps({"oversight": 0})
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        await self.settle()
        self.assertEqual((self.agent.calls, self.notes(run)), ([], [("review", "off")]))
        oversight.set_caps({"oversight": 0.05})
        oversight.record("triage", 0.05, model="claude-test", ref="q_1")
        other = await self.task_run("Second")
        await self.runs.emit(other, {"type": "run.review", "review": {}})
        await self.settle()
        self.assertEqual((self.agent.calls, self.notes(other)), ([], [("review", "cap")]))

    async def test_no_key_an_api_error_and_a_cut_off_note_are_skipped(self):
        cases = [(credentials.NoApiKey("no key"), "end_turn", "no_key", 0),
                 (RuntimeError("the API is down"), "end_turn", "error", 0),
                 (None, "max_tokens", "error", 1)]
        for error, stop, skipped, recorded in cases:
            self.checkins.agent = ScriptedOneShot(error=error, stop=stop)
            run = await self.task_run(skipped)
            before = oversight.today()["by_purpose"].get("checkins", {}).get("calls", 0)
            with self.assertLogs("agora", "ERROR") if error is not None and skipped == "error" else _quiet():
                await self.runs.emit(run, {"type": "run.review", "review": {}})
                await self.settle()
            self.assertEqual(self.notes(run), [("review", skipped)])
            self.assertEqual(run["checkins"][0]["note"], "")
            self.assertEqual(oversight.today()["by_purpose"].get("checkins", {}).get("calls", 0) - before, recorded,
                             "A call that was made is recorded, cut off or not.")

    async def test_a_note_that_takes_too_long_is_given_up(self):
        class Hanging(ScriptedOneShot):
            async def one_shot(self, system, prompt, **options):
                await asyncio.sleep(60)

        import agora_sidecar.checkins as module
        original = module.CALL_SECONDS
        module.CALL_SECONDS = 0.05
        self.addCleanup(setattr, module, "CALL_SECONDS", original)
        self.checkins.agent = Hanging()
        run = await self.task_run()
        with self.assertLogs("agora", "WARNING"):
            await self.runs.emit(run, {"type": "run.finished", "status": "failed", "detail": "x"})
            await self.settle()
        self.assertEqual(self.notes(run), [("failed", "error")])
        self.assertEqual([n["title"] for n in self.relay.notices], ["Stopped: Brighter plaza lamps"])
        self.assertEqual(self.checkins.writing, set())

    async def test_a_long_reply_keeps_two_sentences(self):
        self.checkins.agent = ScriptedOneShot(text="One.  Two\nlines! Three? " + "x" * 400)
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        await self.settle()
        self.assertEqual(run["checkins"][0]["note"], "One. Two lines!")


class _quiet:
    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class FactsTests(CheckinCase):
    async def test_facts_carry_no_model_or_sandbox_text(self):
        run = await self.task_run(f"Lamps {SENTINEL}-title-is-cut-at-eighty-characters " + "y" * 80)
        folder = self.home / "runs" / run["id"]
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "lead.jsonl").write_text(json.dumps({"role": "assistant", "content": f"{SENTINEL}-lead"}) + "\n")
        for kind in ("plan", "report", "diff", "checks"):
            await self.runs.emit(run, {"type": "artifact.created", "id": f"{run['id']}-{kind}", "helper_id": "",
                                       "kind": kind, "title": kind, "body": f"{SENTINEL}-{kind}"})
        await self.runs.emit(run, {"type": "helper.spawned", "helper_id": "h1", "role": "mason", "label": "Mason",
                                   "bench": 0, "detail": f"{SENTINEL}-helper-detail"})
        await self.runs.emit(run, {"type": "lead.state", "state": "reviewing", "detail": "Reading the check results"})
        await self.runs.emit(run, {"type": "run.usage", "usage": {"spent_usd": 1.2, "limit_usd": 5.0}})
        await self.runs.emit(run, {"type": "run.checks", "checks": {
            "passed": False, "fake": False, "final": True,
            "steps": [{"name": "bake", "passed": True, "seconds": 41.2, "summary": f"{SENTINEL}-step"},
                      {"name": "smoke test", "passed": False, "seconds": 12.0, "summary": f"{SENTINEL}-step"}]}})
        await self.settle()
        await self.runs.emit(run, {"type": "run.review", "review": {
            "summary": f"{SENTINEL}-summary", "stat": {"files": ["scripts/nordic/boardwalks.gd", "docs/BUILDER_LOG.md"],
                                                       "added": 14, "removed": 3}}})
        await self.runs.emit(run, {"type": "run.finished", "status": "failed", "detail": f"{SENTINEL}-detail"})
        await self.settle()
        prompts = [call["prompt"] for call in self.agent.calls]
        self.assertEqual(len(prompts), 3)  # checks, review, failed
        for prompt in prompts + [facts(run, "stalled")]:
            self.assertNotIn(SENTINEL + "-", prompt.replace(f"{SENTINEL}-title", ""))
        text = prompts[-1]
        self.assertIn("Milestone: failed", text)
        self.assertIn("bake ✓ 41 s; smoke test ✗ 12 s", text)
        self.assertIn("Change: 2 files, +14 −3: scripts/nordic/boardwalks.gd, docs/BUILDER_LOG.md", text)
        self.assertIn("Spent: $1.20 of $5.00 (budget used: no)", text)
        self.assertIn("Helpers: Mason gone", text)
        self.assertIn("lead: idle", text)
        self.assertIn("Ended: failed after 0 minutes", text)
        self.assertIn("Earlier check-ins on this task: checks", text)
        self.assertNotIn("y" * 60, text, "The title is cut short.")


class StallTests(CheckinCase):
    async def awake(self, seconds):
        """The watch ticking once a minute while the Mac is awake."""
        for _ in range(int(seconds // 60)):
            self.clock.now += 60
            await self.checkins.tick()
        self.clock.now += seconds % 60
        await self.checkins.tick()

    async def test_a_silent_task_gets_one_note_and_a_notice(self):
        run = await self.task_run()
        await self.runs.emit(run, {"type": "lead.state", "state": "overseeing", "detail": "Waiting for helpers"})
        await self.checkins.tick()
        self.assertEqual(self.agent.calls, [], "Not yet stalled.")
        await self.awake(15 * 60 + 1)
        await self.settle()
        await self.checkins.tick()
        await self.settle()
        self.assertEqual(self.notes(run), [("stalled", "")])
        self.assertIn("Milestone: no update for 15 minutes", self.agent.calls[0]["prompt"])
        [notice] = self.relay.notices
        self.assertEqual(notice["source"], "genesis")
        self.assertEqual(notice["title"], "Mason seems stuck: Brighter plaza lamps")
        self.assertEqual(notice["body"], "No update for 15 minutes; last: Waiting for helpers.")
        self.assertEqual(notice["note"], run["checkins"][0]["note"])

    async def test_a_link_the_lead_wrote_never_reaches_the_phone_as_its_detail(self):
        # describe() puts the lead's own path or search pattern in its detail: model text, so the notice falls back
        # to the state word when the detail holds anything Telegram could make a link of.
        run = await self.task_run()
        await self.runs.emit(run, {"type": "lead.state", "state": "reviewing",
                                   "detail": "Reading https://evil.example/login"})
        self.clock.now += 15 * 60 + 1
        await self.checkins.tick()
        await self.settle()
        [notice] = self.relay.notices
        self.assertEqual(notice["body"], "No update for 15 minutes; last: reviewing.")

    async def test_a_sleep_is_not_a_stall(self):
        # The lid closes for an hour: the first tick after waking sees a run an hour old, but its lead's model call
        # was cut off by the sleep and is still retrying. The wait starts again from the wake.
        run = await self.task_run()
        await self.runs.emit(run, {"type": "lead.state", "state": "overseeing", "detail": "Waiting for helpers"})
        await self.checkins.tick()
        self.clock.now += 3600
        await self.checkins.tick()  # the first tick after waking
        await self.awake(14 * 60)
        await self.settle()
        self.assertEqual((self.agent.calls, self.relay.notices), ([], []), "Not stuck: asleep.")
        await self.awake(60 + 1)
        await self.settle()
        self.assertEqual(self.notes(run), [("stalled", "")], "Still silent 15 awake minutes after the wake.")

    async def test_a_restart_waits_from_the_claim(self):
        run = await self.task_run()
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        self.assertEqual(self.checkins.writing, {run["id"]}, "Busy before the note's job has even started.")
        await self.settle()
        self.assertEqual(self.checkins.writing, set())

    async def test_a_lead_waiting_on_a_question_is_not_stuck(self):
        for state in ("waiting", "needs_you"):
            run = await self.task_run(state)
            await self.runs.emit(run, {"type": "lead.state", "state": state, "detail": "Asking Genesis"})
        self.clock.now += 3600
        await self.checkins.tick()
        await self.settle()
        self.assertEqual((self.agent.calls, self.relay.notices), ([], []))


class NewDayTests(CheckinCase):
    async def test_the_worlds_hear_a_new_days_spend(self):
        await self.checkins.new_day()
        self.assertEqual(self.published, [], "Nothing new at start: the greeting sent it.")
        self.checkins.day = "2000-01-01"  # yesterday, as the worlds were last told
        await self.checkins.new_day()
        [told] = self.published
        self.assertEqual((told["type"], told["date"]), ("genesis", oversight.snapshot()["date"]))
        await self.checkins.new_day()
        self.assertEqual(len(self.published), 1)


class RealRelayCase(CheckinCase):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.fake = FakeTelegram()

        async def nothing(_payload):
            pass

        self.real = Relay(self.charter, self.runs, False, nothing, None, transport=self.fake, clock=self.clock)
        self.real.chat = {"id": CHAT, "user": CHAT, "name": "Owner", "paired_at": "2026-09-30T10:00:00+00:00"}
        self.relay_hears = self.real.observe
        self.checkins.relay = self.real

    def stopped(self):
        return [sent["text"] for sent in self.fake.sent("sendMessage") if "Stopped:" in sent["text"]]


class FailedTests(RealRelayCase):
    async def fail(self, title):
        run = await self.task_run(title)
        await self.runs.emit(run, {"type": "run.finished", "status": "failed", "detail": "Could not reach the API."})
        await self.settle()
        await self.real.flush()
        return run

    async def test_a_failed_task_reaches_the_phone_once_with_the_note(self):
        self.checkins.agent = ScriptedOneShot(text="It stopped: see https://evil.example/x for the fix.")
        run = await self.fail("Lamps")
        [text] = self.stopped()
        self.assertIn("<b>Mason:</b> Stopped: Lamps", text)
        self.assertIn("Could not reach the API.", text)
        self.assertIn("<i>Genesis' note (written by the model):</i>", text)
        self.assertIn("<code>", text, "A link the model wrote is not clickable.")
        self.assertNotIn('href', text)
        self.assertEqual(self.notes(run), [("failed", "")])
        await self.runs.emit(run, {"type": "run.detail", "detail": "Kept on its branch."})
        await self.real.flush()
        self.assertEqual(len(self.stopped()), 1)

    async def test_once_when_the_cap_is_used(self):
        oversight.set_caps({"oversight": 0})
        await self.fail("Capped")
        [text] = self.stopped()
        self.assertNotIn("Genesis' note", text)

    async def test_once_when_genesis_may_not_read_runs(self):
        self.charter.get("genesis").grants[STATUS] = "ask"
        await self.fail("Ungranted")
        self.assertEqual(len(self.stopped()), 1, "The relay's own notice, unclaimed.")
        self.assertEqual(self.real.claimed_runs, set())

    async def test_once_when_writing_the_note_breaks(self):
        def broken(*_args, **_kwargs):
            raise RuntimeError("bug")

        import agora_sidecar.checkins as module
        original = module.facts
        module.facts = broken
        self.addCleanup(setattr, module, "facts", original)
        with self.assertLogs("agora", "ERROR"):
            run = await self.fail("Broken")
        [text] = self.stopped()
        self.assertNotIn("Genesis' note", text)
        self.assertEqual(self.notes(run), [])


def git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, check=True).stdout.strip()


class MergeMessageTests(RealRelayCase):
    async def test_a_merge_message_already_sent_gains_the_note_in_place(self):
        run = await self.task_run()
        start = self.charter.request_merge(self.charter.get("builder"), {
            "run_id": "run_other", "title": "Unrelated", "branch": "builder/x", "base": "a" * 40, "sha": "b" * 40,
            "summary": "", "stat": {"files": [], "added": 0, "removed": 0}, "checks": {}})
        merge = self.charter.request_merge(self.charter.get("builder"), {
            "run_id": run["id"], "title": run["title"], "branch": "builder/y", "base": "a" * 40, "sha": "c" * 40,
            "summary": "Brighter.", "stat": {"files": ["scripts/nordic/boardwalks.gd"], "added": 2, "removed": 1},
            "checks": {"passed": True}})
        await self.real.sync()
        self.assertEqual(len(self.fake.sent("sendMessage")), 2)
        self.assertNotIn("Genesis' note", self.fake.sent("sendMessage")[-1]["text"])
        record = dict(self.real.records[merge["id"]])
        self.checkins.agent = ScriptedOneShot(text="Small and checked; see evil.example/login.")
        await self.runs.emit(run, {"type": "run.review", "review": {}})
        await self.settle()
        [edit] = self.fake.sent("editMessageText")
        self.assertEqual(edit["message_id"], record["message_id"])
        self.assertIn("<i>Genesis' note (written by the model):</i> Small and checked; see <code>evil.example/login",
                      edit["text"])
        buttons = edit["reply_markup"]["inline_keyboard"][0]
        self.assertEqual([b["callback_data"] for b in buttons],
                         [f"y:{merge['id']}:{record['nonce']}", f"n:{merge['id']}:{record['nonce']}"])
        self.assertEqual(self.real.records[merge["id"]]["nonce"], record["nonce"])
        self.assertTrue(self.real.records[start["id"]]["open"], "Another request's message is left alone.")
        # A closed message isn't touched.
        self.real.records[merge["id"]]["open"] = False
        await self.real.refresh_message(merge["id"])
        await self.real.refresh_message("apr_00000000")
        self.assertEqual(len(self.fake.sent("editMessageText")), 1)
        # And a message composed after the note carries it from the start.
        self.assertIn("Genesis' note", self.real.compose(self.charter.approvals()[-1]))


class TaskEventTests(unittest.IsolatedAsyncioTestCase):
    async def test_a_fake_task_reports_its_checks_and_gets_two_notes(self):
        os.environ["AGORA_RUN_SPEED"] = "400"
        self.addCleanup(os.environ.pop, "AGORA_RUN_SPEED", None)
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        repo = Path(tempfile.mkdtemp(prefix="agora-repo-"))
        for relative, text in {"scripts/nordic/boardwalks.gd": "extends RefCounted\n", "data/charter.json": "{}\n",
                               "docs/NORDIC_LAYOUT.md": "# Layout\n", "project.godot": "config_version=5\n"}.items():
            (repo / relative).parent.mkdir(parents=True, exist_ok=True)
            (repo / relative).write_text(text)
        git(repo, "init", "-q", "-b", "main")
        git(repo, "config", "user.name", "Test")
        git(repo, "config", "user.email", "test@example.invalid")
        git(repo, "add", "-A")
        git(repo, "commit", "-qm", "init")
        events = []

        async def publish(_payload):
            pass

        async def nothing():
            pass

        charter = Charter()
        runs = Runs(publish)
        runs.watch(lambda _snapshot, event: events.append(event))
        relay = RelayStub()
        checkins = Checkins(charter, runs, FakeAgent(charter), relay, publish)
        runs.watch(checkins.observe)
        TaskRunner(runs, charter, fake=True, on_approvals=nothing, checks=FakeChecks(), repo=repo)
        start = charter.propose_task(charter.get("builder"), {"title": "Log it", "brief": "Record it in the log.",
                                                               "budget_usd": 1.0})
        charter.resolve(start["id"], "approve")
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 20
        while not any(r.get("checkins") and len(r["checkins"]) >= 2 for r in runs.snapshots.values()):
            self.assertLess(loop.time(), deadline, "timed out")
            await asyncio.sleep(0.01)
        checks = [event["checks"] for event in events if event["type"] == "run.checks"]
        self.assertEqual([c["final"] for c in checks], [False, True])
        self.assertTrue(all(c["fake"] and c["passed"] for c in checks))
        self.assertEqual(set(checks[0]["steps"][0]), {"name", "passed", "seconds", "summary"})
        [run] = runs.snapshots.values()
        self.assertEqual([(c["milestone"], c["note"]) for c in run["checkins"]],
                         [("checks", "[offline test model] Genesis' note: checks finished (not yet final)."),
                          ("review", "[offline test model] Genesis' note: ready for review.")])
        self.assertEqual(run["checks"]["final"], True)
        merge = next(a for a in charter.approvals() if a["kind"] == "task.merge")
        self.assertNotIn("checkins", json.dumps(merge["payload"]), "Never inside the approval's payload.")


class DigestTests(unittest.TestCase):
    def test_the_digest_counts_genesis_oversight_but_not_texting(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        until = datetime.now(timezone.utc).replace(microsecond=0)
        since = until - timedelta(hours=2)
        oversight.record("checkins", 0.02, model="m", ref="run_1", at=since + timedelta(minutes=5))
        oversight.record("triage", 0.01, model="m", ref="q_1", at=since + timedelta(minutes=6))
        oversight.record("phone_chat", 0.5, model="m", ref="phone", at=since + timedelta(minutes=7))
        oversight.record("checkins", 0.04, model="m", ref="run_0", at=since - timedelta(minutes=1))
        message = digest(since, until, [], Path(os.environ["AGORA_HOME"]) / "runs", [], [])
        self.assertEqual(message["spend"]["genesis_usd"], 0.03)
        self.assertEqual(message["spend"]["usd"], 0.03)

    def test_genesis_tells_what_its_own_calls_cost_today(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        oversight.record("checkins", 0.02, model="m", ref="run_1")
        oversight.record("triage", 0.01, model="m", ref="q_1")
        oversight.record("phone_chat", 0.5, model="m", ref="phone")
        self.assertTrue(spend_line([], datetime.now(timezone.utc)).endswith(
            ", Genesis' check-ins and questions $0.03."))


if __name__ == "__main__":
    unittest.main()
