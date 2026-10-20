"""Charts in the work agents do (DECISIONS 206): a look job charting a page it read, on a scripted model, its job's
outcome listing the chart, the board's done entry referring to it and the owner's find saying "with 1 chart"; a Lab
outcome's chart made only from its run's write-up, counts only outside the Lab; a woken board turn's chart on its item,
a wrong value marked. No network, no model."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import jobs as jobs_module
from agora_sidecar.agent import FakeAgent
from agora_sidecar.board import Board
from agora_sidecar.board_checks import Verifier
from agora_sidecar.board_turns import Conversations
from agora_sidecar.charter import Charter
from agora_sidecar.charts import Charts
from agora_sidecar.jobs import Jobs
from agora_sidecar.reach import Reach
from agora_sidecar.store import agora_home
from agora_sidecar.web_tools import WebTools
from test_charts import StubRelay
from test_jobs import Engine, Presence

PAGE = "https://sample.invalid/weather/record-rainfall"  # "9 of 12 stations recorded more than double their usual rainfall" (FakeWeb)


def bar(improved=9, ref="url:" + PAGE):
    return {"title": "Stations with more than double their usual rain", "kind": "bar", "unit": "stations",
            "series": [{"name": "Stations", "points": [{"x": "Over double", "y": improved, "ref": ref},
                                                       {"x": "Stations in the network", "y": 12, "ref": ref}]}]}


def use(tool_id, args, name="make_chart"):
    return {"id": tool_id, "name": name, "input": args}


def agent_with_web(charter):
    agent = Steps(charter)
    agent.web_tools = WebTools(True)
    return agent


class Steps(FakeAgent):
    """The offline agent, with a script for its tool-using calls (complete): each reply is a list of make_chart uses
    or, when the script runs out, words and the end of the turn."""

    script: list = []

    async def complete(self, **request):
        await asyncio.sleep(0)
        uses = self.script.pop(0) if self.script else []
        content = [{"type": "tool_use", **u} for u in uses] or [{"type": "text", "text": "Chart's on the item."}]
        return {"text": "" if uses else "Chart's on the item.", "content": content, "tool_uses": uses,
                "stop_reason": "tool_use" if uses else "end_turn", "model": "scripted", "usage": {}, "usd": 0.001}


class Base(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-work-charts-")
        self.published = []
        self.presence = Presence()
        jobs_module.POLL = 0.01
        self.addCleanup(setattr, jobs_module, "POLL", 5.0)

    async def publish(self, message):
        self.published.append(message)

    async def finish(self, jobs, job):
        approval = next((a for a in jobs.charter.approvals() if a["status"] == "pending"), None)
        if approval is not None:
            jobs.charter.resolve(approval["id"], "approve")
        for _ in range(500):
            if job["id"] in jobs.loops:
                await jobs.loops[job["id"]]
                return
            await asyncio.sleep(0.01)


class LookJobTests(Base):
    async def test_a_look_charts_a_page_it_read_and_its_outcome_carries_the_chart(self):
        charter = Charter()
        agent = agent_with_web(charter)
        Steps.script = [[use("r1", {"url": PAGE}, "read_page")], [use("c1", bar())]]
        board = Board(charter)
        jobs = Jobs(charter, None, agent, self.publish, fake=True, presence=self.presence)
        jobs.board = board
        jobs.charts = Charts(charter, web=agent.web_tools, board=board, jobs=jobs)
        approval = jobs.propose(charter.get("genesis"), {
            "goal": "How many stations had more than double their usual rain in October? Show me.",
            "title": "The rainfall report", "plan": ["Read the weather service's report", "Chart it"],
            "deliverable": "The count, with a chart."})
        job = jobs.of_approval(approval["id"])
        await self.finish(jobs, job)

        self.assertEqual(job["state"], "done", job.get("line"))
        [chart_id] = job["outcome"]["charts"]
        chart = jobs.charts.get(chart_id)
        self.assertEqual(chart["unverified"], [], "both values are on the page it read, in the same sentence")
        self.assertTrue(chart["tainted"], "a page is other people's words")
        self.assertEqual(chart["item"], job["item_id"])
        entries = board.entries(job["item_id"])
        self.assertIn(chart_id, next(e for e in entries if e["kind"] == "finding")["refs"])
        done = next(e for e in entries if e["kind"] == "done")
        self.assertEqual(done["refs"][0], chart_id, "the Board page draws the outcome's chart as its card")
        self.assertIn(" · 1 chart · in Work", self.presence.finds[0]["message"])
        # The grader sees the chart as part of the artifact.
        artifact = Verifier(board, agent, jobs=jobs).artifact(board.get(job["item_id"]), done)
        self.assertIn(f"Chart {chart_id}: bar chart “Stations with more than double their usual rain”", artifact)
        self.assertIn("every value found in its source", artifact)
        # Genesis sends the outcome to the phone: its words, then its chart's picture under the fixed caption.
        sent = []
        relay = StubRelay(sent)

        async def send_asked(texts, shown):
            sent.append(("text", texts))
            return len(texts)
        relay.send_asked = send_asked
        reach = Reach(charter, relay=relay, jobs=jobs)
        reach.charts = jobs.charts
        said, error = await reach.send_to_phone(charter.get("genesis"), {"what": "job", "id": job["id"]})
        self.assertFalse(error, said)
        self.assertIn("1 of its 1 chart as pictures", said)
        self.assertEqual(sent[-1][0].name, f"{chart_id}.png")


class LabOutcomeTests(Base):
    async def test_a_lab_outcome_charts_only_its_write_up_and_is_counts_only_outside(self):
        charter = Charter()
        board = Board(charter)
        run = agora_home() / "runs" / "run_abc123"
        run.mkdir(parents=True)
        (run / "outcome.json").write_text(json.dumps({"findings": [{"path": "findings/single_source.md"}]}))

        class Desk:
            def read_file(self, path):
                if path != "findings/single_source.md":
                    raise OSError("Not readable here")
                return "# Single-source rows\n| Organization group | Rows |\n|---|---|\n| Organization A | 1204 |\n| Organization B | 980 |\n"

        agent = Steps(charter)
        lab_bar = {"title": "Single-source rows by organization group", "kind": "bar", "unit": "count",
                   "series": [{"name": "Rows", "points": [{"x": "Organization A", "y": 1204, "ref": "file:findings/single_source.md"},
                                                           {"x": "Organization B", "y": 980, "ref": "file:findings/single_source.md"}]}]}
        Steps.script = [[use("c1", {**lab_bar, "series": [{"name": "Rows", "points": [
            {"x": "Organization A", "y": 1204, "ref": "file:README.md"}]}]}), use("c2", lab_bar)]]
        engine = Engine({"status": "completed", "text": "Status: completed", "ref": "run_abc123", "links": []})
        jobs = Jobs(charter, None, agent, self.publish, fake=True, presence=self.presence, engines={"lab": engine})
        jobs.board = board
        jobs.charts = Charts(charter, desks=Desk(), board=board, jobs=jobs)
        approval = jobs.propose(charter.get("lab"), {"goal": "Count single-source rows by organization group",
                                                     "title": "Single-source rows", "plan": ["Count them"],
                                                     "deliverable": "The counts."})
        job = jobs.of_approval(approval["id"])
        await self.finish(jobs, job)

        [chart_id] = job["outcome"]["charts"]  # the one citing README.md was refused: not this run's output
        chart = jobs.charts.get(chart_id)
        self.assertTrue(chart["private"])
        self.assertEqual(chart["unverified"], [])
        outside = jobs.charts.view_for("genesis", chart)
        self.assertNotIn("series", outside)
        self.assertEqual(outside["total"], 2184)
        message = self.presence.finds[0]["message"]
        self.assertIn("finished a job on the data project · 1 chart · in Work", message)  # counts only
        self.assertNotIn("Organization", message)


class WokenTurnTests(Base):
    async def test_a_woken_turns_chart_lands_on_its_item_and_a_wrong_value_is_marked(self):
        charter = Charter()
        board = Board(charter)
        agent = agent_with_web(charter)
        agent.charts = Charts(charter, web=agent.web_tools, board=board)
        Steps.script = [[use("r1", {"url": PAGE}, "read_page")], [use("c1", bar(improved=10))]]
        talks = Conversations(board, charter, agent, fake=False)
        item = board.post("owner", "The rainfall report", "Chart how many stations had double their usual rain.",
                          assignee="genesis", message="can you chart the rainfall report?")
        await talks.settle()

        chart = agent.charts.latest("genesis")
        self.assertEqual(chart["item"], item["id"])
        self.assertEqual(chart["unverified"], ["series[0].points[0]"], "10 isn't on the page")
        entries = board.entries(item["id"])
        self.assertEqual(next(e for e in entries if e["kind"] == "finding")["refs"][0], chart["id"])
        self.assertIn(chart["id"], entries[-1]["refs"], "the turn's answer points at its chart")


if __name__ == "__main__":
    unittest.main()
