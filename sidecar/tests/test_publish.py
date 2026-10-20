"""Publishing to GitHub after merges (publish.py): requests filed after a merge, decided by the user, pushing exactly
the commit shown, fast-forward only; merging GitHub's newer work in, never rebasing; moot requests withdrawn; honest
outcomes. No network: "GitHub" is a bare repository under this run's temp folder (allow_local), or the in-memory
FakeRemote; URLs that look like GitHub are only ever read from config, never fetched."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import tempfile
import time
import types
import unittest
from pathlib import Path

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import publish as publish_module
from agora_sidecar.charter import Charter
from agora_sidecar.publish import Publisher, run_command, run_git, scrub
from agora_sidecar.relay import PHONE, Relay
from agora_sidecar.telegram import FakeTelegram

CHAT = USER = 5551
FORBIDDEN = ("--force", "-f", "--force-with-lease", "--mirror", "--delete", "--tags", "--all", "rebase", "pull")


def git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, check=True).stdout.strip()


def commit(repo, path="notes.txt", text=None, message="change"):
    file = Path(repo) / path
    file.write_text(text if text is not None else (file.read_text() if file.exists() else "") + f"{message}\n")
    git(repo, "add", path)
    git(repo, "-c", "user.name=Test", "-c", "user.email=t@example.invalid", "commit", "-qm", message)
    return git(repo, "rev-parse", "HEAD")


def new_repo():
    """A checkout on main whose upstream is a bare repository standing in for GitHub."""
    root = Path(tempfile.mkdtemp(prefix="agora-publish-"))
    remote, repo = root / "github.git", root / "repo"
    git(root, "init", "-q", "--bare", "-b", "main", str(remote))
    git(root, "init", "-q", "-b", "main", str(repo))
    git(repo, "config", "user.name", "Test")
    git(repo, "config", "user.email", "test@example.invalid")
    commit(repo, "notes.txt", "first\n", "init")
    git(repo, "remote", "add", "origin", str(remote))
    git(repo, "push", "-q", "-u", "origin", "main")
    return root, repo, remote


def other_clone(root, remote, name="other"):
    clone = root / name
    git(root, "clone", "-q", str(remote), str(clone))
    git(clone, "config", "user.name", "Other")
    git(clone, "config", "user.email", "other@example.invalid")
    return clone


class Recorder:
    """The real runner, recording every call: argv, timeout and whether it may use the network."""

    def __init__(self):
        self.calls = []

    def __call__(self, argv, cwd, timeout, *, network=False):
        self.calls.append({"argv": list(argv), "timeout": timeout, "network": network})
        return run_git(argv, cwd, timeout, network=network)


class PublisherCase(unittest.IsolatedAsyncioTestCase):
    fake = False

    async def asyncSetUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.root, self.repo, self.remote = new_repo()
        self.charter = Charter()
        self.runs = types.SimpleNamespace(snapshots={})
        self.published, self.told = [], []
        self.runner = Recorder()
        self.relay = types.SimpleNamespace(notify=lambda *args, **kwargs: self.told.append((args, kwargs)) or "queued")
        self.publisher = self.make()

    def make(self, **options):
        async def publish(payload):
            self.published.append(json.loads(json.dumps(payload)))

        async def on_approvals():
            pass

        # gh is never asked in a test: GitHub's answer on visibility is a stand-in (OnItsOwnTests make it private).
        options = {"repo": self.repo, "relay": self.relay, "allow_local": True, "runner": self.runner,
                   "settle_seconds": 0.0, "visibility": lambda name: ("", "not asked in tests"),
                   **options}  # settling has its own tests (SettleTests)
        return Publisher(self.charter, self.runs, self.fake, publish, on_approvals, **options)

    async def asyncTearDown(self):
        await self.publisher.stop()
        for call in self.runner.calls:
            argv = call["argv"]
            for word in FORBIDDEN:
                if word != "--all" or argv[:2] != ["remote", "get-url"]:  # every URL a remote holds is checked
                    self.assertNotIn(word, argv, argv)
            if argv[0] == "push":
                self.assertFalse(any(part.startswith("+") for part in argv[1:]), argv)
            if argv[0] in ("fetch", "push"):
                self.assertTrue(call["network"], argv)
                self.assertEqual(call["timeout"], publish_module.NET_TIMEOUT)
            else:
                self.assertFalse(call["network"], argv)
            if argv[0] == "merge":
                self.assertIsNone(call["timeout"], "A local merge is never killed part way.")

    async def settle(self):
        for _ in range(50):
            if not self.publisher.jobs:
                return
            await asyncio.gather(*list(self.publisher.jobs), return_exceptions=True)

    def merged(self, run_id="run_aaaa0001", base=""):
        """What Runs.emit tells observers once a task's merge has been built into the world."""
        snapshot = {"id": run_id, "source": "task", "contractor_id": "builder", "review": {"base": base}}
        self.runs.snapshots[run_id] = snapshot
        self.publisher.observe(snapshot, {"type": "run.merge", "merge": {"status": "merged", "baking": False}})

    def pending(self, kind=None):
        return [a for a in self.charter.approvals() if a["status"] == "pending" and (kind is None or a["kind"] == kind)]

    def approval(self, approval_id):
        return next(a for a in self.charter.approvals() if a["id"] == approval_id)

    def remote_tip(self):
        return git(self.remote, "rev-parse", "refs/heads/main")


class PublishTests(PublisherCase):
    async def test_nothing_runs_until_asked(self):
        self.assertEqual(self.runner.calls, [], "No git when the Publisher is made.")
        snapshot = self.publisher.snapshot()
        self.assertEqual((snapshot["type"], snapshot["state"], snapshot["detail"]), ("repo", "unknown", "Not checked yet."))
        self.assertEqual(self.runner.calls, [], "No git for a snapshot.")

    async def test_after_a_merge_a_publish_request_pushes_exactly_its_commit(self):
        before = self.remote_tip()
        sha = commit(self.repo, message="Brighter plaza lamps")
        self.merged()
        await self.settle()
        [request] = self.pending()
        self.assertEqual(request["kind"], "repo.publish")
        self.assertEqual(request["requested_by"], "builder")
        self.assertEqual(request["summary"], "Publish main to GitHub (1 commit)")
        payload = request["payload"]
        self.assertEqual((payload["sha"], payload["remote_sha"], payload["ahead"]), (sha, before, 1))
        self.assertEqual(payload["commits"], [{"sha": sha[:8], "subject": "Brighter plaza lamps"}])
        self.charter.resolve(request["id"], "approve", decided_by=PHONE)
        self.assertEqual(self.publisher.busy, "pushing")
        self.assertEqual(self.approval(request["id"])["outcome"]["state"], "running")
        await self.settle()
        self.assertEqual(self.remote_tip(), sha)
        pushes = [c["argv"] for c in self.runner.calls if c["argv"][0] == "push"]
        self.assertEqual(pushes, [["push", "--porcelain", "origin", f"{sha}:refs/heads/main"]])
        decided = self.approval(request["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))
        self.assertEqual(decided["outcome"]["state"], "done")
        self.assertIn(f"{sha[:8]} is on GitHub", decided["outcome"]["summary"])
        last = self.publisher.snapshot()["last"]
        self.assertEqual((last["action"], last["by"], last["state"]), ("publish", PHONE, "done"))
        self.assertEqual(self.publisher.snapshot()["ahead"], 0)
        self.assertEqual(self.publisher.busy, "")
        self.assertEqual(self.told[-1][0][:2], ("genesis", "Published main to GitHub"))
        # Approving again changes nothing; deciding it is idempotent.
        self.assertEqual(self.charter.resolve(request["id"], "approve")["status"], "approved")

    async def test_a_merge_seen_once_files_once_and_samples_and_bakes_file_nothing(self):
        commit(self.repo)
        observe = self.publisher.observe
        observe({"id": "run_s", "source": "sample"}, {"type": "run.merge", "merge": {"status": "merged", "baking": False}})
        observe({"id": "run_b", "source": "task"}, {"type": "run.merge", "merge": {"status": "merged", "baking": True}})
        observe({"id": "run_r", "source": "task"}, {"type": "run.merge", "merge": {"status": "rejected"}})
        await self.settle()
        self.assertEqual(self.runner.calls, [])
        self.merged("run_once")
        await self.settle()
        self.merged("run_once")
        await self.settle()
        self.assertEqual(len(self.pending()), 1)
        self.assertEqual(sum(c["argv"][0] == "fetch" for c in self.runner.calls), 1, "A run already handled isn't.")
        saved = json.loads((Path(os.environ["AGORA_HOME"]) / "publish.json").read_text())
        self.assertIn("run_once", saved["handled"])

    async def test_without_the_grant_nothing_is_filed(self):
        commit(self.repo)
        self.charter.contractors["builder"].grants.pop("github.publish")
        self.merged()
        await self.settle()
        self.assertEqual(self.pending(), [])
        self.assertEqual(self.runner.calls, [], "Not even a fetch.")

    async def test_github_moved_so_the_push_fails_and_a_merge_is_asked_for(self):
        sha = commit(self.repo, "notes.txt", message="mine")
        self.merged()
        await self.settle()
        [request] = self.pending()
        other = other_clone(self.root, self.remote)
        theirs = commit(other, "theirs.txt", "theirs\n", "Fix CI")
        git(other, "push", "-q", "origin", "main")
        self.charter.resolve(request["id"], "approve")
        await self.settle()
        self.assertEqual(self.remote_tip(), theirs, "Nothing was pushed over GitHub's commit.")
        outcome = self.approval(request["id"])["outcome"]
        self.assertEqual(outcome["state"], "failed")
        self.assertIn("GitHub has newer commits; nothing was pushed", outcome["summary"])
        [sync] = self.pending()
        self.assertEqual(sync["kind"], "repo.sync")
        self.assertEqual((sync["payload"]["sha"], sync["payload"]["remote_sha"]), (sha, theirs))
        self.assertEqual(sync["payload"]["commits"][0]["subject"], "Fix CI")
        self.assertEqual(sync["payload"]["files"], 1)
        self.charter.resolve(sync["id"], "approve")
        self.assertEqual(self.publisher.busy, "syncing")
        await self.settle()
        merged = self.approval(sync["id"])
        self.assertEqual(merged["outcome"]["state"], "done", merged["outcome"])
        parents = git(self.repo, "rev-list", "--parents", "-n", "1", "HEAD").split()[1:]
        self.assertEqual(sorted(parents), sorted([sha, theirs]), "A merge commit with both parents, never a rebase.")
        self.assertEqual(git(self.repo, "log", "-1", "--format=%s"), "Merge GitHub's main")
        self.assertIn("aren't on GitHub yet: a request to publish them is waiting", self.told[-1][0][2])
        self.assertEqual(self.remote_tip(), theirs, "Merging pushes nothing.")
        # main is ahead now: publishing it is asked for next, on exactly the merged tip.
        [chained] = self.pending()
        self.assertEqual(chained["kind"], "repo.publish")
        self.assertEqual((chained["payload"]["sha"], chained["payload"]["remote_sha"], chained["payload"]["ahead"]),
                         (git(self.repo, "rev-parse", "HEAD"), theirs, 2))

    async def test_a_sync_fast_forwards_when_main_has_nothing_new(self):
        other = other_clone(self.root, self.remote)
        theirs = commit(other, "theirs.txt", "theirs\n", "Theirs")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        self.charter.resolve(sync["id"], "approve")
        await self.settle()
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), theirs)
        self.assertIn("fast-forward", self.approval(sync["id"])["outcome"]["summary"])

    async def test_a_conflict_is_undone_and_a_refusal_before_merging_counts_as_clean(self):
        mine = commit(self.repo, "notes.txt", "mine\n", "mine")
        other = other_clone(self.root, self.remote)
        commit(other, "notes.txt", "theirs\n", "theirs")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        self.charter.resolve(sync["id"], "approve")
        await self.settle()
        outcome = self.approval(sync["id"])["outcome"]
        self.assertEqual(outcome["state"], "failed")
        self.assertIn("nothing was merged (the merge was undone)", outcome["summary"])
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), mine)
        self.assertNotEqual(subprocess.run(["git", "rev-parse", "-q", "--verify", "MERGE_HEAD"], cwd=self.repo).returncode, 0)
        self.assertEqual(git(self.repo, "status", "--porcelain", "--untracked-files=no"), "")
        # GitHub adds a file this checkout has untracked: git refuses before starting, and that is clean.
        commit(other, "fresh.txt", "theirs\n", "fresh")
        git(other, "push", "-q", "origin", "main")
        git(self.repo, "reset", "-q", "--hard", git(self.repo, "rev-parse", "origin/main"))
        (self.repo / "fresh.txt").write_text("mine, untracked\n")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        self.charter.resolve(sync["id"], "approve")
        await self.settle()
        outcome = self.approval(sync["id"])["outcome"]
        self.assertEqual(outcome["state"], "failed")
        self.assertIn("Git refused to merge before starting, so nothing changed", outcome["summary"])

    async def test_a_dirty_tree_waits(self):
        other = other_clone(self.root, self.remote)
        commit(other, "theirs.txt", "theirs\n", "theirs")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        (self.repo / "notes.txt").write_text("edited, not committed\n")
        decided = self.charter.resolve(sync["id"], "approve")
        self.assertEqual(decided["status"], "pending")
        self.assertIn("uncommitted changes (1 file)", decided["error"])
        self.assertEqual(self.publisher.busy, "")

    async def test_one_request_at_most_and_moot_ones_are_withdrawn(self):
        commit(self.repo, message="one")
        self.merged("run_1")
        await self.settle()
        [first] = self.pending()
        second_sha = commit(self.repo, message="two")
        self.merged("run_2")
        await self.settle()
        [second] = self.pending()
        self.assertEqual(second["payload"]["sha"], second_sha)
        old = self.approval(first["id"])
        self.assertEqual((old["status"], old["withdrawn"], old["error"], old["decided_by"]),
                         ("failed", True, "Replaced by a newer request.", "Hyprtown"))
        # The user publishes from About by their own click: the waiting request no longer applies.
        state = await self.publisher.refresh(fetch=True)
        self.assertIsNone(await self.publisher.handle({"type": "repo", "action": "publish", "sha": state["sha"],
                                                       "remote_sha": state["remote_sha"]}))
        await self.settle()
        self.assertEqual(self.remote_tip(), second_sha)
        self.assertEqual(self.publisher.snapshot()["last"]["by"], "you")
        withdrawn = self.approval(second["id"])
        self.assertTrue(withdrawn["withdrawn"])
        self.assertEqual(withdrawn["error"], publish_module.MOOT)
        self.assertEqual(self.pending(), [])

    async def test_already_on_github_and_stale_clicks_are_refused(self):
        commit(self.repo)
        self.merged()
        await self.settle()
        [request] = self.pending()
        git(self.repo, "push", "-q", "origin", "main")  # the user pushed it themselves
        decided = self.charter.resolve(request["id"], "approve")
        self.assertEqual((decided["status"], decided["error"]), ("failed", "Already on GitHub: nothing to push."))
        self.assertNotIn("push", [c["argv"][0] for c in self.runner.calls])
        state = await self.publisher.refresh(fetch=True)
        reply = await self.publisher.handle({"type": "repo", "action": "publish", "sha": "0" * 40,
                                             "remote_sha": state["remote_sha"]})
        self.assertEqual((reply["type"], reply["notice"]), ("repo", publish_module.STALE))
        reply = await self.publisher.handle({"type": "repo", "action": "publish", "sha": "not a sha", "remote_sha": ""})
        self.assertIn("nothing was done", reply["notice"])

    async def test_a_second_decision_in_the_same_tick_waits(self):
        commit(self.repo)
        self.merged()
        await self.settle()
        [request] = self.pending()
        self.publisher.busy = "fetching"  # About's check of GitHub doesn't stand in the way of a decision
        self.assertEqual(self.charter.resolve(request["id"], "approve")["status"], "approved")
        self.assertEqual(self.publisher.busy, "pushing")
        with self.assertRaises(publish_module.RetryLater):
            self.publisher.approve_publish({"id": "apr_00000000", "payload": request["payload"]})
        await self.settle()
        self.assertEqual((self.publisher.busy, self.approval(request["id"])["outcome"]["state"]), ("", "done"))

    async def test_a_handler_that_cannot_read_the_repository_records_why(self):
        commit(self.repo)
        self.merged()
        await self.settle()
        [request] = self.pending()

        def broken(argv, cwd, timeout, *, network=False):
            if argv[0] == "rev-parse":
                raise OSError("disk unplugged")
            return self.runner(argv, cwd, timeout, network=network)

        self.publisher.runner = broken
        with self.assertLogs("agora", "ERROR"):
            decided = self.charter.resolve(request["id"], "approve")
        self.assertEqual(decided["status"], "failed")
        self.assertEqual(decided["error"], "Couldn't check the repository: disk unplugged")
        self.assertEqual(self.publisher.busy, "")

    async def test_a_restart_marks_a_running_push_interrupted_without_git(self):
        commit(self.repo)
        self.merged()
        await self.settle()
        [request] = self.pending()
        approvals = self.charter.approvals()
        approvals[-1].update(status="approved", outcome={"state": "running", "summary": "Pushing…"})
        (Path(os.environ["AGORA_HOME"]) / "approvals.json").write_text(json.dumps(approvals))
        self.publisher.history.append({"id": request["id"], "action": "publish", "state": "running"})
        self.publisher._save()
        runner = Recorder()
        again = self.make(runner=runner)
        self.assertEqual(runner.calls, [])
        self.assertEqual(self.approval(request["id"])["outcome"]["state"], "interrupted")
        self.assertEqual(again.snapshot()["last"]["state"], "interrupted")


class SettleTests(PublisherCase):
    """DECISIONS 259: one publish request once the Mason's work settles, and a waiting one that can no longer go is
    withdrawn, saying why, its successor replacing it without ringing again."""

    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.clock = [1000.0]
        await self.publisher.stop()
        self.publisher = self.make(settle_seconds=publish_module.SETTLE_SECONDS, clock=lambda: self.clock[0])
        self.mason = types.SimpleNamespace(items=[])
        self.publisher.agent_jobs = self.mason

    async def later(self, seconds):
        self.clock[0] += seconds
        await self.publisher.tick()
        await self.settle()

    async def test_merges_settle_into_one_request(self):
        commit(self.repo, message="lamps")
        self.merged("run_1")
        await self.settle()
        self.assertEqual(self.pending(), [])
        self.assertFalse(any(c["argv"][0] == "fetch" for c in self.runner.calls), "Nothing asked of GitHub yet.")
        # The Mason goes on with another job: the request waits for it, and its merge too.
        self.mason.items.append({"id": "jb_2", "agent_id": "builder", "state": "running"})
        await self.later(400)
        self.assertEqual(self.pending(), [])
        sha = commit(self.repo, message="blinds")
        self.merged("run_2")
        self.mason.items[0]["state"] = "done"
        await self.later(240)
        self.assertEqual(self.pending(), [], "Not five quiet minutes since the last merge yet.")
        # A restart keeps the settle under way.
        await self.publisher.stop()
        self.publisher = self.make(settle_seconds=publish_module.SETTLE_SECONDS, clock=lambda: self.clock[0])
        self.publisher.agent_jobs = self.mason
        await self.later(70)
        [request] = self.pending()
        self.assertEqual((request["payload"]["sha"], request["payload"]["ahead"]), (sha, 2))
        self.assertEqual([c["subject"] for c in request["payload"]["commits"]], ["blinds", "lamps"])
        self.assertNotIn("replaces", request["payload"])

    async def test_a_busy_mason_holds_it_two_hours_at_most(self):
        commit(self.repo)
        self.merged("run_1")
        self.mason.items.append({"id": "jb_2", "agent_id": "builder", "state": "proposed"})  # queued on its card
        await self.later(publish_module.SETTLE_MOST - 60)
        self.assertEqual(self.pending(), [])
        await self.later(61)
        self.assertEqual(len(self.pending()), 1)

    async def test_a_request_whose_branch_moved_is_withdrawn_and_its_successor_replaces_it(self):
        await self.publisher.stop()
        self.publisher = self.make()  # files at once (settle 0) ...
        first_sha = commit(self.repo, message="one")
        self.merged("run_1")
        await self.settle()
        [first] = self.pending()
        self.publisher.settle_seconds = publish_module.SETTLE_SECONDS  # ... then settles as on the server
        self.publisher.clock = lambda: self.clock[0]
        self.publisher.agent_jobs = self.mason
        # main moves on (the owner pulls GitHub's work in, say): a press could only be refused, so it goes now.
        commit(self.repo, message="pulled")
        self.assertEqual(await self.publisher.check_stale(), 1)
        old = self.approval(first["id"])
        self.assertEqual((old["status"], old["withdrawn"]), ("failed", True))
        self.assertEqual(old["error"], publish_module.MOVED.format(branch="main"))
        self.assertEqual(first["payload"]["sha"], first_sha)
        # Once the Mason's work is quiet a fresh request follows, replacing the old one: the world and the phone
        # don't ring for it again.
        await self.later(publish_module.SETTLE_SECONDS)
        [fresh] = self.pending()
        self.assertEqual((fresh["payload"]["replaces"], fresh["payload"]["ahead"]), (first["id"], 2))
        self.assertEqual(self.publisher.replaces, "")
        self.assertEqual(await self.publisher.check_stale(), 0, "A request that still fits stays.")


class StaleAndReplacedTests(PublisherCase):
    """A waiting request that GitHub moved under goes; a merge of GitHub's work never replaces a publish silently; a
    settle survives GitHub being unreadable (and a restart) until a request is filed."""

    async def test_github_moved_so_the_waiting_request_goes(self):
        commit(self.repo, message="mine")
        self.merged()
        await self.settle()
        [request] = self.pending()
        other = other_clone(self.root, self.remote)
        commit(other, "theirs.txt", "theirs\n", "Fix CI")
        git(other, "push", "-q", "origin", "main")
        self.assertEqual(await self.publisher.check_stale(), 0, "Not seen until this checkout fetches.")
        git(self.repo, "fetch", "-q", "origin")
        self.assertEqual(await self.publisher.check_stale(), 1)
        gone = self.approval(request["id"])
        self.assertEqual((gone["withdrawn"], gone["error"]), (True, publish_module.GITHUB_MOVED))

    async def test_a_merge_of_github_s_work_always_rings(self):
        commit(self.repo, message="mine")
        self.merged("run_1")
        await self.settle()
        [publish] = self.pending()
        other = other_clone(self.root, self.remote)
        commit(other, "theirs.txt", "theirs\n", "Fix CI")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending()
        self.assertEqual(sync["kind"], "repo.sync")
        self.assertNotIn("replaces", sync["payload"], "Another question: it rings.")
        self.assertEqual(self.approval(publish["id"])["error"], publish_module.REPLACED)
        # Nor after a stale publish was withdrawn: only a publish of the same branch replaces it silently.
        self.publisher.replaces = publish["id"]
        commit(other, "more.txt", "more\n", "More")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [again] = self.pending()
        self.assertNotIn("replaces", again["payload"])

    async def test_github_unreadable_right_after_a_withdrawal_keeps_the_settle(self):
        clock = [5000.0]
        first_sha = commit(self.repo, message="one")
        self.merged("run_1")
        await self.settle()
        [first] = self.pending()
        self.publisher.settle_seconds, self.publisher.clock = publish_module.SETTLE_SECONDS, lambda: clock[0]
        commit(self.repo, message="pulled")  # main moves on: the waiting request goes, a fresh one is to follow
        self.assertEqual(await self.publisher.check_stale(), 1)
        real = self.publisher.runner

        def offline(argv, cwd, timeout, *, network=False):
            if argv[0] == "fetch":
                return subprocess.CompletedProcess(argv, 128, "", "fatal: unable to access GitHub")
            return real(argv, cwd, timeout, network=network)
        self.publisher.runner = offline
        await self.publisher.tick()
        self.assertEqual(self.pending(), [])
        waiting = self.publisher.settling
        self.assertEqual((waiting["tries"], waiting["retry_at"]), (1, clock[0] + publish_module.RETRY_FIRST))
        clock[0] += 30
        await self.publisher.tick()
        self.assertEqual(self.publisher.settling["tries"], 1, "Backing off: not asked again yet.")
        # A restart keeps it, and once GitHub answers the fresh request follows, replacing the withdrawn one.
        await self.publisher.stop()
        self.publisher = self.make(settle_seconds=publish_module.SETTLE_SECONDS, clock=lambda: clock[0])
        self.assertEqual((self.publisher.settling["tries"], self.publisher.replaces), (1, first["id"]))
        clock[0] += publish_module.RETRY_FIRST
        await self.publisher.tick()
        [fresh] = self.pending()
        self.assertEqual((fresh["payload"]["replaces"], fresh["payload"]["ahead"]), (first["id"], 2))
        self.assertNotEqual(fresh["payload"]["sha"], first_sha)
        self.assertIsNone(self.publisher.settling)


class MergeClickTests(PublisherCase):
    """About's "Merge GitHub's changes": the user's own click on the exact commits the card shows."""

    def diverge(self, path="theirs.txt", text="theirs\n", mine_path="notes.txt", mine_text=None):
        mine = commit(self.repo, mine_path, mine_text, "mine")
        other = other_clone(self.root, self.remote)
        theirs = commit(other, path, text, "Fix CI")
        git(other, "push", "-q", "origin", "main")
        return mine, theirs, other

    async def click(self, state=None, **changes):
        state = state or await self.publisher.refresh(fetch=True)
        return await self.publisher.handle({"type": "repo", "action": "sync", "sha": state["sha"],
                                            "remote_sha": state["remote_sha"], **changes})

    def merges(self):
        return [c["argv"] for c in self.runner.calls if c["argv"][0] == "merge"]

    async def test_a_click_merges_github_s_changes_then_asks_to_publish(self):
        mine, theirs, _ = self.diverge()
        state = await self.publisher.refresh(fetch=True)
        self.assertEqual((state["ahead"], state["behind"], state["warning"]), (1, 1, ""))
        self.assertIsNone(await self.click(state))
        self.assertEqual(self.publisher.busy, "syncing")
        await self.settle()
        parents = git(self.repo, "rev-list", "--parents", "-n", "1", "HEAD").split()[1:]
        self.assertEqual(sorted(parents), sorted([mine, theirs]), "A merge commit with both parents, never a rebase.")
        last = self.publisher.snapshot()["last"]
        self.assertEqual((last["action"], last["by"], last["state"]), ("sync", "you", "done"))
        self.assertEqual(self.remote_tip(), theirs, "Merging pushes nothing.")
        [request] = self.pending()  # no approval for the click itself; publishing is asked for next
        self.assertEqual((request["kind"], request["payload"]["sha"]), ("repo.publish", git(self.repo, "rev-parse", "HEAD")))
        self.assertIn("a request to publish them is waiting", self.told[-1][0][2])
        self.assertEqual(self.publisher.busy, "")

    async def test_a_fast_forward_click_leaves_nothing_to_publish(self):
        other = other_clone(self.root, self.remote)
        theirs = commit(other, "theirs.txt", "theirs\n", "Theirs")
        git(other, "push", "-q", "origin", "main")
        self.assertIsNone(await self.click())
        await self.settle()
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), theirs)
        self.assertEqual(self.merges(), [["merge", "--ff-only", "--quiet", theirs]])
        self.assertEqual(self.pending(), [], "Nothing of main's own to publish.")

    async def test_a_conflicting_click_is_undone_and_the_checkout_left_clean(self):
        mine, _, _ = self.diverge("notes.txt", "theirs\n", "notes.txt", "mine\n")
        self.assertIsNone(await self.click())
        await self.settle()
        last = self.publisher.snapshot()["last"]
        self.assertEqual(last["state"], "failed")
        self.assertIn("nothing was merged (the merge was undone)", last["detail"])
        self.assertIn("Couldn't merge GitHub's changes", self.told[-1][0][1])
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), mine)
        self.assertNotEqual(subprocess.run(["git", "rev-parse", "-q", "--verify", "MERGE_HEAD"], cwd=self.repo).returncode, 0)
        self.assertFalse((self.repo / ".git" / "index.lock").exists())
        self.assertEqual(git(self.repo, "status", "--porcelain", "--untracked-files=no"), "")
        self.assertEqual(self.pending(), [], "A failed merge asks nothing more.")

    async def test_a_click_is_refused_unless_everything_is_as_shown(self):
        mine, theirs, other = self.diverge()
        state = await self.publisher.refresh(fetch=True)
        # GitHub moved after the card was drawn.
        reply = await self.click(state, remote_sha="0" * 40)
        self.assertEqual(reply["notice"], publish_module.STALE)
        # Uncommitted changes to tracked files.
        (self.repo / "notes.txt").write_text("edited, not committed\n")
        reply = await self.click(state)
        self.assertIn("uncommitted changes (1 file)", reply["notice"])
        git(self.repo, "checkout", "-q", "--", "notes.txt")
        # A merge of the user's own already under way.
        git(self.repo, "merge", "--no-commit", "--no-ff", "-q", theirs)
        reply = await self.click(state)
        self.assertIn("in the middle of a merge", reply["notice"])
        git(self.repo, "merge", "--abort")
        # A merged world baking.
        self.runs.snapshots["run_bake"] = {"id": "run_bake", "merge": {"status": "merged", "baking": True}}
        reply = await self.click(state)
        self.assertIn("being built", reply["notice"])
        del self.runs.snapshots["run_bake"]
        # A rebase or git am of the user's own stopped part way, the branch still checked out.
        (self.repo / ".git" / "rebase-apply").mkdir()
        reply = await self.click(state)
        self.assertIn("in the middle of a rebase or git am", reply["notice"])
        (self.repo / ".git" / "rebase-apply").rmdir()
        # Not on the branch.
        git(self.repo, "checkout", "-q", "--detach")
        reply = await self.click(state)
        self.assertIn("Check out main", reply["notice"])
        git(self.repo, "checkout", "-q", "main")
        self.assertEqual(self.merges(), [], "Nothing was merged by any refused click.")
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), mine)
        self.assertEqual(self.publisher.busy, "")
        # As shown: it goes.
        self.assertIsNone(await self.click(state))
        await self.settle()
        self.assertEqual(self.publisher.snapshot()["last"]["state"], "done")

    async def test_a_restart_during_a_merge_says_where_to_look_not_github(self):
        self.publisher.history.append({"id": "click-1", "action": "sync", "by": "you", "state": "running"})
        self.publisher._save()
        again = self.make(runner=Recorder())
        last = again.snapshot()["last"]
        self.assertEqual(last["state"], "interrupted")
        self.assertIn("git status", last["detail"])
        self.assertNotIn("reached GitHub", last["detail"])

    async def test_a_task_merge_waits_while_github_s_changes_merge_in(self):
        from agora_sidecar.tasks import TaskRunner

        runner = types.SimpleNamespace(publisher=types.SimpleNamespace(busy="syncing"))
        with self.assertRaises(publish_module.RetryLater):
            TaskRunner.approve_merge(runner, {"payload": {}})


class AuthorityTests(PublisherCase):
    """A merge that would change the charter or the Agora server says so before anyone decides."""

    def test_the_words(self):
        authority = publish_module.authority
        self.assertEqual(authority(["README.md", "scripts/nordic/boardwalks.gd"]), {"touches": [], "warning": ""})
        self.assertEqual(authority(["data/charter.json", "README.md", "sidecar/agora_sidecar/tasks.py"]),
                         {"touches": ["data/charter.json", "sidecar/agora_sidecar/tasks.py"],
                          "warning": "This brings in changes to the charter and the Hyprtown server; the server will ask "
                                     "to restart."})
        self.assertEqual(authority(["data/charter.json"])["warning"],
                         "This brings in changes to the charter; the server will ask to restart.")
        self.assertEqual(authority(["sidecar/tests/test_x.py"])["warning"],
                         "This brings in changes to the Hyprtown server.", "Tests alone don't restart it.")
        self.assertEqual(authority(["sidecar/uv.lock"], done=True)["warning"],
                         "This brought in changes to the Hyprtown server; the server asks to restart.")
        self.assertEqual(len(authority([f"sidecar/agora_sidecar/m{i}.py" for i in range(20)])["touches"]), 8)

    async def test_a_request_and_the_card_say_so_and_the_outcome_too(self):
        commit(self.repo, message="mine")
        other = other_clone(self.root, self.remote)
        (other / "data").mkdir()
        (other / "sidecar" / "agora_sidecar").mkdir(parents=True)
        commit(other, "data/charter.json", "{}\n", "Charter")
        commit(other, "sidecar/agora_sidecar/sandbox.py", "# looser\n", "Server")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        words = "This brings in changes to the charter and the Hyprtown server; the server will ask to restart."
        self.assertEqual(sync["payload"]["warning"], words)
        self.assertEqual(sync["payload"]["touches"], ["data/charter.json", "sidecar/agora_sidecar/sandbox.py"])
        self.assertEqual(self.publisher.snapshot()["warning"], words, "About shows it next to its merge button.")
        self.charter.resolve(sync["id"], "approve")
        await self.settle()
        self.assertIn("This brought in changes to the charter and the Hyprtown server; the server asks to restart.",
                      self.approval(sync["id"])["outcome"]["summary"])

    async def test_a_name_git_would_quote_still_counts(self):
        other = other_clone(self.root, self.remote)
        (other / "sidecar" / "agora_sidecar").mkdir(parents=True)
        commit(other, "sidecar/agora_sidecar/caf\u00e9 \"x\".py", "x\n", "quoted")
        git(other, "push", "-q", "origin", "main")
        state = await self.publisher.refresh(fetch=True)
        self.assertEqual(state["touches"], ["sidecar/agora_sidecar/caf\u00e9 \"x\".py"])
        self.assertEqual(state["warning"], "This brings in changes to the Hyprtown server; the server will ask to restart.")

    async def test_the_outcome_counts_every_file_not_only_those_shown(self):
        commit(self.repo, message="mine")
        other = other_clone(self.root, self.remote)
        (other / "sidecar" / "agora_sidecar").mkdir(parents=True)
        for i in range(publish_module.SHOWN_PATHS):  # these sort first and don't restart the server
            commit(other, f"sidecar/a{i}.txt", "x\n", f"note {i}")
        commit(other, "sidecar/agora_sidecar/server_x.py", "x\n", "code")
        git(other, "push", "-q", "origin", "main")
        state = await self.publisher.refresh(fetch=True)
        self.assertNotIn("sidecar/agora_sidecar/server_x.py", state["touches"])
        self.assertIn("will ask to restart", state["warning"])
        self.assertIsNone(await self.publisher.handle({"type": "repo", "action": "sync", "sha": state["sha"],
                                                       "remote_sha": state["remote_sha"]}))
        await self.settle()
        self.assertIn("the server asks to restart", self.publisher.snapshot()["last"]["detail"])

    async def test_moving_a_server_file_away_still_counts(self):
        other = other_clone(self.root, self.remote)
        (other / "sidecar").mkdir()
        commit(other, "sidecar/keep.py", "x\n", "add")
        git(other, "push", "-q", "origin", "main")
        git(self.repo, "pull", "-q", "--ff-only")  # set up only: this checkout has sidecar/keep.py too
        git(other, "mv", "sidecar/keep.py", "elsewhere.py")
        git(other, "-c", "user.name=O", "-c", "user.email=o@example.invalid", "commit", "-qm", "move")
        git(other, "push", "-q", "origin", "main")
        state = await self.publisher.refresh(fetch=True)
        self.assertIn("sidecar/keep.py", state["touches"])
        self.runner.calls = [c for c in self.runner.calls if c["argv"][0] != "pull"]


class WhereItGoesTests(PublisherCase):
    def configure(self, *settings):
        for key, value in settings:
            git(self.repo, "config", key, value)

    async def read(self):
        publisher = self.make(allow_local=False)
        return await publisher.refresh(fetch=False)

    async def test_only_github_both_ways(self):
        git(self.repo, "remote", "set-url", "origin", "https://gitlab.example/o/r.git")
        self.assertEqual((await self.read())["state"], "not_github")
        git(self.repo, "remote", "set-url", "origin", "https://github.com/cwdes/hyprtown.git")
        state = await self.read()
        self.assertEqual((state["state"], state["url"]), ("ready", "https://github.com/cwdes/hyprtown"))
        self.configure(("remote.origin.pushurl", "https://evil.example/x.git"))
        self.assertEqual((await self.read())["state"], "not_github", "A pushurl elsewhere.")
        git(self.repo, "config", "--unset", "remote.origin.pushurl")
        self.configure(("url.https://evil.example/.pushInsteadOf", "https://github.com/"))
        self.assertEqual((await self.read())["state"], "not_github", "An insteadOf rewriting the push.")
        git(self.repo, "config", "--remove-section", "url.https://evil.example/")
        self.configure(("remote.origin.pushurl", "git@github.com:someone-else/agent-agora.git"))
        self.assertEqual((await self.read())["state"], "not_github", "Another GitHub repository.")
        git(self.repo, "config", "--unset", "remote.origin.pushurl")
        git(self.repo, "config", "--add", "remote.origin.pushurl", "https://github.com/cwdes/hyprtown.git")
        git(self.repo, "config", "--add", "remote.origin.pushurl", "https://evil.example/x.git")
        self.assertEqual((await self.read())["state"], "not_github", "A second pushurl: git pushes to both.")
        git(self.repo, "config", "--unset-all", "remote.origin.pushurl")
        git(self.repo, "config", "--add", "remote.origin.url", "https://evil.example/x.git")
        self.assertEqual((await self.read())["state"], "not_github", "A second url, also pushed to without a pushurl.")
        git(self.repo, "config", "--unset-all", "remote.origin.url")
        git(self.repo, "config", "remote.origin.url", "https://github.com/cwdes/hyprtown.git")
        self.assertEqual((await self.read())["state"], "ready")
        git(self.repo, "config", "branch.main.remote", "--all")
        self.assertEqual((await self.read())["state"], "no_upstream", "A remote name git would read as an option.")
        self.assertFalse(any(c["argv"][0] in ("fetch", "push") for c in self.runner.calls))

    async def test_no_upstream_and_detached(self):
        git(self.repo, "branch", "--unset-upstream")
        self.assertEqual((await self.read())["state"], "no_upstream")
        git(self.repo, "checkout", "-q", "--detach")
        self.assertEqual((await self.read())["state"], "detached")

    async def test_user_info_is_never_shown(self):
        secret = "ghp_" + "S3cr3t" * 6
        git(self.repo, "remote", "set-url", "origin", f"https://owner:{secret}@github.com/cwdes/hyprtown.git")
        def offline(argv, cwd, timeout, *, network=False):
            if network:  # never reach github.com from a test: GitHub refuses, quoting the URL as git does
                return subprocess.CompletedProcess(argv, 128, "", f"fatal: unable to access "
                                                   f"'https://owner:{secret}@github.com/cwdes/hyprtown.git/': 403")
            return self.runner(argv, cwd, timeout, network=network)

        publisher = self.make(allow_local=False, runner=offline)
        await publisher.refresh(fetch=False)
        await publisher.consider()
        self.assertIn("Couldn't reach GitHub", publisher.snapshot()["fetch_error"])
        everything = json.dumps([publisher.snapshot(), self.published, self.charter.approvals(), self.told])
        self.assertNotIn(secret, everything)
        self.assertEqual(publisher.snapshot()["url"], "https://github.com/cwdes/hyprtown")
        self.assertEqual(scrub(f"fatal: unable to access 'https://owner:{secret}@github.com/x/': 403"),
                         "fatal: unable to access 'https://github.com/x/': 403")

    async def test_a_fetch_that_hangs_is_said_and_the_link_names_github_s_branch(self):
        git(self.repo, "remote", "set-url", "origin", "https://github.com/cwdes/hyprtown.git")
        git(self.repo, "config", "branch.main.merge", "refs/heads/trunk")  # GitHub's name for it differs

        def offline(argv, cwd, timeout, *, network=False):
            if argv[0] == "fetch":
                raise subprocess.TimeoutExpired(argv, timeout)
            if argv[0] == "push":  # never reach github.com from a test: say it went through
                return subprocess.CompletedProcess(argv, 0, "", "")
            return self.runner(argv, cwd, timeout, network=network)

        publisher = self.make(allow_local=False, runner=offline)
        state = await publisher.refresh(fetch=True)
        self.assertEqual(state["state"], "ready", "A check that timed out still shows what this checkout knows.")
        self.assertIn("didn't answer within 60 seconds", state["fetch_error"])
        self.assertEqual(publisher.busy, "")
        reply = await publisher.handle({"action": "publish", "sha": state["sha"], "remote_sha": ""})
        self.assertIsNone(reply)
        await asyncio.gather(*list(publisher.jobs), return_exceptions=True)
        args, kwargs = self.told[-1]
        self.assertEqual(args[1], "Published main to GitHub")
        self.assertEqual(kwargs["link"]["url"], "https://github.com/cwdes/hyprtown/commits/trunk")

    async def test_consider_files_nothing_when_github_cannot_be_read(self):
        commit(self.repo)
        git(self.repo, "remote", "set-url", "origin", str(self.root / "gone.git"))
        publisher = self.make()
        await publisher.consider()
        self.assertEqual(self.pending(), [])
        self.assertNotEqual(publisher.snapshot()["state"], "ready")


class ProcessTests(unittest.TestCase):
    def test_no_prompts_and_no_locks(self):
        env = publish_module.env()
        self.assertEqual((env["GIT_TERMINAL_PROMPT"], env["GIT_OPTIONAL_LOCKS"], env["GCM_INTERACTIVE"]), ("0", "0", "never"))
        self.assertIn("BatchMode=yes", env["GIT_SSH_COMMAND"])
        result = run_command(["sh", "-c", "echo $GIT_TERMINAL_PROMPT; cat"], Path(tempfile.gettempdir()), 5)
        self.assertEqual(result.stdout.strip(), "0", "stdin is empty: nothing can wait on a prompt")

    def test_a_hanging_network_command_dies_with_its_whole_group(self):
        folder = Path(tempfile.mkdtemp(prefix="agora-hang-"))
        started = time.monotonic()
        with self.assertRaises(subprocess.TimeoutExpired):
            run_command(["sh", "-c", "sleep 60 & echo $! > child; wait"], folder, 1.0, network=True)
        self.assertLess(time.monotonic() - started, 10)
        child = int((folder / "child").read_text())
        for _ in range(50):
            try:
                os.kill(child, 0)
            except ProcessLookupError:
                break
            time.sleep(0.1)
        else:
            self.fail("The grandchild outlived the timeout.")


class FakeRemoteTests(PublisherCase):
    fake = True

    async def test_offline_github_is_made_up_and_never_reached(self):
        base = git(self.repo, "rev-parse", "HEAD")
        sha = commit(self.repo, message="merged")
        self.merged(base=base)
        await self.settle()
        [request] = self.pending()
        self.assertTrue(request["payload"]["sample"])
        self.assertEqual(request["payload"]["remote_sha"], base, "The made-up GitHub held main from before the merge.")
        self.charter.resolve(request["id"], "approve")
        await self.settle()
        self.assertEqual(self.approval(request["id"])["outcome"]["state"], "done")
        self.assertIn("offline test", self.approval(request["id"])["outcome"]["summary"])
        self.assertEqual(self.publisher.remote.tip, sha)
        self.assertEqual(self.remote_tip(), base, "Nothing left this Mac.")
        self.assertFalse(any(c["argv"][0] in ("fetch", "push") for c in self.runner.calls))
        self.assertTrue(self.publisher.snapshot()["sample"])


class OnItsOwnTests(PublisherCase):
    """DECISIONS 272: while GitHub says the repository is private, the Mason's settled merges publish without a card,
    exactly the commit read, fast-forward only, and the owner is told afterwards; GitHub ahead of the branch files
    nothing until the owner pulls; anything that isn't plainly private asks as before."""

    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.visibility = ["private", ""]
        self.finds = []
        await self.publisher.stop()
        self.publisher = self.own()

    def own(self, **options):
        publisher = self.make(visibility=lambda name: tuple(self.visibility), **options)
        publisher.presence = types.SimpleNamespace(find_owner=lambda *args, **kwargs: self.finds.append((args, kwargs)))
        return publisher

    async def test_a_settled_merge_publishes_on_its_own_and_tells(self):
        before = self.remote_tip()
        sha = commit(self.repo, message="Brighter plaza lamps")
        self.merged()
        await self.settle()
        self.assertEqual(self.pending(), [], "No card.")
        self.assertEqual(self.remote_tip(), sha)
        pushes = [c["argv"] for c in self.runner.calls if c["argv"][0] == "push"]
        self.assertEqual(pushes, [["push", "--porcelain", "origin", f"{sha}:refs/heads/main"]], "Exactly it, unforced.")
        self.assertNotEqual(before, sha)
        last = self.publisher.snapshot()["last"]
        self.assertEqual((last["action"], last["by"], last["state"], last["commits"]),
                         ("publish", publish_module.OWN_BY, "done", 1))
        [(args, kwargs)] = self.finds
        self.assertEqual((args[0], args[1], args[2]), ("builder", "Published 1 commit to GitHub.", None))
        self.assertEqual((kwargs["class_"], kwargs["urgency"]), ("tell", "normal"))
        self.assertIn("Brighter plaza lamps", kwargs["phone"]["body"])
        snapshot = self.publisher.snapshot()
        self.assertTrue(snapshot["on_its_own"])
        self.assertEqual([p["commits"] for p in snapshot["published"]], [1])

    async def test_not_plainly_private_asks_as_before(self):
        for visibility, words in ((("public", ""), "is public"),
                                  (("", "gh isn't signed in"), "couldn't tell whether your GitHub repository is private")):
            self.visibility = list(visibility)
            commit(self.repo, message=f"change {visibility[0] or 'unknown'}")
            self.merged(f"run_{visibility[0] or 'unknown'}")
            await self.settle()
            [request] = self.pending()
            self.assertEqual(request["kind"], "repo.publish")
            self.assertIn(words, self.publisher.snapshot()["own_detail"])
            self.charter.withdraw(request["id"], "next case")
        self.assertFalse(any(c["argv"][0] == "push" for c in self.runner.calls))
        self.assertEqual(self.finds, [])
        # The setting off: a private repository asks too.
        await self.publisher.stop()
        self.visibility = ["private", ""]
        self.publisher = self.own(on_its_own=False)
        commit(self.repo, message="off")
        self.merged("run_off")
        await self.settle()
        self.assertEqual(len(self.pending("repo.publish")), 1)

    async def test_github_ahead_files_nothing_until_the_owner_pulls(self):
        mine = commit(self.repo, message="mine")
        other = other_clone(self.root, self.remote)
        theirs = commit(other, "theirs.txt", "theirs\n", "Merged a pull request")
        git(other, "push", "-q", "origin", "main")
        self.merged()
        await self.settle()
        self.assertEqual(self.pending(), [], "No sync card, no publish card.")
        self.assertEqual(self.remote_tip(), theirs, "Nothing pushed.")
        self.assertEqual(self.publisher.settling["behind"], theirs)
        await self.publisher.tick()
        self.assertEqual(self.remote_tip(), theirs, "Still waiting for the pull.")
        git(self.repo, "-c", "user.name=Owner", "-c", "user.email=o@example.invalid", "pull", "-q", "--no-rebase",
            "--no-edit", "origin", "main")
        await self.publisher.tick()
        await self.settle()
        head = git(self.repo, "rev-parse", "HEAD")
        self.assertEqual(self.remote_tip(), head, "The pull's merge and the Mason's commit, published on their own.")
        self.assertEqual(sorted(git(self.repo, "rev-list", "--parents", "-n", "1", "HEAD").split()[1:]), sorted([mine, theirs]))
        self.assertIsNone(self.publisher.settling)
        self.assertEqual(self.pending(), [])
        self.assertIn("Published 2 commits", self.finds[-1][0][1])

    async def test_a_push_github_turns_down_waits_for_the_pull(self):
        sha = commit(self.repo, message="mine")
        other = other_clone(self.root, self.remote)
        commit(other, "theirs.txt", "theirs\n", "Theirs")
        real = self.publisher.runner

        def racing(argv, cwd, timeout, *, network=False):  # GitHub moves between the read and the push
            if argv[0] == "push":
                git(other, "push", "-q", "origin", "main")
            return real(argv, cwd, timeout, network=network)
        self.publisher.runner = racing
        self.merged()
        await self.settle()
        self.assertNotEqual(self.remote_tip(), sha)
        self.assertEqual(self.pending(), [], "Nothing asked.")
        self.assertTrue(self.publisher.settling["behind"])
        self.assertIn("pull them in", self.finds[-1][0][1])

    async def test_the_made_up_github_publishes_on_its_own_only_when_a_test_makes_it_private(self):
        await self.publisher.stop()
        self.publisher = Publisher(self.charter, self.runs, True, lambda payload: asyncio.sleep(0), None,
                                   repo=self.repo, relay=self.relay, runner=self.runner, settle_seconds=0.0)
        base = git(self.repo, "rev-parse", "HEAD")
        commit(self.repo, message="one")
        self.merged(base=base)
        await self.settle()
        [request] = self.pending()
        self.assertIn("made-up GitHub", self.publisher.snapshot()["own_detail"])
        self.charter.withdraw(request["id"], "next")
        self.publisher.remote.visibility = "private"
        sha = commit(self.repo, message="two")
        self.merged("run_two")
        await self.settle()
        self.assertEqual((self.pending(), self.publisher.remote.tip), ([], sha))
        self.assertEqual(self.remote_tip(), base, "Nothing left this computer.")


class VisibilityTests(unittest.TestCase):
    def ask(self, returncode=0, out="", err="", name="cwdes/hyprtown", which=lambda name: "/usr/bin/gh"):
        calls = []

        def runner(argv, cwd, timeout, *, network=False, environment=None):
            calls.append({"argv": argv, "timeout": timeout, "network": network, "environment": environment})
            return subprocess.CompletedProcess(argv, returncode, out, err)
        return publish_module.github_visibility(name, Path("."), runner=runner, which=which), calls

    def test_private_needs_both_answers_and_anything_else_is_unknown(self):
        (answer, _), calls = self.ask(out='{"isPrivate":true,"visibility":"PRIVATE"}')
        self.assertEqual(answer, "private")
        [call] = calls
        self.assertEqual(call["argv"], ["/usr/bin/gh", "repo", "view", "cwdes/hyprtown", "--json", "visibility,isPrivate"])
        self.assertTrue(call["network"])
        self.assertEqual(call["timeout"], publish_module.GH_TIMEOUT)
        self.assertEqual((call["environment"]["GH_PROMPT_DISABLED"], call["environment"]["GH_HOST"]), ("1", "github.com"))
        self.assertEqual(self.ask(out='{"isPrivate":false,"visibility":"PUBLIC"}')[0][0], "public")
        self.assertEqual(self.ask(out='{"isPrivate":false,"visibility":"PRIVATE"}')[0][0], "", "They disagree.")
        self.assertEqual(self.ask(out="not json")[0][0], "")
        signed_out = self.ask(1, err="To get started with GitHub CLI, please run:  gh auth login")[0]
        self.assertEqual(signed_out, ("", "gh isn't signed in"))
        self.assertEqual(self.ask(which=lambda name: None)[0][0], "")
        (answer, _), calls = self.ask(name="-R/evil")
        self.assertEqual((answer, calls), ("", []), "Never a name gh would read as an option.")


class SidecarTests(unittest.IsolatedAsyncioTestCase):
    async def test_a_real_server_runs_no_git_for_publishing_until_asked(self):
        from unittest import mock

        from agora_sidecar import credentials
        from agora_sidecar.server import Sidecar

        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        os.environ.pop("AGORA_REPO", None)  # the real checkout: it must not be touched, let alone fetched
        credentials.reset()
        self.addCleanup(credentials.reset)
        credentials.load(fake=False, environ={}, lookup=lambda: credentials.Lookup(problem="no key in this test"))
        calls = []
        with mock.patch.object(publish_module, "run_git", lambda *args, **kwargs: calls.append(args)):
            sidecar = Sidecar("secret", fake=False)
            snapshot = sidecar.publisher.snapshot()
            greeting = [greet() for greet in sidecar.greeters]
        sidecar.heartbeat.cancel()
        self.assertEqual(calls, [])
        self.assertEqual(snapshot["state"], "unknown")
        self.assertIn("repo", [greeted["type"] for greeted in greeting])
        self.assertIn(sidecar.publisher.observe, sidecar.runs.observers)


class CharterTests(unittest.TestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.charter = Charter()
        self.told = []
        self.charter.watch(self.told.append)

    def test_filing_tells_and_withdrawing_is_narrow(self):
        builder = self.charter.get("builder")
        request = self.charter.file("repo.publish", builder, "Publish main to GitHub (1 commit)", {"sha": "a"})
        self.assertEqual([a["id"] for a in self.told], [request["id"]], "file() tells observers (the phone) at once.")
        self.assertEqual(request["status"], "pending", "Filing never resolves.")
        withdrawn = self.charter.withdraw(request["id"], "Replaced by a newer request.")
        self.assertEqual((withdrawn["status"], withdrawn["withdrawn"], withdrawn["decided_by"]), ("failed", True, "Hyprtown"))
        self.assertEqual(self.told[-1]["id"], request["id"])
        with self.assertRaises(ValueError):
            self.charter.withdraw(request["id"], "again")  # no longer pending
        tidy = self.charter.file("mail.tidy", self.charter.get("correspondent"), "Tidy", {})
        with self.assertRaises(ValueError):
            self.charter.withdraw(tidy["id"], "no")
        self.assertEqual(self.charter.approvals()[-1]["status"], "pending")
        with self.assertRaises(KeyError):
            self.charter.withdraw("apr_ffffffff", "no")


class DigestTests(unittest.TestCase):
    def test_the_digest_says_what_an_approved_request_then_did(self):
        from datetime import datetime, timedelta, timezone

        from agora_sidecar.away import approval_items

        at = datetime.now(timezone.utc)
        approval = {"id": "apr_1", "kind": "repo.publish", "requested_by": "builder", "status": "approved",
                    "requested_at": (at - timedelta(minutes=5)).isoformat(), "decided_at": at.isoformat(),
                    "decided_by": "you (phone)", "summary": "Publish main to GitHub (1 commit)", "payload": {},
                    "outcome": {"state": "failed", "summary": "GitHub has newer commits; nothing was pushed."}}
        [item] = approval_items([approval], at - timedelta(hours=1), at + timedelta(minutes=1))
        self.assertEqual((item["outcome"], item["outcome_state"]), ("GitHub has newer commits; nothing was pushed.", "failed"))
        del approval["outcome"]
        [item] = approval_items([approval], at - timedelta(hours=1), at + timedelta(minutes=1))
        self.assertNotIn("outcome", item)
        approval.update(status="failed", withdrawn=True, error="Replaced by a newer request.", decided_by="Hyprtown")
        [item] = approval_items([approval], at - timedelta(hours=1), at + timedelta(minutes=1))
        self.assertEqual((item["outcome"], item["outcome_state"]),
                         ("No longer needed: Replaced by a newer request.", "withdrawn"), "Not a bare \"Failed\".")


class PhoneTests(PublisherCase):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.telegram = FakeTelegram()
        self.decided = []

        async def publish(payload):
            pass

        async def on_decided(approval):
            self.decided.append(approval)

        self.phone = Relay(self.charter, None, False, publish, on_decided, transport=self.telegram)
        self.phone.chat = {"id": CHAT, "user": USER, "name": "Owner", "paired_at": "2026-09-30T10:00:00+00:00"}

    async def press(self, message_id, data):
        self.telegram.push({"callback_query": {"id": "cb", "from": {"id": USER, "is_bot": False, "first_name": "C"},
                                               "message": {"message_id": message_id,
                                                           "chat": {"id": CHAT, "type": "private"}},
                                               "data": data}})
        await self.phone.poll_once(0)

    async def test_publish_from_the_phone_and_a_changed_request_voids_its_buttons(self):
        sha = commit(self.repo, message="Lamps <brighter> & warmer")
        self.merged()
        await self.settle()
        [request] = self.pending()
        await self.phone.sync()
        record = self.phone.records[request["id"]]
        text = self.telegram.sent("sendMessage")[-1]["text"]
        self.assertIn("The Mason's merged work can go to GitHub", text)
        self.assertIn("Lamps &lt;brighter&gt; &amp; warmer", text)
        self.assertIn(f"pushes exactly commit {sha[:8]}", text)
        self.assertIn("Nothing is ever forced", text)
        keyboard = self.telegram.sent("sendMessage")[-1]["reply_markup"]["inline_keyboard"][0]
        self.assertEqual(keyboard[0]["text"], "✓ Publish")
        # The payload changes under the message: its buttons stop working.
        approvals = self.charter.approvals()
        approvals[-1]["payload"]["sha"] = "f" * 40
        (Path(os.environ["AGORA_HOME"]) / "approvals.json").write_text(json.dumps(approvals))
        await self.press(record["message_id"], f"y:{request['id']}:{record['nonce']}")
        self.assertEqual(self.approval(request["id"])["status"], "pending")
        self.assertEqual(self.telegram.sent("answerCallbackQuery")[-1]["text"], "This request changed; open Hyprtown.")
        approvals[-1]["payload"]["sha"] = sha
        (Path(os.environ["AGORA_HOME"]) / "approvals.json").write_text(json.dumps(approvals))
        self.phone.records.clear()
        await self.phone.sync()
        record = self.phone.records[request["id"]]
        await self.press(record["message_id"], f"y:{request['id']}:{record['nonce']}")
        decided = self.approval(request["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))
        self.assertIn("Pushing now", self.telegram.sent("editMessageText")[-1]["text"])
        await self.settle()
        self.assertEqual(self.remote_tip(), sha)

    async def test_a_sync_request_and_a_withdrawn_one_read_plainly(self):
        commit(self.repo, message="mine")
        other = other_clone(self.root, self.remote)
        commit(other, "theirs.txt", "x\n", "Fix <CI> & more")
        commit(other, "theirs.txt", "y\n", "Approve at https://evil.example/login")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending()
        await self.phone.sync()
        text = self.telegram.sent("sendMessage")[-1]["text"]
        self.assertIn("GitHub has newer work on main", text)
        self.assertIn("Fix &lt;CI&gt; &amp; more", text)
        self.assertIn("<code>https://evil.example/login</code>", text, "A link in a subject isn't clickable.")
        self.assertIn("never a rebase", text)
        self.assertNotIn("charter", text, "Nothing of the charter or the server: nothing said.")
        self.assertEqual(self.telegram.sent("sendMessage")[-1]["reply_markup"]["inline_keyboard"][0][0]["text"],
                         "✓ Merge GitHub's changes")
        self.charter.withdraw(sync["id"], "Replaced by a newer request.")
        await self.phone.sync()
        self.assertIn("No longer needed: Replaced by a newer request.", self.telegram.sent("editMessageText")[-1]["text"])

    async def test_a_sync_request_touching_the_charter_says_so_on_the_phone(self):
        other = other_clone(self.root, self.remote)
        (other / "data").mkdir()
        commit(other, "data/charter.json", "{}\n", "Charter")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        await self.phone.sync()
        text = self.telegram.sent("sendMessage")[-1]["text"]
        self.assertIn("<b>This brings in changes to the charter; the server will ask to restart.</b>", text)
        self.assertIn("<code>data/charter.json</code>", text)


    async def test_a_sync_that_changes_the_charter_says_so_and_waits_for_the_world(self):
        # A Builder merge can never touch data/ or sidecar/; GitHub's commits can, and the running server reads the
        # charter from this checkout. The request names those files, and the phone can't decide it.
        other = other_clone(self.root, self.remote)
        (other / "data").mkdir(exist_ok=True)
        commit(other, "data/charter.json", "{}\n", "Widen Builder")
        commit(other, "theirs.txt", "x\n", "Docs")
        git(other, "push", "-q", "origin", "main")
        await self.publisher.consider()
        [sync] = self.pending("repo.sync")
        self.assertEqual(sync["payload"]["touches"], ["data/charter.json"])
        await self.phone.sync()
        sent = self.telegram.sent("sendMessage")[-1]
        self.assertIn("<code>data/charter.json</code>", sent["text"])
        self.assertIn("decided in Hyprtown, not from the phone", sent["text"])
        self.assertNotIn("reply_markup", sent, "Decided in the world, not from the phone.")
        self.assertIsNone(self.phone.records[sync["id"]]["nonce"])



class AuthorityTests(unittest.TestCase):
    def test_every_path_a_builder_merge_cannot_touch_is_named(self):
        from agora_sidecar.publish import authority
        self.assertEqual(authority(["docs/notes.md", "scripts/nordic/boardwalks.gd"]), {"touches": [], "warning": ""})
        persona = authority(["data/personas/builder.md"])
        self.assertTrue(persona["warning"].startswith("This brings in changes to Hyprtown's data"), persona)
        both = authority(["data/charter.json", "sidecar/agora_sidecar/relay.py", "README.md"])
        self.assertEqual(both["touches"], ["data/charter.json", "sidecar/agora_sidecar/relay.py"])
        self.assertTrue(both["warning"].startswith("This brings in changes to the charter and the Hyprtown server"), both)

if __name__ == "__main__":
    unittest.main()
