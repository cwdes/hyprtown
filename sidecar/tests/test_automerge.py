"""Builder's small world changes merged on its own (automerge.py): only when the charter lets it, every check really
passed and the files are the world's own; before-and-after pictures on the report; Undo takes it back out."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import unittest
from unittest import mock

from test_tasks import TINY_JPEG, git, make_repo

from agora_sidecar import reports
from agora_sidecar.agent import run_tool
from agora_sidecar.automerge import AUTO_MERGE, asks_undo, picture_plan, refusal, test_changes
from agora_sidecar.charter import Charter, Decision
from agora_sidecar.checks import FakeChecks
from agora_sidecar.eyes import FakeEyes, Look, cameras
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore
from agora_sidecar.tasks import FakeTaskModel, TaskRunner

LIGHTS = "scripts/nordic/jetty_lights.gd"


class JettyModel(FakeTaskModel):
    """The offline model, but its scribe changes the Nordic world (the jetty's lights) instead of writing a log."""

    def helper(self, step, brief):
        if "BUILDER_LOG" in brief and step == 0:
            return [self._use("write_file", path=LIGHTS, content="extends RefCounted\n\nconst BRIGHTNESS := 1.4\n")]
        return super().helper(step, brief)


class PassingChecks(FakeChecks):
    """Checks that report a real pass (not the offline stand-in), as the sandboxed ones do when all is well."""

    async def run(self, workspace, out):
        violations = workspace.violations()
        return {"ran": True, "passed": not violations, "violations": violations,
                "steps": [{"name": "Nordic bake", "passed": True, "seconds": 1.0, "summary": "Baked", "excerpt": ""}]}


class Camera(FakeEyes):
    """Writes a tiny JPEG per view where the real eyes would, and remembers what it was asked to take."""

    fake = False

    def __init__(self):
        self.taken = []

    async def look(self, root, repo, out, name, views, bake_first=True):
        self.taken.append(name)
        out.mkdir(parents=True, exist_ok=True)
        look = Look()
        for index, spec in enumerate(cameras(views)):
            path = out / f"{name}_{index}.jpg"
            path.write_bytes(TINY_JPEG)
            look.images.append(path)
            look.labels.append(spec)
        return look

    async def look_at_commit(self, repo, commit, out, name, views):
        return await self.look(repo, repo, out, name, views)


class AutoMergeTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_RUN_SPEED"] = "400"
        self.repo = make_repo()

        async def publish(payload):
            pass

        async def on_approvals():
            pass

        self.charter = Charter()
        self.runner = TaskRunner(Runs(publish), self.charter, fake=True, on_approvals=on_approvals, model=JettyModel(),
                                 checks=PassingChecks(), repo=self.repo, eyes=Camera())
        self.builder = self.charter.get("builder")

    async def asyncTearDown(self):
        os.environ.pop("AGORA_RUN_SPEED", None)

    def tell(self, decision=Decision("act", report=True)):
        """Builder's "Applies its small world changes" at Do and tell me (the owner's grant, data/charter.json), or at
        another level (`decision`), whatever the committed charter says."""
        real = self.charter.decide
        return mock.patch.object(self.charter, "decide", side_effect=lambda contractor, capability, **kw: (
            decision if capability == AUTO_MERGE else real(contractor, capability, **kw)))

    async def wait_for(self, predicate, timeout=10.0):
        deadline = asyncio.get_running_loop().time() + timeout
        while not predicate():
            self.assertLess(asyncio.get_running_loop().time(), deadline, "timed out")
            await asyncio.sleep(0.01)

    async def run_task(self) -> dict:
        result = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", {
            "title": "Brighter jetty lights", "brief": "Make the jetty's lamps brighter; keep where they stand.",
            "budget_usd": 1.0})
        self.assertFalse(result.is_error, result.text)
        start = next(a for a in self.charter.approvals() if a["kind"] == "task.start")
        self.charter.resolve(start["id"], "approve")
        await self.wait_for(lambda: self.runner.runs.snapshots
                            and next(iter(self.runner.runs.snapshots.values()))["status"] != "running")
        return next(iter(self.runner.runs.snapshots.values()))

    def merges(self):
        return [a for a in self.charter.approvals() if a["kind"] == "task.merge"]

    async def test_a_passing_change_in_the_worlds_files_merges_on_its_own_with_pictures_and_undoes(self):
        with self.tell():
            run = await self.run_task()
            await self.wait_for(lambda: run.get("merge", {}).get("status") == "merged"
                                and not run["merge"].get("baking"))
        [approval] = self.merges()
        self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
        self.assertTrue(run["merge"]["auto"])
        self.assertTrue((self.repo / LIGHTS).exists(), "merged into the owner's branch")
        # The report: the change, its pictures before and after (in the Nordic world, at the jetty), and Undo.
        [report] = [item for item in reports.recent(50) if item.get("run_id") == run["id"]]
        self.assertIn("Mason changed “Brighter jetty lights” on its own — before/after", report["text"])
        pair = report["pictures"]["pairs"][0]
        self.assertEqual(pair["view"], "view:Jetty")
        home = self.runner.automerge.runner.runs.folder / run["id"]
        for side in ("before", "after"):
            self.assertTrue(pair[side].startswith("outcome/"))
            self.assertEqual((home / pair[side]).read_bytes(), TINY_JPEG)
        self.assertEqual(self.runner.eyes.taken, ["after", "before"])
        self.assertEqual(report["undo"]["state"], "available")
        self.assertIn(report["pictures"]["artifact_id"], [a["id"] for a in run["artifacts"] if a["kind"] == "pictures"])
        # "Builder, undo that": a new commit puts the file back, and the run and the report say so.
        self.assertIsNotNone(await self.runner.automerge.by_words(self.builder, "Builder, undo that"))
        self.assertFalse((self.repo / LIGHTS).exists())
        self.assertTrue(git(self.repo, "log", "-1", "--format=%s").startswith("Undo Mason's change"))
        self.assertEqual(git(self.repo, "status", "--porcelain"), "")
        self.assertEqual(run["merge"]["status"], "undone")
        self.assertEqual(reports.get(report["id"])["undo"]["state"], "undone")
        self.assertIsNone(await self.runner.automerge.by_words(self.builder, "undo that"), "nothing left to undo")

    async def test_without_the_grant_or_a_real_pass_it_asks(self):
        with self.tell(Decision("ask")):  # the owner set it to Do with my OK
            run = await self.run_task()
        self.assertEqual([a["status"] for a in self.merges()], ["pending"])
        self.assertNotIn("merge", run)
        review = run["review"]
        with self.tell():
            self.assertEqual(refusal(self.charter, self.builder, self.repo, review), "")
            self.assertIn("didn't really run", refusal(self.charter, self.builder, self.repo,
                                                       {**review, "checks": {**review["checks"], "fake": True}}))
            failed = {**review["checks"], "steps": [{**review["checks"]["steps"][0], "passed": False}]}
            self.assertIn("didn't pass", refusal(self.charter, self.builder, self.repo, {**review, "checks": failed}))
            # A commit that reaches beyond the world's own files (the charter) always asks.
            (self.repo / "data" / "charter.json").write_text('{"grants": "mine"}\n')
            git(self.repo, "commit", "-qam", "outside")
            outside = {**review, "base": git(self.repo, "rev-parse", "HEAD~1"), "sha": git(self.repo, "rev-parse", "HEAD")}
            self.assertIn("data/charter.json", refusal(self.charter, self.builder, self.repo, outside))

    def test_a_change_to_what_an_existing_test_checks_asks_and_says_so(self):
        # The owner's 2026-10-09 case (DECISIONS 163): jumping a boardwalk's corners means the edge test must change.
        sea = "\tassert(player.y > 1.2 and off < DECK * 0.5, \"The sea stops the player at the boardwalk's edge.\")\n"
        head = "extends SceneTree\n\nfunc run() -> void:\n\tvar off := edge(0.35)\n"
        passed = {"passed": True, "steps": [{"name": "Nordic smoke test", "passed": True}]}

        def commit(text):
            base = git(self.repo, "rev-parse", "HEAD")
            (self.repo / "tests" / "nordic_test.gd").write_text(text)
            git(self.repo, "add", "-A")
            git(self.repo, "commit", "-qm", "test")
            return {"checks": passed, "base": base, "sha": git(self.repo, "rev-parse", "HEAD")}

        commit(head + sea)
        new = "\tassert(not fell_in, \"Corners can be jumped.\")\n"
        with self.tell():
            self.assertEqual(refusal(self.charter, self.builder, self.repo, commit(head + sea + new)), "",
                             "A new assertion checks more: it merges on its own.")
            early = commit(head + "\treturn\n" + sea + new)
            self.assertIn("changes what an existing test checks", refusal(self.charter, self.builder, self.repo, early),
                          "A return that skips the checks below it asks too.")
            commit(head + sea + new)
            changed = commit(head.replace("0.35", "9.0") + "\tassert(player.y > -5.0, \"Falling in brings you back.\")\n"
                             + new)
            self.assertIn("changes what an existing test checks", refusal(self.charter, self.builder, self.repo, changed))
        self.assertEqual([c["words"] for c in test_changes(self.repo, changed["base"], changed["sha"])], [
            "Builder changed the test “The sea stops the player at the boardwalk's edge” in nordic_test.gd: it used to "
            "check `player.y > 1.2 and off < DECK * 0.5`, now it checks `player.y > -5.0` and says “Falling in brings "
            "you back”.",
            "Builder also changed 1 existing line of nordic_test.gd around its assertions (what they check is set up "
            "there)."])

    def test_where_a_change_is_pictured_and_what_counts_as_undo(self):
        self.assertEqual(picture_plan(["docs/NOTES.md"]), ("", []))
        self.assertEqual(picture_plan(["scripts/nordic/jetty_lights.gd"], "the post's lamp"),
                         ("nordic", ["view:Jetty", "view:route_jetty_post"]))
        self.assertEqual(picture_plan(["shaders/water.gdshader"]), ("nordic", ["view:Overview"]))
        # 16 Oct: the Mason looked straight at the lodge's stair feet with cameras of its own, and the owner got the
        # lodge's front and deck from the words "stairs" and "lodge". Its own views come first, any kind; then no presets.
        stairs = ["-24.5,4.4,14.5 > -28.5,3.1,9.8 @60", "view:home_exterior"]
        self.assertEqual(picture_plan(["scripts/nordic/boardwalks.gd"], "Link the boardwalk to the stairs at the lodge",
                                      stairs), ("nordic", ["-24.5,4.4,14.5 > -28.5,3.1,9.8 @60", "view:home_exterior"]))
        self.assertEqual(picture_plan(["scripts/nordic/boardwalks.gd"], "", ["place:lodge front stair from west 6m"]),
                         ("nordic", ["place:lodge front stair|west|6"]), "a place it named, kept")
        self.assertEqual(picture_plan(["scripts/nordic/interiors/home_wing.gd"], "office lights",
                                      ["place:lodge office | lights off, blinds down"]),
                         ("nordic", ["place:lodge office|||lights off, blinds down"]), "the before in the after's state")
        self.assertEqual(picture_plan(["scripts/nordic/boardwalks.gd"], "the stairs at the lodge", ["not a view"]),
                         ("nordic", ["view:vista_junction", "view:ref_03_lodge_deck"]), "unreadable views: presets")
        for said in ("Builder, undo that", "undo that please", "hey Builder undo it", "take that back", "Revert your last change."):
            self.assertTrue(asks_undo(said), said)
        for said in ("don't undo that", "never undo it", "undo the lamps but keep the jetty", "Genesis, undo that"):
            self.assertFalse(asks_undo(said), said)


if __name__ == "__main__":
    unittest.main()
