"""Genesis asks Builder for work on the user's behalf: Builder's own request, marked as asked by Genesis, that follows
Builder's own level (DECISIONS 168: at Do and tell me it starts, at Do with my OK it waits for the user, and from a turn
that read other people's words it always waits) and counts against Builder's limits; approving it checks again that
Genesis may still ask.

No network: the offline agent, an in-memory Telegram, and a throwaway AGORA_HOME per test."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar.agent import FakeAgent, capability_brief, context_message, run_tool, tools_for
from agora_sidecar.charter import Charter, ProposalError
from agora_sidecar.relay import Relay
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore
from agora_sidecar.tasks import TaskRun, TaskRunner
from agora_sidecar.telegram import FakeTelegram

ASK = {"title": "Tidy the docs folder", "brief": "Group the docs by topic and fix links between them; nothing else.",
       "budget_usd": 1.0}


class DelegationTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.home = Path(home.name)
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # most of these are about a request that waits
        self.genesis = self.charter.get("genesis")
        self.builder = self.charter.get("builder")

    def ask(self, args=None, who=None, tainted=False):
        return run_tool(who or self.genesis, self.charter, ContractorStore((who or self.genesis).id), "ask_builder",
                        dict(args or ASK), tainted=tainted)

    def pending_starts(self):
        return [a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "pending"]

    async def test_genesis_files_builders_own_request_marked_as_asked_by_it(self):
        self.assertIn("ask_builder", [t["name"] for t in tools_for(self.genesis, self.charter)])
        result = self.ask()
        self.assertFalse(result.is_error, result.text)
        self.assertEqual(result.changed, "approvals")
        [approval] = self.pending_starts()
        self.assertEqual(approval["requested_by"], "builder", "Builder's own request")
        self.assertEqual(approval["payload"]["asked_by"], "genesis")
        self.assertEqual(approval["summary"], "Start work: Tidy the docs folder (asked by Genesis)")

    async def test_it_follows_builders_own_level_and_waits_after_reading(self):
        runner = TaskRunner(Runs(self.quiet), self.charter, fake=True, on_approvals=self.nothing, repo=self.home)
        runner.start = mock.AsyncMock()
        self.builder.grants["world.change"] = "allow"  # Do and tell me, Builder's default
        # From a turn that read other people's words it waits for the user, marked so, whatever Builder's level.
        with mock.patch.object(Charter, "resolve", wraps=self.charter.resolve) as resolve:
            waits = self.ask(tainted=True)
        self.assertFalse(waits.is_error, waits.text)
        resolve.assert_not_called()
        [approval] = self.pending_starts()
        self.assertTrue(approval["payload"]["after_reading"])
        self.assertIn("after reading", waits.text)
        self.charter.resolve(approval["id"], "reject")
        # Otherwise it starts as Builder's own would, decided by the charter and reported, still marked as asked.
        started = self.ask()
        self.assertFalse(started.is_error, started.text)
        self.assertIn("the Mason started on it", started.text)
        decided = next(a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "approved")
        self.assertEqual((decided["decided_by"], decided["payload"]["asked_by"]), ("charter", "genesis"))
        self.assertTrue(decided.get("report_id"))
        await asyncio.sleep(0)
        runner.start.assert_awaited_once()

    async def test_it_counts_against_builders_one_waiting_task(self):
        self.assertFalse(self.ask().is_error)
        again = self.ask({**ASK, "title": "Another thing"})
        self.assertTrue(again.is_error)
        self.assertIn("already waiting", again.text)
        own = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", ASK)
        self.assertTrue(own.is_error, "Builder's own proposal waits behind the one Genesis asked for.")
        self.assertEqual(len(self.pending_starts()), 1)

    async def test_only_a_holder_may_ask_and_only_someone_who_reports_to_it(self):
        self.assertNotIn("ask_builder", [t["name"] for t in tools_for(self.builder, self.charter)])
        refused = self.ask(who=self.builder)
        self.assertTrue(refused.is_error)
        self.assertIn("Not permitted", refused.text)
        self.genesis.grants["contractors.ask"] = "ask"  # asking before each ask isn't a thing: no tool, no request
        self.assertNotIn("ask_builder", [t["name"] for t in tools_for(self.genesis, self.charter)])
        self.assertTrue(self.ask().is_error)
        self.genesis.grants["contractors.ask"] = "allow"
        self.charter.org["builder"] = "correspondent"
        with self.assertRaisesRegex(ProposalError, "doesn't report to Genesis"):
            self.charter.request_task_for(self.genesis, self.builder, ASK)
        self.charter.org["builder"] = "genesis"
        with self.assertRaisesRegex(ProposalError, "does not hold world.change"):
            self.charter.request_task_for(self.genesis, self.charter.get("correspondent"), ASK)
        with self.assertRaisesRegex(ProposalError, "continue its own saved work"):
            self.charter.request_task_for(self.genesis, self.builder, {**ASK, "continues": "run_1234abcd"})
        self.assertEqual(self.pending_starts(), [])

    async def test_approving_checks_again_that_genesis_may_still_ask(self):
        runner = TaskRunner(Runs(self.quiet), self.charter, fake=True, on_approvals=self.nothing, repo=self.home)
        runner.start = mock.AsyncMock()
        self.ask()
        [first] = self.pending_starts()
        self.genesis.grants["contractors.ask"] = "ask"
        decided = self.charter.resolve(first["id"], "approve")
        self.assertEqual(decided["status"], "failed")
        self.assertIn("may no longer ask Mason", decided["error"])
        self.genesis.grants["contractors.ask"] = "allow"
        self.ask()
        [second] = self.pending_starts()
        self.charter.org["builder"] = "correspondent"
        self.assertEqual(self.charter.resolve(second["id"], "approve")["status"], "failed")
        self.charter.org["builder"] = "genesis"
        self.ask()
        [third] = self.pending_starts()
        self.assertEqual(self.charter.resolve(third["id"], "approve")["status"], "approved")
        await asyncio.sleep(0)
        runner.start.assert_awaited_once()
        self.assertEqual(runner.start.await_args.args[1]["asked_by"], "genesis")

    async def test_the_run_and_builders_kickoff_say_genesis_asked(self):
        runs = Runs(self.quiet)
        runner = TaskRunner(runs, self.charter, fake=True, on_approvals=self.nothing, repo=self.home)
        with mock.patch.object(TaskRun, "execute", new=mock.AsyncMock()):
            await runner.start(self.builder, {**ASK, "asked_by": "genesis"}, "apr_1234abcd")
        [run] = runs.snapshots.values()
        self.assertEqual(run["asked_by"], "genesis")
        task_run = TaskRun(SimpleNamespace(charter=self.charter, runs=runs), run, self.builder, ASK["title"],
                           ASK["brief"], 1.0, 1)
        kickoff = task_run.kickoff()
        self.assertTrue(kickoff.startswith("Task approved by the user: Tidy the docs folder\n"))
        self.assertIn("Genesis asked for this on the user's behalf; the user approved it.", kickoff)
        plain = TaskRun(SimpleNamespace(charter=self.charter, runs=runs), {"id": "run_00000000"}, self.builder,
                        ASK["title"], ASK["brief"], 1.0, 1)
        self.assertNotIn("asked for this", plain.kickoff())

    async def test_prompts_say_who_asked_and_what_genesis_may_do(self):
        self.ask()
        builder_context = context_message(self.builder, self.charter, ContractorStore("builder"))
        self.assertIn("(asked by Genesis): pending (Genesis asked for this on the user's behalf)", builder_context)
        genesis_context = context_message(self.genesis, self.charter, ContractorStore("genesis"))
        self.assertIn("Your requests to others on the user's behalf:\n- Start work: Tidy the docs folder (asked by "
                      "Genesis): pending", genesis_context)
        brief = capability_brief(self.genesis, self.charter)
        self.assertIn("Use delegate_job to give one of your reports a job", brief)
        self.assertIn("ask_builder files the Mason's world work", brief)

    async def test_the_phone_says_genesis_asked(self):
        relay = Relay(self.charter, None, False, self.quiet, clock=lambda: 1_800_000_000.0, transport=FakeTelegram())
        self.ask()
        [approval] = self.pending_starts()
        self.assertTrue(relay.compose(approval).startswith(
            "<b>Genesis asked Mason to start work for you:</b> Tidy the docs folder"))
        own = {**approval, "payload": {k: v for k, v in approval["payload"].items() if k != "asked_by"}}
        self.assertTrue(relay.compose(own).startswith("<b>Mason asks to start work:</b>"))

    async def test_the_offline_model_asks_builder(self):
        agent = FakeAgent(self.charter)
        events = []

        async def emit(event):
            events.append(event)

        await agent.turn(self.genesis, ContractorStore("genesis"), "ask builder: tidy the docs folder", emit)
        [approval] = self.pending_starts()
        self.assertEqual((approval["requested_by"], approval["payload"]["asked_by"]), ("builder", "genesis"))
        self.assertIn({"type": "approvals_changed"}, events)

    async def quiet(self, payload):
        pass

    async def nothing(self):
        pass


if __name__ == "__main__":
    unittest.main()
