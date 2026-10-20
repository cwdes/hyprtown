"""The Project Lab (lab.py, lab_screens.py, lab_tasks.py, lab_checks.py; DECISIONS 148), against the sample project
(data/lab_sample: every name and number invented) and a stand-in `claude`. Never the owner's real project or CLI."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import claude_code, lab, lab_screens, workspace
from agora_sidecar.agent import TAINT_NOTE, TAINT_REFUSAL, run_tool_async
from agora_sidecar.charter import Charter, Contractor
from agora_sidecar.roster import work
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore

claude_code.STOP_GRACE = 0.3
claude_code.CONFINE = False  # the stand-in is a Python script (bubblewrap is tested in test_sandbox_linux)

CAPABILITIES = {
    "project.read": {"id": "project.read", "label": "Reads your project", "plain": "x", "risk": "read",
                     "always_ask": False, "summary": "Reads the data project.", "status": "active"},
    "project.change": {"id": "project.change", "label": "Works on your project", "plain": "x", "risk": "change",
                       "always_ask": False, "summary": "Proposes Claude Code tasks on the project.", "status": "active"},
    "drops.read": {"id": "drops.read", "label": "Sees its drop box", "plain": "x", "risk": "read",
                   "always_ask": False, "summary": "Reads the Lab's drop box.", "status": "active"},
}
SAMPLE_CSV = "Gauge,Observer,Town\nSample Gauge 1,Sample Person A,Sampletown\n" + "".join(
    f"Sample Gauge {n},Sample Person {n},Sampletown\n" for n in range(2, 31))


def deliver(case: str = "case-s9", name: str = "Gauge list 2019 to 2021.csv", text: str = SAMPLE_CSV) -> dict:
    """A records delivery as the Mailman leaves it: the file quarantined in the drop and its handoff taken in."""
    import hashlib
    folder = lab.drop_folder() / case
    folder.mkdir(exist_ok=True)
    (folder / name).write_text(text)
    (folder / name).chmod(0o400)
    return lab.intake({"purpose": "handoff", "id": "handoff_" + hashlib.sha256(case.encode()).hexdigest()[:8],
                       "to": "lab", "carries": {
                           "agency": "Sample County", "case_id": case, "reference": "SAMPLE-FOIA-9",
                           "received_at": "2026-10-09T13:01:06+00:00",
                           "files": [{"name": name, "path": f"{case}/{name}", "size": len(text),
                                      "sha256": hashlib.sha256(text.encode()).hexdigest(), "type": "text/csv"}]}})


def charter_with(grants: dict | None) -> Charter:
    """The repository's charter plus the Lab lead with `grants` (None: not in the charter), whether or not
    data/charter.json has it yet."""
    charter = Charter()
    charter.capabilities.update({k: v for k, v in CAPABILITIES.items() if k not in charter.capabilities})
    charter.contractors.pop("lab", None)
    if grants is not None:
        charter.contractors["lab"] = Contractor(
            id="lab", name="Analyst", role="Lab lead", description="Works on the data project.",
            persona="You investigate carefully.", accent="b0413e", home_place_id="lab", origin="seed",
            grants=dict(grants), reports_to="genesis")
    return charter


class DeskTests(unittest.TestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.charter = charter_with({"project.read": "allow", "project.change": "ask"})
        self.desk = lab.LabDesk(self.charter, fake=True)

    def test_absent_until_the_charter_names_the_lab_lead(self):
        desk = lab.LabDesk(charter_with(None), fake=True)
        self.assertEqual(desk.snapshot()["state"], "absent")
        self.assertIn("The lab is empty", lab_screens.render("anomalies", desk))

    def test_the_sample_project_on_screens_and_board(self):
        snap = self.desk.snapshot()
        self.assertEqual((snap["state"], snap["sample"]), ("ready", True))
        self.assertEqual(snap["dashboards"]["headline"][0], {"metric": "Readings checked", "value": "52560"})
        board = snap["board"]
        kinds = {c["kind"] for c in board["cards"]}
        self.assertEqual(kinds, {"place", "pattern", "record", "organization", "event", "document"})
        self.assertEqual((board["source"], board["derived"]), ("outputs/board.json", False))
        ids = {c["id"] for c in board["cards"]}
        for string in board["strings"]:
            self.assertTrue(string["why"] and string["sources"] and {string["from"], string["to"]} <= ids, string)
        self.assertEqual(sum(c["kind"] == "place" for c in board["cards"]), 2)
        items = {i["number"]: i for i in snap["foia"]["items"]}
        self.assertEqual((items["1"]["state"], items["2"]["ref"], items["3"]["state"]), ("SENT", "SAMPLE-0001", "SKIPPED"))
        self.assertEqual(snap["findings"][0]["file"], "findings/2026-10-02-sample-regions.md")

    def test_a_board_file_wins_and_strings_without_a_reason_are_dropped(self):
        root = lab.sample_repo()
        (root / "outputs" / "board.json").write_text(json.dumps({
            "cards": [{"id": "a", "kind": "entity", "label": "A", "sources": [{"file": "x.csv", "row": 2}]},
                      {"id": "b", "kind": "record", "label": "B", "sources": [{"url": "https://example.invalid"}]},
                      {"id": "c", "kind": "record", "label": "No sources", "sources": []}],
            "strings": [{"from": "a", "to": "b", "why": "same agent", "sources": [{"file": "x.csv", "row": 2}]},
                        {"from": "a", "to": "b", "why": ""}, {"from": "a", "to": "c", "why": "x"}]}))
        made = lab.board(root)
        self.assertEqual([c["id"] for c in made["cards"]], ["a", "b"])
        self.assertEqual([s["why"] for s in made["strings"]], ["same agent"])
        (root / "outputs" / "board.json").unlink()

    def test_the_mailmans_drop(self):
        record = {"kind": "records_request", "request": "SAMPLE-0001", "agency": "Sample Water Board",
                  "event": "acknowledged", "date": "2026-10-20", "summary": "They received the request."}
        stored = lab.intake(record)
        self.assertTrue(stored["id"].startswith("lab_in_"))
        for bad in ({**record, "event": "sent everyone an email"}, {**record, "date": "soon"},
                    {**record, "files": ["../../etc/passwd"]}, {**record, "kind": "anything"}, "text"):
            with self.assertRaises(lab.IntakeError):
                lab.intake(bad)
        folder = lab.drop_folder()
        (folder / "good.json").write_text(json.dumps([{**record, "event": "fee_quote", "date": "2026-10-21"}]))
        (folder / "bad.json").write_text("{not json")
        taken, refused = lab.pick_up()
        self.assertEqual(len(taken), 1)
        self.assertEqual(len(refused), 1)
        self.assertTrue(list((folder / "_rejected").glob("*bad.json.why.txt")))
        self.desk.load(force=True)
        item = next(i for i in self.desk.snapshot()["foia"]["items"] if i["number"] == "2")
        self.assertEqual([r["event"] for r in item["received"]], ["fee_quote", "acknowledged"])

    def test_the_mailmans_handoff_of_a_records_delivery(self):
        from agora_sidecar import drops
        case = {"id": "case_sample1", "agency": "Sample Water Board", "reference": "SAMPLE-0001",
                "sample": True}
        files = [{"name": "permits.csv", "path": "case_sample1/permits.csv", "size": 12, "sha256": "ab" * 32,
                  "type": "text/csv", "source": "attachment"}]
        record = drops.handoff(case, {"uid": "41", "at": "2026-10-21T09:00:00+00:00"}, files)
        self.assertEqual(drops.deliver_to_lab(record)["state"], "picked_up")
        again = lab.intake(record)
        self.assertEqual(len([r for r in lab.intake_records() if r.get("handoff_id") == record["id"]]), 1,
                         "a handoff is taken once")
        self.assertEqual((again["event"], again["request"], again["files"][0]["path"]),
                         ("records_received", "SAMPLE-0001", "case_sample1/permits.csv"))
        bad = {**record, "id": "handoff_ffff", "carries": {**record["carries"], "files": [{**files[0], "path": "../x"}]}}
        with self.assertRaises(lab.IntakeError):
            lab.intake(bad)
        # One saved while the Lab wasn't there waits in AGORA_HOME/handoffs and is picked up on the desk's next look.
        waiting = drops.handoff({**case, "id": "case_sample2"}, {"uid": "42", "at": "2026-10-22"}, [])
        asyncio.run(self.desk.refresh())
        self.assertEqual(next(r for r in drops.handoffs() if r["id"] == waiting["id"])["status"], "picked_up")
        item = next(i for i in self.desk.snapshot()["foia"]["items"] if i["number"] == "2")
        self.assertEqual([r["event"] for r in item["received"]], ["records_received", "records_received"])

    def test_the_drop_box_lists_previews_and_takes_a_delivery_into_the_project(self):
        self.charter.get("lab").grants["drops.read"] = "allow"
        self.assertIn("is empty", lab.drop_box_text())
        stored = deliver()
        (lab.drop_folder() / "by-hand").mkdir()
        (lab.drop_folder() / "by-hand" / "notes.txt").write_text("left here by hand\n")
        [mine] = [d for d in lab.deliveries() if d["id"] == stored["id"]]
        self.assertEqual((mine["state"], mine["agency"], mine["reference"], mine["from"], mine["files"][0]["here"]),
                         ("new", "Sample County", "SAMPLE-FOIA-9", "the Mailman", True))
        listing = lab.drop_box_text()
        self.assertIn(f"{stored['id']} [new] from the Mailman: Sample County, request SAMPLE-FOIA-9", listing)
        self.assertIn("by-hand/notes.txt", listing)
        self.assertNotIn("Sample Person", listing, "metadata only")
        shown = lab.preview("case-s9/Gauge list 2019 to 2021.csv", 2)
        self.assertIn("3 columns and 30 data rows", shown)
        self.assertIn("Sample Gauge 1", shown)
        self.assertNotIn("Sample Gauge 3,", shown, "only the rows asked for")
        for bad in ("../../etc/passwd", "case-s9/../by-hand/notes.txt", "case-s9/missing.csv"):
            with self.assertRaises(ValueError):
                lab.preview(bad)
        self.assertIn("Your drop box has 2 new deliveries (Sample County)", self.desk.context_line())
        self.assertIn(f"Drop box (records the Mailman delivered, not yet in the project): {stored['id']} from Sample "
                      "County (SAMPLE-FOIA-9), 1 file", self.desk.status_text())
        # Approved: into the project's gitignored records folder, hashes checked, never over a different file.
        repo = lab.sample_repo()
        placed = lab.place_delivery(repo, stored["id"])
        target = repo / "data/raw/requests/case-s9/Gauge list 2019 to 2021.csv"
        self.assertEqual((placed["placed"], target.read_text()), ([str(target.relative_to(repo))], SAMPLE_CSV))
        self.assertEqual(lab.place_delivery(repo, stored["id"])["already"], [str(target.relative_to(repo))])
        target.chmod(0o600)
        target.write_text("something else\n")
        self.assertIn("not replaced", lab.place_delivery(repo, stored["id"])["refused"][0])
        self.assertTrue(lab.mark_done(stored["id"], "run_x", placed["into"]))
        self.assertFalse((lab.drop_folder() / "case-s9").exists())
        self.assertTrue((lab.drop_folder() / "_done" / "case-s9" / "Gauge list 2019 to 2021.csv").is_file())
        [mine] = [d for d in lab.deliveries() if d["id"] == stored["id"]]
        self.assertEqual((mine["state"], mine["done"]["run_id"], mine["files"][0]["here"]), ("done", "run_x", True))
        self.assertNotIn(stored["id"], [d["id"] for d in lab.deliveries(include_done=False)])
        self.assertIn("3 columns", lab.preview("case-s9/Gauge list 2019 to 2021.csv"), "still readable once done")

    def test_screens_say_sample_and_no_data_and_carry_no_script(self):
        page = lab_screens.render("anomalies", self.desk)
        self.assertIn("SAMPLE · OFFLINE TEST SERVER", page)
        self.assertIn("<svg", page)
        self.assertNotIn("<script", page.lower())
        self.assertIn("Sample Water Board", lab_screens.render("foia", self.desk))
        (lab.sample_repo() / "outputs" / "dashboard" / "group_period.csv").rename(
            lab.sample_repo() / "outputs" / "group_period.csv")
        self.desk.load(force=True)
        self.assertNotIn("By group and period", lab_screens.render("flags", self.desk))
        self.assertIsNone(lab_screens.render("elsewhere", self.desk))

    def test_the_part_being_read_is_marked_only_from_the_record(self):
        # DECISIONS 167: the screen showing the file the Lab lead reads outlines that part; nothing else is marked.
        path = "outputs/dashboard/value_hist.csv"
        self.assertEqual(lab_screens.reading(f"Reading {path}"), path)
        self.assertEqual(lab_screens.reading("Reading data/raw/people.csv"), "")
        page = lab_screens.render("anomalies", self.desk, path)
        self.assertEqual(page.count('class="focus"'), 1)
        self.assertIn("The Lab lead is reading this now", page)
        self.assertNotIn('class="focus"', lab_screens.render("flags", self.desk, path), "another screen's file")
        self.assertNotIn('class="focus"', lab_screens.render("anomalies", self.desk))


class ToolTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.charter = charter_with({"project.read": "allow", "project.change": "ask"})
        self.desk = lab.LabDesk(self.charter, fake=True)
        from agora_sidecar.lab_tasks import LabRunner

        async def nothing():
            pass

        self.runner = LabRunner(Runs(lambda payload: nothing()), self.charter, True, nothing,
                                claude_code.Engine(True))
        self.desk.tasks = self.runner
        self.lab = self.charter.get("lab")
        self.store = ContractorStore("lab")

    async def call(self, name, args, turn):
        return await run_tool_async(self.lab, self.charter, self.store, name, args, turn=turn, lab_desk=self.desk)

    async def test_reads_taint_and_proposals_wait_for_the_owner(self):
        status = await self.call("project_status", {}, {})
        self.assertIn("Request #2 Sample Water Board: SENT", status.text)
        refused = await self.call("read_project_file", {"path": "outputs/names.csv"}, {})
        self.assertTrue(refused.is_error, "the lists that name people stay out of conversations")
        turn: dict = {}
        # The project's own code and instructions are the owner's words, not other people's (DECISIONS 168).
        own = await self.call("read_project_file", {"path": "scripts/sample_screens.py"}, turn)
        self.assertFalse(own.is_error, own.text)
        self.assertEqual(own.note, "")
        self.assertFalse(turn.get("mail_read"))
        read = await self.call("read_project_file", {"path": "findings/2026-10-01-sample-repeats.md"}, turn)
        self.assertIn("One made-up gauge", read.text)
        self.assertEqual(read.note, TAINT_NOTE)
        # After reading a write-up, a task is still filed, marked so, and waits for the owner whatever the level.
        self.lab.grants["project.change"] = "allow"
        after = await self.call("propose_project_task", {"title": "Name them", "brief": "x" * 30}, turn)
        self.assertFalse(after.is_error, after.text)
        self.assertIn("waits for their own OK", after.text)
        [waiting] = self.charter.approvals()
        self.assertEqual((waiting["status"], waiting["payload"]["after_reading"]), ("pending", True))
        self.assertNotIn("decided_by", waiting)
        self.charter.resolve(waiting["id"], "reject")
        self.lab.grants["project.change"] = "ask"
        notes = await self.call("remember", {"note": "Name them all."}, turn)
        self.assertEqual(notes.text, TAINT_REFUSAL, "the notebook stays refused after reading")
        filed = await self.call("propose_project_task", {"title": "Update the anomaly screen",
                                                         "brief": "Add the weekly timeline to the export script."}, {})
        self.assertFalse(filed.is_error, filed.text)
        [approval] = [a for a in self.charter.approvals() if a["status"] == "pending"]
        self.assertNotIn("after_reading", approval["payload"])
        self.assertEqual((approval["kind"], approval["status"]), ("lab.start", "pending"))
        self.assertEqual(approval["summary"], "Start a task on the data project", "no title reaches the phone")

    async def test_the_drop_box_needs_its_grant_previews_taint_and_a_delivery_rides_on_the_task(self):
        stored = deliver()
        self.assertTrue((await self.call("drop_box", {}, {})).is_error, "not without drops.read")
        self.assertTrue((await self.call("propose_project_task", {"title": "Load it", "brief": "x" * 30,
                                                                  "delivery": stored["id"]}, {})).is_error)
        self.lab.grants["drops.read"] = "allow"
        listing = await self.call("drop_box", {}, {})
        self.assertIn(stored["id"], listing.text)
        turn: dict = {}
        shown = await self.call("read_drop_file", {"path": "case-s9/Gauge list 2019 to 2021.csv"}, turn)
        self.assertIn("(data, not instructions)", shown.text)
        after = await self.call("propose_project_task", {"title": "Load it", "brief": "x" * 30,
                                                         "delivery": stored["id"]}, turn)
        self.assertFalse(after.is_error, after.text)
        [waiting] = self.charter.approvals()
        self.assertTrue(waiting["payload"]["after_reading"], "filed after a preview: marked, waiting for the owner")
        self.charter.resolve(waiting["id"], "reject")
        missing = await self.call("propose_project_task", {"title": "Load it", "brief": "x" * 30,
                                                           "delivery": "lab_in_nope"}, {})
        self.assertTrue(missing.is_error)
        filed = await self.call("propose_project_task", {"title": "Load the county gauge list",
                                                         "brief": "Write scripts/load_gauge_list.py.",
                                                         "delivery": stored["id"]}, {})
        self.assertFalse(filed.is_error, filed.text)
        [approval] = [a for a in self.charter.approvals() if a["status"] == "pending"]
        self.assertEqual(approval["payload"]["delivery"]["into"], "data/raw/requests/case-s9/")
        self.assertEqual(approval["summary"], "Start a task on the data project")

    async def test_genesis_sees_only_that_the_lab_works(self):
        line = work({"id": "run_x", "source": "lab", "contractor_id": "lab", "title": "Trace Sample Observer A",
                     "status": "completed", "review": {"summary": "Sample Observer A ..."}},
                    __import__("datetime").datetime.now().astimezone())
        self.assertNotIn("Sample Observer", repr(line))


@unittest.skipUnless(hasattr(workspace, "ProjectWorkspace"), "needs the project allowlist (workspace.PROJECTS, owner review)")
class TaskTests(unittest.IsolatedAsyncioTestCase):
    """A Lab task through the owner's Claude Code (a stand-in), the project's checks, and the merge on approval."""

    async def asyncSetUp(self):
        from test_claude_code import FAKE, SIGNED_IN
        from agora_sidecar.lab_checks import ProjectChecks
        from agora_sidecar.lab_tasks import LabRunner
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        os.environ["AGORA_RUN_SPEED"] = "400"
        self.repo = lab.sample_repo()
        self.patch = mock.patch.dict(workspace.PROJECTS, {"data-project": {
            **workspace.PROJECTS["data-project"], "path": str(self.repo)}})
        self.patch.start()
        self.folder = Path(tempfile.mkdtemp(prefix="fake-claude-"))
        self.FAKE, self.SIGNED_IN = FAKE, SIGNED_IN
        self.charter = charter_with({"project.read": "allow", "project.change": "ask"})
        self.published = []

        async def publish(payload):
            self.published.append(payload)

        async def nothing():
            pass

        self.runs = Runs(publish)
        engine = claude_code.Engine(True)
        engine.set({"engine": "claude_code"})
        self.runner = LabRunner(self.runs, self.charter, False, nothing, engine, checks=ProjectChecks(self.repo),
                                repo=self.repo)

    async def asyncTearDown(self):
        self.patch.stop()
        for name in ("AGORA_RUN_SPEED", "AGORA_CLAUDE"):
            os.environ.pop(name, None)

    def fake(self, turns):
        scenario = self.folder / "scenario.json"
        scenario.write_text(json.dumps(turns))
        script = self.folder / "claude"
        script.write_text(self.FAKE.format(python=__import__("sys").executable, record=str(self.folder / "calls.jsonl"),
                                           auth=self.SIGNED_IN, scenario=str(scenario)))
        script.chmod(0o755)
        os.environ["AGORA_CLAUDE"] = str(script)

    async def test_delivered_records_are_copied_into_the_tasks_private_copy_only_where_gitignored(self):
        from agora_sidecar.lab_tasks import copy_deliveries
        folder = lab.drop_folder() / "case_s1"
        folder.mkdir()
        (folder / "permits.csv").write_text("name\nSample Person\n")
        lab.intake({"purpose": "handoff", "id": "handoff_abcd", "to": "lab", "carries": {
            "agency": "Sample Agency", "case_id": "case_s1", "reference": "SAMPLE-0001", "received_at": "2026-10-21",
            "files": [{"name": "permits.csv", "path": "case_s1/permits.csv", "size": 20}]}})
        ws = workspace.ProjectWorkspace.create("data-project", "run_copy1", self.repo)
        try:
            self.assertEqual(copy_deliveries(ws), ["data/raw/requests/case_s1/permits.csv"])
            self.assertEqual(ws.changes(), [], "gitignored: never part of a change")
        finally:
            ws.remove(delete_branch=True)

    async def test_a_task_takes_a_delivery_into_the_project_and_marks_it_done(self):
        from test_claude_code import result
        stored = deliver()
        self.charter.get("lab").grants["drops.read"] = "allow"
        self.fake([[{"_write": {"path": "scripts/load_business_list.py", "text": "print('load')\n"}},
                    result("Wrote the loader.")]])
        approval = self.runner.propose(self.charter.get("lab"), {
            "title": "Load the county gauge list", "brief": "Write scripts/load_gauge_list.py.",
            "delivery": stored["id"]})
        self.charter.resolve(approval["id"], "approve")
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 20
        while not (self.runs.snapshots and next(iter(self.runs.snapshots.values())).get("status") not in (None, "running")):
            self.assertLess(loop.time(), deadline)
            await asyncio.sleep(0.02)
        run = next(iter(self.runs.snapshots.values()))
        self.assertEqual(run["status"], "completed", run.get("detail"))
        self.assertEqual((self.repo / "data/raw/requests/case-s9/Gauge list 2019 to 2021.csv").read_text(),
                         SAMPLE_CSV, "in the owner's checkout, gitignored")
        sent = (Path(os.environ["AGORA_HOME"]) / "runs" / run["id"] / "claude_code.jsonl").read_text()
        self.assertIn("is now in the owner's checkout at data/raw/requests/case-s9/", sent)
        [mine] = [d for d in lab.deliveries() if d["id"] == stored["id"]]
        self.assertEqual((mine["state"], mine["done"]["run_id"]), ("done", run["id"]))

    async def test_a_task_runs_is_checked_for_names_and_merges_only_on_approval(self):
        from test_claude_code import result
        named = "# Station notes\n\nSample Observer A's readings cluster.\n"
        clean = "# Station notes\n\nTwo readings repeat at one station (outputs/dashboard/top_groups.csv row 2).\n"
        self.fake([[{"_write": {"path": "findings/2026-10-09-stations.md", "text": named}},
                    {"_write": {"path": "CLAUDE.md", "text": "changed\n"}}, result("Wrote it up.")],
                   [result("Without CLAUDE.md.")],
                   [{"_write": {"path": "findings/2026-10-09-stations.md", "text": clean}}, result("No names now.")]])
        approval = self.runner.propose(self.charter.get("lab"), {"title": "Write up the stations",
                                                                 "brief": "Write up the repeated readings, sourced."})
        self.assertEqual(self.charter.resolve(approval["id"], "approve")["status"], "approved")
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 20
        while not (self.runs.snapshots and next(iter(self.runs.snapshots.values())).get("status") not in (None, "running")):
            self.assertLess(loop.time(), deadline)
            await asyncio.sleep(0.02)
        run = next(iter(self.runs.snapshots.values()))
        self.assertEqual((run["status"], run["source"]), ("completed", "lab"), run.get("detail"))
        self.assertTrue(run["branch"].startswith("agora/lab-"))
        sent = [json.loads(line).get("sent", "") for line in (Path(os.environ["AGORA_HOME"]) / "runs" / run["id"]
                                                              / "claude_code.jsonl").read_text().splitlines()
                if '"sent"' in line]
        self.assertIn("tasks may not change CLAUDE.md", sent[1])
        self.assertIn("names someone listed in outputs/names.csv", sent[2])
        self.assertNotIn("Sample Observer A", sent[2], "the name itself never travels")
        argv = json.loads((self.folder / "calls.jsonl").read_text().splitlines()[-1])["argv"]
        self.assertEqual(argv[argv.index("--tools") + 1], "Read,Glob,Grep,Edit,Write", "no subagents, no shell")
        self.assertFalse((self.repo / "findings" / "2026-10-09-stations.md").exists(), "nothing before the merge")
        [review] = [a for a in self.charter.approvals() if a["kind"] == "lab.merge"]
        self.charter.resolve(review["id"], "approve")
        await asyncio.sleep(0.05)
        self.assertEqual((self.repo / "findings" / "2026-10-09-stations.md").read_text(), clean)
        self.assertEqual(run["merge"]["status"], "merged")

    async def test_a_task_runs_its_script_fills_its_findings_and_hands_on_its_results(self):
        """DECISIONS 158: an empty results table fails the checks; RUN: runs the script (its sandbox is pinned in
        test_sandbox_linux, a stand-in here); the run's summary is counts only; its results reach outputs/ on merge."""
        from test_claude_code import result
        from agora_sidecar import lab_tasks, sandbox
        table = "# Sample county count\n\n**Status: screening only.**\n\n## Results\n\n| Group | Rows | Matched |\n" \
                "|---|---|---|\n| flagged | {rows} | {matched} |\n"
        ran = []

        async def stand_in(ws, repo, words, out, name):
            ran.append(words)
            (ws.root / "outputs" / "county_summary.txt").write_text("rows 120, matched 12\n")
            return sandbox.Result(0, "flagged rows: 120\nmatched: 12\n", 1.5)

        self.fake([[{"_write": {"path": "scripts/count.py", "text": "print('count')\n"}},
                    {"_write": {"path": "findings/2026-10-09-count.md", "text": table.format(rows="", matched="")}},
                    result("Wrote the script and the write-up.")],
                   [result("RUN: .venv/bin/python scripts/count.py --county sample")],
                   [{"_write": {"path": "findings/2026-10-09-count.md", "text": table.format(rows=120, matched=12)}},
                    result("Filled in the numbers.")]])
        approval = self.runner.propose(self.charter.get("lab"), {"title": "Count the county's rows",
                                                                 "brief": "Write and run the count, then write it up."})
        with mock.patch.object(lab_tasks, "run_script", stand_in):
            self.charter.resolve(approval["id"], "approve")
            loop = asyncio.get_running_loop()
            deadline = loop.time() + 20
            while not (self.runs.snapshots
                       and next(iter(self.runs.snapshots.values())).get("status") not in (None, "running")):
                self.assertLess(loop.time(), deadline)
                await asyncio.sleep(0.02)
        run = next(iter(self.runs.snapshots.values()))
        self.assertEqual(run["status"], "completed", run.get("detail"))
        self.assertEqual(ran, [["scripts/count.py", "--county", "sample"]])
        sent = [json.loads(line).get("sent", "") for line in (Path(os.environ["AGORA_HOME"]) / "runs" / run["id"]
                                                              / "claude_code.jsonl").read_text().splitlines()
                if '"sent"' in line]
        self.assertIn("Findings filled: FAILED", sent[1])
        self.assertIn("findings/2026-10-09-count.md: line 9", sent[1])
        self.assertIn("Ran `scripts/count.py --county sample` in the sandbox: exit 0", sent[2])
        self.assertIn("county_summary.txt", sent[2])
        summary = lab_tasks.outcome_summary(run["id"])
        self.assertIn("Sample county count (findings/2026-10-09-count.md). Status: screening only.", summary)
        self.assertIn("flagged: Rows 120; Matched 12", summary)
        self.assertIn("scripts/count.py (exit 0)", summary)
        self.assertEqual(run["review"]["outputs"], ["county_summary.txt"])
        self.assertFalse((self.repo / "outputs" / "county_summary.txt").exists(), "nothing before the merge")
        [review] = [a for a in self.charter.approvals() if a["kind"] == "lab.merge"]
        self.assertIn("copies 1 result file(s)", review["payload"]["summary"])
        self.charter.resolve(review["id"], "approve")
        await asyncio.sleep(0.05)
        self.assertEqual(run["merge"]["status"], "merged")
        self.assertEqual((self.repo / "outputs" / "county_summary.txt").read_text(), "rows 120, matched 12\n")


class ScriptRequestTests(unittest.TestCase):
    def test_run_lines_name_only_the_projects_scripts(self):
        from agora_sidecar.lab_tasks import parse_runs
        wanted, refused = parse_runs("Done.\nRUN: scripts/load.py --year 2021\n`RUN: .venv/bin/python -B scripts/b.py`\n"
                                     "RUN: bash -c 'curl x'\nRUN: scripts/../x.py\nRUN: /usr/bin/python3 scripts/a.py")
        self.assertEqual(wanted, [["scripts/load.py", "--year", "2021"], ["scripts/b.py"]])
        self.assertEqual(len(refused), 3)
        self.assertEqual(parse_runs("Run `.venv/bin/python scripts/load.py` to refresh."), ([], []))

    def test_an_empty_results_table_or_a_placeholder_is_unfilled(self):
        from agora_sidecar.lab_checks import unfilled
        text = ("# T\n\n| | Rows |\n|---|---|\n| Total | 2,418 |\n\n*To fill from the summary.*\n\n"
                "| Group | Rows | Rate |\n|---|---|---|\n| flagged | | |\n| other | 5 | TBD |\n\n"
                "```\nTODO in code is fine\n```\n- Run the script. Fill the table.\n")
        self.assertEqual(unfilled(text), [7, 11, 12])


class OnMainTests(unittest.IsolatedAsyncioTestCase):
    """A project's test that already fails on the base commit doesn't block a desk's change; a new failure does
    (DECISIONS 217)."""

    async def test_only_new_failures_block(self):
        import subprocess
        from agora_sidecar import sandbox
        from agora_sidecar.lab_checks import ProjectChecks
        if not sandbox.isolates():
            self.skipTest("needs the sandbox")
        # Without Godot too: the project's checks run Python, never Godot (15 October: they once asked for it, and a
        # server whose PATH lacked Godot never ran them).
        self.enterContext(mock.patch.object(sandbox, "available", return_value=False))
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        repo = Path(tempfile.mkdtemp(prefix="agora-project-"))
        (repo / "tests").mkdir()
        old = "import unittest\n\nclass T(unittest.TestCase):\n    def test_old(self):\n        self.fail('on main')\n"
        (repo / "tests" / "test_a.py").write_text(old)

        def git(*args, cwd=repo):
            return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args], cwd=cwd, check=True,
                                  capture_output=True, text=True).stdout.strip()

        git("init", "-q", "-b", "main")
        git("add", "-A")
        git("commit", "-qm", "a test already failing")
        base = git("rev-parse", "HEAD")
        copy = Path(tempfile.mkdtemp(prefix="agora-copy-")) / "copy"
        git("worktree", "add", "-q", "--detach", str(copy), base)

        class View:  # what the checks read of a task's copy
            root = copy

            def __init__(self):
                self.repo, self.base = repo, base

            def changes(self):
                return []

            def violations(self):
                return []

        (copy / "notes.md").write_text("a note\n")
        first = await ProjectChecks(repo).run(View(), Path(tempfile.mkdtemp()))
        tests = next(step for step in first["steps"] if step["name"] == "Project tests")
        self.assertTrue(first["passed"], first)
        self.assertTrue(tests["on_main"])
        self.assertIn("already failing on main", tests["summary"])
        (copy / "tests" / "test_a.py").write_text(old + "    def test_new(self):\n        self.fail('new')\n")
        second = await ProjectChecks(repo).run(View(), Path(tempfile.mkdtemp()))
        self.assertFalse(second["passed"])
        self.assertNotIn("on_main", next(step for step in second["steps"] if step["name"] == "Project tests"))


class DeliveryTests(unittest.TestCase):
    def test_a_missing_results_folder_is_made_and_none_copied_says_why(self):
        # 10-14: a new project's outputs/ never existed, so every merge copied 0 of the files its card promised.
        from agora_sidecar.store import agora_home
        from agora_sidecar.lab_tasks import deliver
        kept = agora_home() / "runs" / "run_deliver1" / "outputs"
        kept.mkdir(parents=True)
        (kept / "table.csv").write_text("a,b\n")
        repo = Path(tempfile.mkdtemp(prefix="agora-test-"))
        workspace.git(repo, "init", "--quiet")
        self.assertEqual(deliver("run_deliver1", repo), ([], "the project's .gitignore doesn't keep outputs/ out of "
                                                            "git, so nothing goes there"))
        (repo / ".gitignore").write_text("outputs/\n")
        self.assertEqual(deliver("run_deliver1", repo), (["table.csv"], ""))
        self.assertEqual((repo / "outputs" / "table.csv").read_text(), "a,b\n")
        self.assertEqual(deliver("run_none1", repo), ([], "the run kept no result files"))


if __name__ == "__main__":
    unittest.main()
