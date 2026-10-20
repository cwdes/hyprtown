"""Explainers (explainers.py, P1 groundwork): the kit validates a spec, binds values from records only, refuses what it
can't show honestly, and for now makes nothing but illustrations (no contractor holds world.explain)."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import atexit
import json
import math
import os
import shutil
import tempfile
import unittest
from datetime import datetime, timezone

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
atexit.register(shutil.rmtree, os.environ["AGORA_HOME"], True)

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from agora_sidecar import explainers
from agora_sidecar.agent import make_explainer, run_tool_async, tools_for
from agora_sidecar.charter import Charter
from agora_sidecar.store import ContractorStore
from agora_sidecar.explainers import ExplainerError, Sources, build, validate
from agora_sidecar.server import Sidecar

GRANTED = {"world.explain": "allow", "agora.status": "allow"}
CLOCK = lambda: datetime(2026, 10, 7, 14, 32, tzinfo=timezone.utc)  # noqa: E731


def spend_spec(**overrides):
    spec = {"kind": "bars", "title": "Conversation spend today, by agent", "mode": "data",
            "items": [{"label": "Genesis", "bind": "spend.today.genesis"},
                      {"label": "Builder", "bind": "spend.today.builder"},
                      {"label": "Mailman", "bind": "spend.today.correspondent"}],
            "narration": ["Three of us talked with you today."]}
    spec.update(overrides)
    return spec


class ValidationTests(unittest.TestCase):
    def refused(self, spec, words):
        with self.assertRaises(ExplainerError) as caught:
            build(spec, "genesis", GRANTED, Sources(), CLOCK)
        self.assertIn(words, str(caught.exception))

    def test_unknown_and_unbuilt_kinds_are_refused(self):
        self.refused(spend_spec(kind="pie"), "Unknown kind")
        self.refused(spend_spec(kind="flow"), "isn't built yet")
        self.refused(spend_spec(mode="vibes"), "Unknown mode")

    def test_data_mode_never_takes_a_models_number(self):
        spec = spend_spec(items=[{"label": "Genesis", "bind": "spend.today.genesis", "value": 999}])
        self.refused(spec, "number of its own")
        self.refused(spend_spec(items=[{"label": "Genesis", "value": 3}]), "number of its own")
        self.refused(spend_spec(items=[{"label": "Mine", "bind": "secrets.everything"}]), "isn't a known record")

    def test_illustrations_are_never_bound(self):
        self.refused(spend_spec(mode="illustration"), "never bound")

    def test_nan_infinity_negative_and_oversize_are_refused(self):
        for bad, words in ((math.nan, "finite"), (math.inf, "finite"), (-1, "negative"), ("3", "not a number"),
                           (True, "not a number")):
            self.refused({"kind": "bars", "title": "t", "mode": "illustration",
                          "items": [{"label": "a", "value": bad}]}, words)
        many = [{"label": f"L{i}", "value": i + 1} for i in range(8)]
        self.refused({"kind": "bars", "title": "t", "mode": "illustration", "items": many}, "at most 7")
        self.refused({"kind": "bars", "title": "t", "mode": "illustration",
                      "items": [{"label": "x" * 25, "value": 1}]}, "longer than 24")
        self.refused({"kind": "bars", "title": "t", "mode": "illustration", "items": [{"label": "a", "value": 1}],
                      "narration": ["x"] * 7}, "at most 6 lines")
        self.refused({"kind": "tokens", "title": "t", "mode": "illustration",
                      "items": [{"label": "a", "value": 40}, {"label": "b", "value": 30}]}, "at most 60")
        self.refused({"kind": "tokens", "title": "t", "mode": "illustration",
                      "items": [{"label": "a", "value": 1.5}]}, "whole things")

    def test_bars_too_wide_for_a_rough_comparison_are_refused(self):
        self.refused({"kind": "bars", "title": "t", "mode": "illustration",
                      "items": [{"label": "a", "value": 1}, {"label": "b", "value": 51}]}, "50 to 1")
        built = build({"kind": "bars", "title": "t", "mode": "illustration",
                       "items": [{"label": "a", "value": 0}, {"label": "b", "value": 50}]}, "genesis")
        self.assertEqual([item["value"] for item in built["items"]], [0.0, 50.0], "zero is a block of no height")


class BindingTests(unittest.TestCase):
    def test_every_value_comes_from_its_record(self):
        today = {"genesis": 0.42, "builder": 1.3, "correspondent": None}
        built = build(spend_spec(), "genesis", GRANTED, Sources(spend_today=today.get), CLOCK)
        self.assertEqual([item["value"] for item in built["items"]], [0.42, 1.3, None],
                         "a binding that doesn't resolve is unknown, never a guess")
        self.assertEqual([item["source"] for item in built["items"]],
                         ["spend.today.genesis", "spend.today.builder", "spend.today.correspondent"])
        self.assertEqual((built["mode"], built["freshness"], built["made_at"], built["unit"]),
                         ("data", "as_of", "2026-10-07T14:32:00+00:00", "usd"))
        self.assertEqual(built["caption"], "")

    def test_data_needs_world_explain_and_each_bindings_own_grant(self):
        with self.assertRaises(ExplainerError) as caught:
            build(spend_spec(), "genesis", {"agora.status": "allow"}, Sources())
        self.assertIn("world.explain", str(caught.exception))
        mail = spend_spec(items=[{"label": "Important", "bind": "mail.counts.important"}])
        with self.assertRaises(ExplainerError) as caught:
            build(mail, "genesis", GRANTED, Sources(mail_counts=lambda: {"important": 3}))
        self.assertIn("mail.read", str(caught.exception))
        built = build(mail, "correspondent", {"world.explain": "allow", "mail.read": "allow"},
                      Sources(mail_counts=lambda: {"important": 3}))
        self.assertEqual(built["items"][0]["value"], 3.0)

    def test_only_genesis_holds_world_explain(self):
        charter = Charter()
        holders = [cid for cid, contractor in charter.contractors.items() if contractor.holds(explainers.GRANT)]
        self.assertEqual(holders, ["genesis"], "the owner granted world.explain to Genesis alone (DECISIONS 68)")
        names = {cid: [tool["name"] for tool in tools_for(contractor, charter)]
                 for cid, contractor in charter.contractors.items()}
        self.assertIn("make_explainer", names["genesis"])
        self.assertTrue(all("make_explainer" not in tools for cid, tools in names.items() if cid != "genesis"))


class ToolTests(unittest.IsolatedAsyncioTestCase):
    async def test_the_tool_draws_from_records_and_tells_the_worlds(self):
        os.environ["AGORA_HOME"] = home = tempfile.mkdtemp(prefix="agora-test-")
        self.addCleanup(shutil.rmtree, home, True)
        charter = Charter()
        told = []

        class Agent:
            mail = None
            runs = None

            async def broadcast(self, message):
                told.append(message)

        agent = Agent()
        agent.charter = charter
        genesis, builder = charter.get("genesis"), charter.get("builder")
        spec = spend_spec()
        result = await run_tool_async(genesis, charter, ContractorStore("genesis"), "make_explainer", spec,
                                      explain=lambda who, args: make_explainer(agent, who, args))
        self.assertFalse(result.is_error, result.text)
        self.assertEqual(len(told), 1)
        self.assertEqual([item["value"] for item in told[0]["items"]], [0.0, 0.0, 0.0],
                         "a fresh home has spent nothing today: the values are the records', never the model's")
        self.assertEqual(told[0]["by"], "genesis")
        # A model's own number is refused; so is a contractor without the grant.
        bad = spend_spec(items=[{"label": "Genesis", "bind": "spend.today.genesis", "value": 42}])
        refused = await run_tool_async(genesis, charter, ContractorStore("genesis"), "make_explainer", bad,
                                       explain=lambda who, args: make_explainer(agent, who, args))
        self.assertTrue(refused.is_error)
        refused = await run_tool_async(builder, charter, ContractorStore("builder"), "make_explainer", spend_spec(),
                                       explain=lambda who, args: make_explainer(agent, who, args))
        self.assertTrue(refused.is_error)
        self.assertIn("Not permitted", refused.text)
        self.assertEqual(len(told), 1)

    def test_runs_count_only_real_tasks(self):
        runs = [{"source": "task", "status": "completed"}, {"source": "sample", "status": "completed"},
                {"source": "task", "status": "failed"}]
        spec = spend_spec(kind="tokens", items=[{"label": "Done", "bind": "runs.count.completed"},
                                                {"label": "Failed", "bind": "runs.count.failed"}])
        built = build(spec, "genesis", GRANTED, Sources(runs=lambda: runs))
        self.assertEqual([item["value"] for item in built["items"]], [1.0, 1.0])


class DemoTests(unittest.IsolatedAsyncioTestCase):
    def test_the_demos_are_illustrations_in_words(self):
        for kind in ("bars", "tokens"):
            made = explainers.demo(kind)
            self.assertEqual((made["mode"], made["freshness"], made["kind"]), ("illustration", "illustration", kind))
            self.assertEqual(made["caption"], explainers.ILLUSTRATION)
            self.assertTrue(all(item["source"] == "" for item in made["items"]))
        with self.assertRaises(ExplainerError):
            explainers.demo("model")

    async def demo_from(self, fake: bool) -> dict:
        os.environ["AGORA_HOME"] = home = tempfile.mkdtemp(prefix="agora-test-")
        self.addCleanup(shutil.rmtree, home, True)
        sidecar = Sidecar("secret", fake=True)
        # A live server's answer, without starting anything live (mail, letters, a model): the flag it checks.
        sidecar.fake = fake
        server = await serve(sidecar.handle, "127.0.0.1", 0)
        try:
            async with connect(f"ws://127.0.0.1:{server.sockets[0].getsockname()[1]}") as ws:
                await ws.send(json.dumps({"type": "auth", "token": "secret"}))
                await ws.send(json.dumps({"type": "explainer_demo", "kind": "tokens"}))
                while True:
                    message = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
                    if message["type"] in ("explainer", "error"):
                        return message
        finally:
            server.close()
            await server.wait_closed()
            sidecar.heartbeat.cancel()

    async def test_only_the_offline_test_server_makes_a_demo(self):
        made = await self.demo_from(fake=True)
        self.assertEqual((made["type"], made["mode"]), ("explainer", "illustration"))
        refused = await self.demo_from(fake=False)
        self.assertEqual(refused["type"], "error")
        self.assertIn("offline test server", refused["message"])


if __name__ == "__main__":
    unittest.main()
