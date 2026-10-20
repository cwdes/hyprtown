"""The Lab's passing changes applied to the data project on their own (lab_merge.py, DECISIONS 161): only with the grant,
every project check really passed and the commit inside what Lab tasks may change; a dirty checkout waits; Undo
reverts. Against the sample project and a stand-in `claude`, never the owner's real project."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import tempfile
import unittest
from unittest import mock

import test_lab

from agora_sidecar import jobs, reports, workspace
from agora_sidecar.charter import Decision
from agora_sidecar.lab_merge import AUTO_MERGE, refusal

FINDING = "findings/2026-10-09-stations.md"
TEXT = "# Station notes\n\nTwo readings repeat at one station (outputs/dashboard/top_groups.csv row 2).\n"
PASSED = {"passed": True, "fake": False, "steps": [
    {"name": name, "passed": True, "seconds": 0.0, "summary": ""}
    for name in ("Python compiles", "No private names", "Project tests", "Findings filled")]}


class LabMergeTests(unittest.IsolatedAsyncioTestCase):
    """test_lab.TaskTests' setup: the sample project as the owner's checkout, the Lab lead at project.change "ask"."""

    asyncSetUp, asyncTearDown, fake = (test_lab.TaskTests.asyncSetUp, test_lab.TaskTests.asyncTearDown,
                                           test_lab.TaskTests.fake)

    def level(self, decision=Decision("act", report=True)):
        """The Lab lead's "Applies its project changes" at Do and tell me (or `decision`), whatever the committed
        charter says."""
        real = self.charter.decide
        return mock.patch.object(self.charter, "decide", side_effect=lambda contractor, capability, **kw: (
            decision if capability == AUTO_MERGE else real(contractor, capability, **kw)))

    async def run_task(self) -> dict:
        from test_claude_code import result
        self.fake([[{"_write": {"path": FINDING, "text": TEXT}}, result("Wrote up the stations.")]])
        approval = self.runner.propose(self.charter.get("lab"), {"title": "Write up the stations",
                                                                 "brief": "Write up the repeated readings, sourced."})
        self.charter.resolve(approval["id"], "approve")
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 20
        while not (self.runs.snapshots and next(iter(self.runs.snapshots.values())).get("status") not in (None, "running")):
            self.assertLess(loop.time(), deadline)
            await asyncio.sleep(0.02)
        return next(iter(self.runs.snapshots.values()))

    def merges(self):
        return [a for a in self.charter.approvals() if a["kind"] == "lab.merge"]

    async def test_a_passing_change_is_applied_on_its_own_reported_and_undone(self):
        with self.level():
            run = await self.run_task()
        self.assertEqual(run["status"], "completed", run.get("detail"))
        [approval] = self.merges()
        self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
        self.assertTrue(run["merge"]["auto"], "merged before the run said it finished")
        self.assertIn("Applied to your project on its own", run["detail"])
        self.assertEqual((self.repo / FINDING).read_text(), TEXT, "in the owner's checkout")
        [report] = [r for r in reports.recent(10) if r.get("run_id") == run["id"]]
        self.assertEqual(report["undo"]["state"], "available")
        self.assertIn("applied its change to your data project on its own", report["text"])
        self.assertNotIn("Write up the stations", report["text"], "the title can name entities: never in the report")
        # A Job's outcome says it was applied, with the commit and Undo.
        said = jobs.run_result(run)
        self.assertIn("Applied on its own: merged into", said["text"])
        [applied] = [link for link in said["links"] if link["kind"] == "applied"]
        self.assertEqual((applied["run"], applied["path"]), (run["id"], run["merge"]["sha"]))
        # "Analyst, undo that": one new commit puts the file back as it was.
        words = await self.runner.automerge.by_words(self.charter.get("lab"), "Analyst, undo that")
        self.assertIn("Undone", words)
        self.assertFalse((self.repo / FINDING).exists())
        self.assertEqual(run["merge"]["status"], "undone")
        self.assertIn("Undo", workspace.git(self.repo, "log", "-1", "--format=%s"))
        self.assertEqual(reports.get(report["id"])["undo"]["state"], "undone")

    async def test_it_asks_when_the_level_is_lowered(self):
        with self.level(Decision("ask")):
            run = await self.run_task()
        [approval] = self.merges()
        self.assertEqual(approval["status"], "pending")
        self.assertNotIn("merge", run)
        self.assertFalse((self.repo / FINDING).exists())

    async def test_a_dirty_checkout_queues_it_until_the_checkout_is_clean(self):
        readme = self.repo / "README.md"
        before = readme.read_text()
        readme.write_text(before + "\nthe owner's own edit\n")
        with self.level():
            run = await self.run_task()
            [approval] = self.merges()
            self.assertEqual(approval["status"], "pending")
            self.assertIn("uncommitted changes", approval["error"])
            self.assertIn("Waiting for your checkout to be clean", run["detail"])
            self.assertFalse((self.repo / FINDING).exists())
            told = [r for r in reports.recent(10) if "waiting for your checkout to be clean" in r["text"]]
            self.assertEqual(len(told), 1, "told once")
            self.assertEqual(await self.runner.automerge.retry_blocked(), 0, "still dirty: it keeps waiting")
            readme.write_text(before)  # the owner commits or stashes their work
            self.assertEqual(await self.runner.automerge.retry_blocked(), 1)
        [approval] = self.merges()
        self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
        self.assertEqual((self.repo / FINDING).read_text(), TEXT)
        self.assertEqual(len([r for r in reports.recent(10) if "waiting for your checkout" in r["text"]]), 1)

    def test_a_failed_check_or_a_forbidden_file_asks(self):
        lab = self.charter.get("lab")
        base = workspace.git(self.repo, "rev-parse", "HEAD")
        ok = {"base": base, "sha": base, "checks": PASSED}
        with self.level():
            failed = {**ok, "checks": {**PASSED, "passed": False, "steps": [
                {**PASSED["steps"][0], "passed": False}, *PASSED["steps"][1:]]}}
            self.assertEqual(refusal(self.charter, lab, self.repo, failed), "a check didn't pass")
            self.assertIn("didn't really run", refusal(self.charter, lab, self.repo, {**ok, "checks": {**PASSED,
                                                                                                    "fake": True}}))
            self.assertIn("not every check ran", refusal(self.charter, lab, self.repo, {**ok, "checks": {
                **PASSED, "steps": PASSED["steps"][:3]}}))
            tree = tempfile.mkdtemp(prefix="lab-forbidden-")
            workspace.git(self.repo, "worktree", "add", "-q", "-b", "agora/lab-forbidden", tree, base)
            for name in ("CLAUDE.md", ".gitignore"):
                with open(os.path.join(tree, name), "a") as handle:
                    handle.write("changed\n")
            workspace.git(self.repo, "-C", tree, "add", "-A")
            workspace.git(self.repo, "-C", tree, "-c", "user.name=T", "-c", "user.email=t@example.invalid", "commit",
                          "-qm", "forbidden")
            sha = workspace.git(self.repo, "-C", tree, "rev-parse", "HEAD")
            why = refusal(self.charter, lab, self.repo, {**ok, "sha": sha})
            self.assertIn("touches files Lab tasks may not change", why)
            self.assertIn("CLAUDE.md", why)
        self.assertIn("isn't at Do and tell me", refusal(self.charter, lab, self.repo, ok), "no grant: it asks")


if __name__ == "__main__":
    unittest.main()
