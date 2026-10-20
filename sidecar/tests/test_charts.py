"""Charts (charts.py, chart_render.py, DECISIONS 203): the model picks the form, records fill every value. A value found
in its record is verified and a wrong one is marked; a ref the agent can't read refuses the chart; the Lab's charts leave
it as counts only; the pictures and the screens' page are drawn; make_chart works end to end on a scripted model and
lands on the turn's board item; Genesis sends one to the phone under a fixed caption. No network, no model."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import base64
import json
import os
import tempfile
import unittest

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar.agent import ClaudeAgent, tools_for
from agora_sidecar.board import Board
from agora_sidecar.charter import Charter
from agora_sidecar.charts import Charts, folder
from agora_sidecar.reach import Reach
from agora_sidecar.screens import ScreenPages
from agora_sidecar.store import ContractorStore
from test_sidecar import ScriptedClient, message

ADBE_URL = "https://example.org/adbe"
PAGE = "url:" + ADBE_URL
FACTS_URL = "https://data.sec.gov/api/xbrl/companyfacts/CIK0000796343.json"


class Read:
    def __init__(self, title: str, text: str):
        self.title, self.text = title, text


class FakeWebTools:
    """web_tools.WebTools' cache of pages read in conversation."""

    def __init__(self):
        self.pages = {ADBE_URL: Read("Adobe's revenue, as filed",
                                     "Adobe reported revenue of $19.41B in fiscal 2023 and $21.51B in fiscal 2024.\n"
                                     "Fiscal 2023 revenue was $19.41 billion.\nTotal revenue 19,409 million\n"
                                     "Fiscal 2024 revenue was $21.51 billion.\nTotal revenue 21,505 million"),
                      FACTS_URL: Read("Adobe Inc.: financial facts (SEC EDGAR)",
                                      "Fiscal year ended 2024-11-29 (10-K filed 2025-01-13): revenue $21.51B; "
                                      "net income $5.56B.")}

    def citable(self):
        return self.pages


class LabDesk:
    """The Lab's desk: its dashboards' aggregates (lab.LabDesk.read_file's rule, simplified)."""

    def read_file(self, path):
        if path != "outputs/dashboard/org_period.csv":
            raise OSError("Not readable here")
        return "org_group,period,single_source_rows\nOrganization A,2020,1204\nOrganization B,2020,980\n"


def bar(y2023=19.41, y2024=21.51, ref=PAGE, **more):
    return {"title": "Adobe revenue by fiscal year", "kind": "bar", "unit": "USD bn",
            "series": [{"name": "Revenue", "points": [{"x": "FY2023", "y": y2023, "ref": ref},
                                                      {"x": "FY2024", "y": y2024, "ref": ref}]}], **more}


class StubRelay:
    """The paired phone: pictures land in `sent` as (path, caption)."""

    def __init__(self, sent):
        self.sent = sent

    def can_send(self):
        return True

    def signature(self):
        return "— Genesis"

    async def photo_asked(self, path, caption):
        self.sent.append((path, caption))
        return ""


class Base(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-charts-")
        os.environ.pop("AGORA_LAB_PROJECT", None)
        self.charter = Charter()
        self.board = Board(self.charter)
        self.charts = Charts(self.charter, web=FakeWebTools(), desks=LabDesk(), board=self.board)
        self.analyst = self.charter.get("lab")
        self.genesis = self.charter.get("genesis")


class ValueCheckTests(Base):
    async def test_a_true_value_is_verified_and_a_wrong_one_marked(self):
        text, error = await self.charts.make(self.genesis, bar())
        self.assertFalse(error, text)
        chart = self.charts.latest("genesis")
        self.assertEqual(chart["unverified"], [], "Both values are on the page, beside their years.")
        self.assertIn("every value found in its source", text)
        self.assertTrue(chart["tainted"], "A page is other people's words.")

        text, error = await self.charts.make(self.genesis, bar(y2024=25.0))
        self.assertFalse(error, text)
        chart = self.charts.latest("genesis")
        self.assertEqual(chart["unverified"], ["series[0].points[1]"])
        self.assertIn("not found", text)

        # A value as EDGAR's page writes it ($21.51B), cited by the address Genesis read.
        text, error = await self.charts.make(self.genesis, bar(y2023=21.51e9, y2024=5.56e9, ref="url:" + FACTS_URL))
        self.assertFalse(error, text)
        self.assertEqual(self.charts.latest("genesis")["unverified"], [])

    async def test_a_ref_the_agent_cant_read_refuses_the_chart(self):
        text, error = await self.charts.make(self.genesis, bar(ref="file:outputs/dashboard/org_period.csv"))
        self.assertTrue(error)
        self.assertIn("Reads your project", text)
        text, error = await self.charts.make(self.genesis, bar(ref="url:https://example.org/never-read"))
        self.assertTrue(error)
        self.assertIn("Read it first", text)
        self.assertIsNone(self.charts.latest())
        text, error = await self.charts.make(self.charter.get("builder"), bar())
        self.assertTrue(error, "No chart.make, no chart.")
        text, error = await self.charts.make(self.genesis, bar(ref="note_20261013_a1b2c3"))
        self.assertTrue(error, "The library's notes are gone (DECISIONS 268).")


class LabTests(Base):
    async def test_a_lab_chart_leaves_the_lab_as_counts_only(self):
        ref = "file:outputs/dashboard/org_period.csv"
        text, error = await self.charts.make(self.analyst, {
            "title": "Single-source rows by organization", "kind": "bar", "unit": "count",
            "series": [{"name": "Rows", "points": [{"x": "Organization A", "y": 1204, "ref": ref},
                                                    {"x": "Organization B", "y": 980, "ref": ref}]}]})
        self.assertFalse(error, text)
        chart = self.charts.latest("lab")
        self.assertTrue(chart["private"])
        self.assertEqual(chart["unverified"], [])
        outside = self.charts.view_for("genesis", chart)
        self.assertNotIn("Organization", json.dumps(outside), "No label leaves the Lab.")
        self.assertEqual(outside["total"], 2184)
        self.assertIs(self.charts.view_for("owner", chart, "lab"), chart, "The owner sees it whole in its lane.")
        self.assertIs(self.charts.view_for("owner", chart, "board"), chart, "The owner reads the board whole.")
        self.assertIsNot(self.charts.view_for("owner", chart, "genesis"), chart, "Elsewhere, counts only.")
        said, refused = self.board.open_ref("genesis", chart["id"])
        self.assertTrue(refused, "Genesis can't open the Lab's files, so it can't open a chart made of them.")
        self.assertTrue((folder() / f"{chart['id']}.outside.png").is_file())
        sent = []
        reach = Reach(self.charter, relay=StubRelay(sent))
        reach.charts = self.charts
        text, error = await reach.send_to_phone(self.genesis, {"what": "chart", "id": chart["id"]})
        self.assertFalse(error, text)
        self.assertEqual(sent[0][0].name, f"{chart['id']}.outside.png", "The phone gets the counts-only picture.")
        self.assertNotIn("Organization", sent[0][1])


    async def test_the_game_gets_a_lab_chart_whole_only_in_the_lab_and_on_the_board(self):
        ref = "file:outputs/dashboard/org_period.csv"
        await self.charts.make(self.analyst, {
            "title": "Single-source rows by organization", "kind": "bar", "unit": "count",
            "series": [{"name": "Rows", "points": [{"x": "Organization A", "y": 1204, "ref": ref},
                                                    {"x": "Organization B", "y": 980, "ref": ref}]}]})
        chart = self.charts.latest("lab")
        whole = self.charts.reply({"id": chart["id"], "in": "board"})
        self.assertIn("series", whole["chart"], "The owner reads the board whole (DECISIONS 201, 203).")
        for where in ("genesis", "correspondent", "", "owner"):
            reply = self.charts.reply({"id": chart["id"], "in": where})
            sent = json.dumps({k: v for k, v in reply.items() if k != "png"})
            self.assertEqual(reply["in"], where)
            for word in ("Organization", "single-source", "Single-source", "outputs/", "1204", "980"):
                self.assertNotIn(word, sent, f"{word!r} left the Lab for {where!r}: {sent}")
            self.assertFalse({"series", "nodes", "edges", "sources", "why", "unverified"} & set(reply["chart"]))
            self.assertNotIn("names", reply)
            self.assertEqual(reply["chart"]["total"], 2184)
            self.assertEqual(reply["png"], base64.b64encode(
                (folder() / f"{chart['id']}.outside.png").read_bytes()).decode(), "Its counts-only picture.")
        whole = self.charts.reply({"id": chart["id"], "in": "lab"})
        self.assertEqual(whole["chart"]["series"][0]["points"][0]["x"], "Organization A", "In the Analyst's chat, whole.")


class RenderTests(Base):
    async def test_pictures_and_the_screens_page_are_drawn(self):
        await self.charts.make(self.genesis, bar(y2024=25.0))
        chart = self.charts.latest()
        for variant in ("", "light"):
            self.assertEqual(self.charts.png(chart["id"], variant).read_bytes()[:8], b"\x89PNG\r\n\x1a\n")
        pages = ScreenPages(runs=None, live=True, name_of=lambda who: who)
        pages.charts = self.charts
        page = pages.answer("GET", f"/screen/{pages.key}/charts/{chart['id']}")
        body = page.body.decode()
        self.assertEqual(page.status, 200)
        self.assertIn("Adobe revenue by fiscal year", body)
        self.assertIn("not found in the source", body)
        self.assertNotIn("<script", body)
        latest = pages.answer("GET", f"/screen/{pages.key}/charts/latest?by=genesis")
        self.assertIn(f'src="{chart["id"]}.png"', latest.body.decode())
        self.assertIn("No charts yet", pages.answer("GET", f"/screen/{pages.key}/charts/latest?by=lab").body.decode())
        picture = pages.answer("GET", f"/screen/{pages.key}/charts/{chart['id']}.png")
        self.assertEqual(picture.content_type, "image/png")
        self.assertEqual(pages.answer("GET", f"/screen/wrongkey0000000000000/charts/{chart['id']}").status, 404)
        reply = self.charts.reply({"id": chart["id"], "in": "genesis"})
        self.assertEqual(reply["chart"]["id"], chart["id"])
        self.assertEqual(reply["chart"]["series"][0]["points"][1]["y"], 25.0, "The game draws from the series.")
        self.assertTrue(reply["png"])
        self.assertEqual(reply["names"][PAGE], {"name": ADBE_URL, "what": "Web page"})

    async def test_a_wall_screens_page_is_the_dark_picture_alone(self):
        await self.charts.make(self.genesis, bar(y2024=25.0))
        chart = self.charts.latest()
        pages = ScreenPages(runs=None, live=True, name_of=lambda who: who)
        pages.charts = self.charts
        wall = pages.answer("GET", f"/screen/{pages.key}/charts/latest?by=genesis&view=wall").body.decode()
        self.assertIn(f'src="{chart["id"]}.png"', wall)
        self.assertNotIn(".light.png", wall, "Dark on a wall whatever the browser prefers.")
        self.assertNotIn("<table", wall)
        self.assertNotIn("<script", wall)
        empty = pages.answer("GET", f"/screen/{pages.key}/charts/latest?by=lab&view=wall").body.decode()
        self.assertIn("No charts yet", empty)


class EndToEndTests(Base):
    async def test_genesis_charts_on_a_scripted_model_and_it_lands_on_the_item(self):
        item = self.board.post("owner", "Chart Adobe's revenue", "Show Adobe's revenue by year as a chart.",
                               assignee="genesis")
        agent = ClaudeAgent(self.charter)
        agent.charts = self.charts
        agent.board = self.board
        call = {"type": "tool_use", "id": "toolu_1", "name": "make_chart", "input": bar(item=item["id"])}
        agent.client = ScriptedClient(message([call], "tool_use"),
                                      message([{"type": "text", "text": "Here it is."}], "end_turn"))
        events = []

        async def emit(event):
            events.append(event)
        await agent.turn(self.genesis, ContractorStore("genesis"), "Chart Adobe's revenue.", emit)
        offered = [t["name"] for t in agent.client.requests[0]["tools"]]
        self.assertIn("make_chart", offered)
        tool = next(e for e in events if e.get("type") == "tool")
        self.assertFalse(tool["error"], tool["text"])
        chart = self.charts.latest("genesis")
        self.assertIn(chart["id"], tool["text"])
        self.assertEqual(chart["item"], item["id"])
        entry = self.board.entries(item["id"])[-1]
        self.assertEqual(entry["refs"][0], chart["id"])
        self.assertEqual(entry["kind"], "finding")
        self.assertIn("make_chart", [t["name"] for t in tools_for(self.genesis, self.charter)])
        self.assertNotIn("make_chart", [t["name"] for t in tools_for(self.charter.get("builder"), self.charter)])


class PhoneTests(Base):
    async def test_genesis_sends_a_chart_under_a_fixed_caption(self):
        await self.charts.make(self.genesis, bar(y2024=25.0))
        chart = self.charts.latest()
        sent = []
        reach = Reach(self.charter, relay=StubRelay(sent))
        reach.charts = self.charts
        text, error = await reach.send_to_phone(self.genesis, {"what": "chart", "id": chart["id"]})
        self.assertFalse(error, text)
        path, caption = sent[0]
        self.assertEqual(path.name, f"{chart['id']}.png")
        self.assertEqual(caption, "Adobe revenue by fiscal year\n† 1 value not found in its source; built from other "
                                  "people's words.\n— Genesis")


if __name__ == "__main__":
    unittest.main()
