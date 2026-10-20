"""The work ruler (tools/work_ruler.py, docs/plans/work-model-v2.md §6) over a small fixture home: two goals, a few
cards and notices, measured the way the 8-14 Oct baseline was."""
import support  # noqa: F401  (first: temp folders land in this run's folder)

import contextlib
import importlib.util
import io
import json
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parents[2] / "tools" / "work_ruler.py"
spec = importlib.util.spec_from_file_location("work_ruler", TOOL)
ruler = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ruler)


def run(ref: str, verdict: str) -> dict:
    return {"n": 1, "ref": ref, "status": "completed", "verdict": verdict}


def card(id_: str, kind: str, by: str, asked: str, decided: str, who: str = "you", status: str = "approved",
         **payload) -> dict:
    return {"id": id_, "kind": kind, "requested_by": by, "requested_at": f"2026-10-14T{asked}:00+00:00",
            "status": status, "decided_at": f"2026-10-14T{decided}:00+00:00", "decided_by": who, "payload": payload}


class WorkRulerTest(unittest.TestCase):
    def test_baseline_measures(self):
        home = Path(tempfile.mkdtemp())
        # Goal 1 (noticer): two jobs on one board item, 3 runs, ended stopped. Goal 2 (lab): one run, verified.
        jobs = [{"id": "jb_1", "agent_id": "noticer", "item_id": "bi_1", "state": "done", "paused_s": 120.0,
                 "created_at": "2026-10-14T01:00:00+00:00", "runs": [run("run_a", "again"), run("run_b", "done")]},
                {"id": "jb_2", "agent_id": "noticer", "item_id": "bi_1", "state": "stopped",
                 "created_at": "2026-10-14T02:00:00+00:00", "runs": [run("run_c", "")]},
                {"id": "jb_3", "agent_id": "lab", "item_id": "bi_2", "state": "done",
                 "created_at": "2026-10-14T03:00:00+00:00", "runs": [run("run_d", "done")]},
                {"id": "jb_old", "agent_id": "lab", "state": "done",  # outside --since
                 "created_at": "2026-10-01T03:00:00+00:00", "runs": [run("run_x", "done")]}]
        (home / "jobs.json").write_text(json.dumps({"jobs": jobs}))
        (home / "board").mkdir()
        (home / "board" / "items.json").write_text(json.dumps({"items": [
            {"id": "bi_1", "state": "stopped"}, {"id": "bi_2", "state": "verified"}]}))
        (home / "board" / "log").mkdir()
        (home / "board" / "log" / "bi_1.jsonl").write_text("\n".join(json.dumps(e) for e in [
            {"at": "2026-10-14T02:10:00+00:00", "kind": "blocked", "text": "Its done waits for the grader."},
            {"at": "2026-10-14T02:40:00+00:00", "kind": "stop", "text": "Stopping."}]))
        (home / "approvals.json").write_text(json.dumps([
            card("apr_1", "lab.merge", "noticer", "01:30", "01:32", run_id="run_b"),   # 2 min, a change in
            card("apr_2", "board.extend", "noticer", "02:00", "03:00", item_id="bi_1"),  # 60 min, More room
            card("apr_3", "repo.publish", "noticer", "02:05", "02:15"),                # publish: not counted as a card
            card("apr_4", "lab.merge", "lab", "03:10", "03:10", who="charter"),         # applied on its own
            card("apr_5", "lab.merge", "noticer", "02:20", "02:50", status="failed", run_id="run_c")]))  # 30 min
        (home / "finds.json").write_text(json.dumps({"items": [
            {"created_at": "2026-10-14T01:40:00+00:00", "card": {"kind": "job", "id": "jb_1"}},
            {"created_at": "2026-10-14T01:41:00+00:00", "card": {"kind": "run", "id": "run_b"}},
            {"created_at": "2026-10-14T03:05:00+00:00", "card": {"kind": "mail", "id": "case"}}]}))
        (home / "telegram.json").write_text(json.dumps({"chat": "x", "approvals": {
            "apr_2": {"sent_at": "2026-10-14T02:01:00+00:00"}}}))

        report = ruler.measure(home, since=ruler.day("2026-10-08"), now=ruler.day("2026-10-15"))
        o, noticer = report["overall"], report["agents"]["noticer"]
        self.assertEqual((o["goals_ended"], o["runs_per_goal"], o["most_runs"]), (2, 2.0, 3))
        self.assertEqual((o["first_run_done"], o["first_run_graded"]), (1, 1))
        self.assertEqual((o["cards_pressed"], o["cards_not_outward"], o["changes_in"]), (4, 3, 2))
        self.assertEqual(o["card_waits"], {"cards": 4, "median_min": 20.0, "p90_min": 60.0, "total_h": 1.7})
        self.assertEqual((noticer["runs_per_goal"], noticer["most_notices"]), (3.0, 3))  # 2 finds + 1 text
        self.assertEqual(report["notices_not_tied_to_a_goal"], 1)
        self.assertEqual(o["waiting_min"]["your card: More room"], 60.0)
        self.assertEqual(o["waiting_min"]["done held for the grader"], 30.0)
        self.assertEqual(o["waiting_min"]["job paused (limits, a run's approval)"], 2.0)

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ruler.main(["--home", str(home), "--since", "2026-10-08"])
        self.assertIn("noticer", out.getvalue())
        self.assertIn("1 of  2", out.getvalue())

    def test_first_ask_and_needless_notices(self):
        # The 16 Oct dark room, small: a done goal, then the owner's next request to the same agent within 2 h.
        def job(id_, agent, start, end, title, words="", files=(), state="done", **extra) -> dict:
            return {"id": id_, "agent_id": agent, "title": title, "state": state, "asked_in": words,
                    "created_at": f"2026-10-16T{start}:00+00:00",
                    "finished_at": f"2026-10-16T{end}:00+00:00" if end else "",
                    "runs": [run(f"run_{id_}", "done")], "outcome": {"files": list(files)}, **extra}
        home = Path(tempfile.mkdtemp())
        (home / "jobs.json").write_text(json.dumps({"jobs": [
            job("jb_a", "builder", "20:00", "20:10", "Light switch for the office", "add a light switch in the office",
                ["home.gd", "lights_test.gd"]),
            job("jb_g", "builder", "20:12", "", "Light switch for the office", files=["home.gd"], state="running",
                asked_by="genesis"),  # Genesis' own: no owner words, so not the next request
            job("jb_b", "builder", "20:20", "20:30", "Blinds for the study", "still too bright, add blinds",
                ["home.gd"]),
            job("jb_c", "builder", "23:00", "23:10", "Light switch for the study", "a light switch in the study too"),
            job("jb_r", "researcher", "20:15", "20:25", "Office light switch prices",  # another agent: its own ask
                "how much do office light switches cost"),
            job("jb_r2", "researcher", "20:40", "20:50", "Office light switch prices, with sources",
                "redo it with sources")]}))
        (home / "finds.json").write_text(json.dumps({"items": [
            {"created_at": "2026-10-16T20:11:00+00:00", "card": {"kind": "job", "id": "jb_a"}, "status": "withdrawn"},
            {"created_at": "2026-10-16T20:31:00+00:00", "card": {"kind": "job", "id": "jb_b"}, "status": "withdrawn",
             "shown_at": "2026-10-16T20:31:05+00:00"},
            {"created_at": "2026-10-16T23:11:00+00:00", "card": {"kind": "job", "id": "jb_c"}, "status": "delivered",
             "ack": "opened"}]}))

        report = ruler.measure(home, now=ruler.parse("2026-10-16T23:30:00+00:00"))
        self.assertEqual([(r["goal"], r["then"], r["why"]) for r in report["reasked"]],
                         [("jb_a", "jb_b", "same files"), ("jb_r", "jb_r2", "words 0.67")])
        builder, researcher = report["agents"]["builder"], report["agents"]["researcher"]
        # builder: jb_a re-asked (jb_b joins its ask); jb_c came 2.5 h after jb_b, its own ask, too recent to tell
        self.assertEqual((builder["asks"], builder["first_ask_done"], builder["first_ask_too_recent"]), (2, 1, 1))
        self.assertEqual((researcher["asks"], researcher["first_ask_done"]), (1, 0))
        self.assertEqual((builder["most_notices"], builder["needless_notices"]), (1, 1))  # 3 notices, 1 never shown
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ruler.main(["--home", str(home)])
        self.assertIn("Re-asked (builder, 10 min after): Light switch for the office -> Blinds for the study "
                      "(same files)", out.getvalue())
        # Docs, tests and .uid files say nothing about the same ask (NORDIC_LAYOUT.md was in 2 of 5 Mason jobs).
        self.assertEqual(ruler.files_of({"outcome": {"files": ["docs/NORDIC_LAYOUT.md", "tests/home_lights_test.gd",
                                                               "scripts/a.gd.uid", "README.md", "scripts/nordic/a.gd"]}}),
                         {"scripts/nordic/a.gd"})


if __name__ == "__main__":
    unittest.main()


class ArchiveTest(unittest.IsolatedAsyncioTestCase):
    async def test_jobs_past_the_newest_are_kept_for_the_ruler(self):
        # jobs.json keeps the newest 60; the 8-14 Oct baseline could only be measured while it still held them.
        import os
        from agora_sidecar import jobs as jobs_module
        from agora_sidecar.agent import FakeAgent
        from agora_sidecar.charter import Charter
        home = tempfile.mkdtemp()
        os.environ["AGORA_HOME"] = home

        async def publish(_payload):
            pass
        charter = Charter()
        jobs = jobs_module.Jobs(charter, None, FakeAgent(charter), publish, fake=True)
        jobs.items = [{"id": f"jb_{n:08x}", "agent_id": "builder", "state": "done", "runs": [run(f"run_{n}", "done")],
                       "created_at": f"2026-10-14T{n % 24:02d}:00:00+00:00"} for n in range(jobs_module.KEEP + 5)]
        jobs.save()
        self.assertEqual(len(jobs.items), jobs_module.KEEP)
        archived = (Path(home) / jobs_module.ARCHIVE).read_text().splitlines()
        self.assertEqual([json.loads(line)["id"] for line in archived], [f"jb_{n:08x}" for n in range(5)])
        report = ruler.measure(Path(home))
        self.assertEqual(report["kept"]["jobs"], jobs_module.KEEP + 5)
