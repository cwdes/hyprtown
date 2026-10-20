"""Chat turns' tool calls as a record the worlds see (activity.py): a record opens at the turn's first tool call,
names the call while it runs, keeps the finished calls as steps, and goes when the turn ends; a turn that only talks
makes none."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import shutil
import unittest

from agora_sidecar.activity import Activity, detail_of
from agora_sidecar.agent import FakeAgent, run_tool_async
from agora_sidecar.store import ContractorStore
from agora_sidecar.web_tools import WebTools

from test_web_tools import charter_with, home


class ActivityRecords(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.addCleanup(shutil.rmtree, home(), True)
        self.sent: list[dict] = []
        self.charter = charter_with()

        async def broadcast(message):
            self.sent.append({**message, "items": [dict(item) for item in message["items"]]})
        self.activity = Activity(broadcast)
        self.web = WebTools(True)
        self.agent = FakeAgent(self.charter)
        self.agent.web_tools = self.web
        self.agent.activity = self.activity

    async def turn(self, text: str) -> None:
        async def emit(_event):
            pass
        await self.agent.turn(self.charter.get("genesis"), ContractorStore("genesis"), text, emit)

    async def test_a_research_turn_is_seen_call_by_call(self):
        await self.turn("research rainfall records for me")
        running = [m["items"][0] for m in self.sent if m["items"] and m["items"][0]["state"] == "tool"]
        self.assertEqual([r["tool"] for r in running], ["search_web", "read_page"])
        self.assertEqual([r["action"] for r in running], ["search", "read"])
        self.assertEqual(running[0]["detail"], "rainfall records")
        self.assertEqual(running[1]["detail"], "sample.invalid")
        self.assertEqual({r["agent_id"] for r in running}, {"genesis"})
        self.assertEqual(len({r["turn"] for r in running}), 1)
        last = self.activity.of("genesis")
        self.assertEqual(last["state"], "thinking")
        self.assertEqual([s["tool"] for s in last["steps"]], ["search_web", "read_page"])
        self.assertFalse(any(s["error"] for s in last["steps"]))
        # The turn ends (the server's converse does this however the turn ended): the record goes.
        await self.activity.turn_over("genesis")
        self.assertEqual(self.sent[-1]["items"], [])
        self.assertIsNone(self.activity.of("genesis"))

    async def test_talk_alone_makes_no_record(self):
        await self.turn("hello there")
        self.assertEqual(self.sent, [])

    async def test_a_failed_call_still_ends_and_says_so(self):
        turn = {"activity": self.activity}
        builder = self.charter.get("builder")
        result = await run_tool_async(builder, self.charter, None, "read_page",
                                      {"url": "https://sample.invalid/a"}, turn=turn, web_desk=self.web)
        self.assertTrue(result.is_error)  # not permitted for Builder
        record = self.activity.of("builder")
        self.assertEqual(record["tool"], "")
        self.assertTrue(record["steps"][0]["error"])

    def test_detail_is_short_and_never_from_writing_tools(self):
        self.assertEqual(detail_of("read_page", {"url": "https://www.example.com/a/b?c"}), "example.com")
        self.assertEqual(len(detail_of("search_web", {"query": "x " * 200})), 80)
        self.assertEqual(detail_of("remember", {"note": "secret"}), "")
        self.assertEqual(detail_of("propose_task", {"brief": "b"}), "")


if __name__ == "__main__":
    unittest.main()
