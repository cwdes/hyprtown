"""Project desks (projects.py, desks.py, lab_tasks.ProjectRunners; DECISIONS 176): the Lab as the first desk, exactly as
before; an entry that reaches too far refused; and a second project, a tiny throwaway git repository with a `pytest -q`
check, drafted from a rubric, added through its card (with a dry run in the sandbox), given a job that runs a task
through a stand-in `claude`, its check run in the sandbox, and its change applied on its own. Never the owner's real
projects, registry or CLI."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import budgets, claude_code, lab_checks, lab_merge, projects, sandbox_linux, workspace  # noqa: E402
from agora_sidecar.agent import FakeAgent  # noqa: E402
from agora_sidecar.charter import Charter  # noqa: E402
from agora_sidecar.consult import PRIVATE_LANES  # noqa: E402
from agora_sidecar.store import agora_home  # noqa: E402

claude_code.STOP_GRACE = 0.3
claude_code.CONFINE = False  # the stand-in is a Python script (bubblewrap is tested in test_sandbox_linux)

RUBRIC = """# Project rubric

## 1. What it is

- **Name:** Tiny Tool
- **Folder:** `{path}`
- **Kind:** code / research / writing / data analysis / mixed
- **One sentence on what it's for:** A tiny library that adds numbers.
- **What "done" or "progress" looks like** (what you'd want to hear in an outcome): new functions, tested.

## 2. Who works there

- **Agent name** (shown and spoken in the world): Tinker
- **Its job, in your words** (this becomes its role; write it like you'd brief a person): Keep the library correct and tested.
- **Where it lives:** a desk in the office building *(default)*, or its own house

## 3. What it may change on its own

- **Folders and files it may write** (e.g. `src/`, `scripts/`, `docs/`, `tests/`): `src/` `tests/`
- **File types** (e.g. `.py .ts .md`): .py .md
- **Never touch** (always off limits, e.g. `.env`, `data/raw/`, `CLAUDE.md`, private notes): `.env`
- **Applies its changes to your checkout on its own when checks pass?** yes *(default)* / ask me

## 6. Checks its work must pass

- **Test command** (e.g. `pytest -q`, `npm test`): `pytest -q`
- **Anything it must never weaken** (tests it may not edit): `tests/test_adder.py`

## 9. Limits

- **Claude Code runs per day:** 4
"""
# A stand-in for pytest in the project's own venv: `python -m pytest -q` runs its unittest tests (no network, no pip).
PYTEST = """import sys, unittest
result = unittest.TextTestRunner(verbosity=0).run(unittest.defaultTestLoader.discover("tests"))
print(f"{result.testsRun} passed" if result.wasSuccessful() else "failed")
sys.exit(0 if result.wasSuccessful() else 1)
"""


def git(root: Path, *args: str) -> str:
    return subprocess.run(["git", *args], cwd=root, check=True, capture_output=True, text=True).stdout.strip()


def make_project() -> Path:
    """A tiny project: src/adder.py with a test, a README, its own venv (with the pytest stand-in), committed."""
    root = Path(tempfile.mkdtemp(prefix="tiny-tool-"))
    (root / "src").mkdir()
    (root / "tests").mkdir()
    (root / "src" / "adder.py").write_text("def add(a, b):\n    return a + b\n")
    (root / "tests" / "test_adder.py").write_text(
        "import sys\nimport unittest\nsys.path.insert(0, 'src')\nfrom adder import add\n\n\n"
        "class AdderTests(unittest.TestCase):\n    def test_add(self):\n        self.assertEqual(add(2, 3), 5)\n")
    (root / "README.md").write_text("# Tiny Tool\n\nAdds numbers, carefully.\n")
    (root / ".gitignore").write_text(".venv/\noutputs/\n")
    subprocess.run([sys.executable, "-m", "venv", "--without-pip", str(root / ".venv")], check=True)
    [packages] = (root / ".venv" / "lib").glob("python3*/site-packages")
    (packages / "pytest").mkdir()
    (packages / "pytest" / "__init__.py").write_text("")
    (packages / "pytest" / "__main__.py").write_text(PYTEST)
    git(root, "init", "-q", "-b", "main")
    git(root, "add", "-A")
    git(root, "-c", "user.name=Owner", "-c", "user.email=owner@example.invalid", "commit", "-qm", "Tiny Tool")
    return root


class RegistryTests(unittest.TestCase):
    def test_the_lab_is_the_first_desk_exactly_as_before(self):
        lab = projects.entry("data-project")
        self.assertEqual(projects.workspace_rules(lab), {
            "path": "~/Projects/data-project", "contractor": "lab",
            "writable": ("scripts/", "findings/", "docs/", "tests/", "README.md"),
            "suffixes": (".py", ".md", ".txt", ".sql"), "never": ("*.private.*",),
            "copy_untracked": ("outputs/",), "author": ("Lab lead (Hyprtown)", "lab@hyprtown.invalid")})
        self.assertEqual(projects.required_checks(lab), lab_merge.REQUIRED_CHECKS)
        self.assertEqual(lab["readable"]["name_lists"], lab_checks.NAME_SOURCES)
        self.assertEqual([c["name"] for c in lab["checks"]], [name for name, _ in lab_checks.LAB_CHECKS])
        self.assertTrue(projects.private_agent("lab") and "lab" in PRIVATE_LANES)
        self.assertEqual(projects.words("lab"), "your data project")

    def test_an_entry_that_reaches_too_far_is_refused(self):
        repo = make_project()
        good = projects.draft_from_rubric(RUBRIC.format(path=repo), "tiny-tool")
        projects.check_entry(good)
        for change, words in (
                ({"path": str(Path.home())}, "home folder"),
                ({"path": str(projects.REPO_ROOT)}, "Hyprtown itself"),
                ({"path": str(agora_home())}, "records folder"),
                ({"agent": {**good["agent"], "id": "genesis"}}, "founding agent"),
                ({"writable": [".git/"]}, "git's own"),
                ({"writable": ["../elsewhere/"]}, "inside the project"),
                ({"run": {"interpreter": "/usr/bin/bash"}}, "venv/bin/python"),
                ({"checks": [{"name": "Piped", "command": "pytest -q | tee log"}]}, "no pipes"),
                ({"checks": [{"name": "Shell", "command": "bash -c 'curl x'"}]}, "only the project's own Python"),
                ({"checks": [{"name": "Npm", "command": "npm test"}]}, "needs the entry's node settings"),
                ({"push": "always"}, "never pushes")):
            with self.subTest(words), self.assertRaises(projects.EntryError) as caught:
                projects.check_entry({**good, **change}, seed_ids=("genesis", "lab"))
            self.assertIn(words, str(caught.exception))

    def test_a_desk_check_runs_without_the_network_or_anywhere_to_write(self):
        repo = make_project()
        work = Path(tempfile.mkdtemp(prefix="tiny-copy-"))
        (work / ".venv").mkdir()
        command = sandbox_linux.project_command([str(work / ".venv" / "bin" / "python"), "-B", "-m", "pytest"],
                                                worktree=work, venv=repo / ".venv", env={}, data=None, results=None,
                                                network=False, home=Path("/home/owner"))
        self.assertNotIn("--share-net", command)
        self.assertNotIn("/etc/resolv.conf", command)
        self.assertNotIn("--bind", command, "nothing writable but its private /tmp")
        self.assertIn("--unshare-all", command)

    def test_a_rubric_becomes_a_draft_with_safe_defaults(self):
        draft = projects.check_entry(projects.draft_from_rubric(RUBRIC.format(path="/srv/tiny"), "tiny-tool"))
        self.assertEqual((draft["name"], draft["agent"]["id"], draft["agent"]["name"]), ("Tiny Tool", "tinker", "Tinker"))
        self.assertEqual((draft["writable"], draft["suffixes"]), (("src/", "tests/"), (".py", ".md")))
        self.assertEqual(draft["never"], (".env", "tests/test_adder.py"))
        self.assertEqual(draft["checks"], ({"name": "Project tests", "command": "pytest -q", "required": True},))
        self.assertEqual((draft["kind"], draft["agent"]["lives"], draft["auto_apply"]), ("code", "office", True))
        self.assertEqual(draft["limits"], {"runs_per_day": 4, "usd_per_day": 3.0, "model": "opus"})
        self.assertFalse(draft["readable"]["sensitive"])
        self.assertIn("Tinker", " ".join(projects.grants_text(draft)))


class FreshBaseAndSubagentTests(unittest.IsolatedAsyncioTestCase):
    """DECISIONS 212: a run's work brought onto the owner's branch as it is now; the subagent cap."""

    def copy(self, repo: Path):
        root = Path(tempfile.mkdtemp(prefix="tiny-copy-")) / "copy"
        base = git(repo, "rev-parse", "HEAD")
        git(repo, "worktree", "add", "-q", "-b", "agora/tinker-run-x", str(root), base)
        entry = {"writable": ("src/", "tests/"), "suffixes": (".py", ".md"), "never": ()}
        return workspace.ProjectWorkspace(repo, root, Path(git(root, "rev-parse", "--absolute-git-dir")),
                                          "agora/tinker-run-x", base, "main", entry=entry)

    def owner_commits(self, repo: Path, path: str, text: str) -> str:
        (repo / path).write_text(text)
        git(repo, "-c", "user.name=Owner", "-c", "user.email=o@example.invalid", "commit", "-qam", "owner")
        return git(repo, "rev-parse", "HEAD")

    async def test_work_moves_onto_the_branch_as_it_is_now_and_conflicts_come_back_marked(self):
        from agora_sidecar.lab_tasks import conflicted_files
        repo = make_project()
        ws = self.copy(repo)
        (ws.root / "src" / "adder.py").write_text("def add(a, b):\n    return b + a\n")
        (ws.root / "src" / "double.py").write_text("def double(a):\n    return 2 * a\n")
        self.assertEqual(workspace.moved_on(repo, ws.base, "main"), "", "nothing moved yet")
        head = self.owner_commits(repo, "README.md", "# Tiny Tool\n\nAdds numbers.\n")
        self.assertEqual(workspace.moved_on(repo, ws.base, "main"), head)
        self.assertEqual(ws.onto(head), [])
        self.assertEqual((ws.base, ws.changes()), (head, ["src/adder.py", "src/double.py"]))
        self.assertEqual((ws.root / "README.md").read_text(), "# Tiny Tool\n\nAdds numbers.\n")
        head = self.owner_commits(repo, "src/adder.py", "def add(a, b):\n    return int(a) + int(b)\n")
        self.assertEqual(ws.onto(head), ["src/adder.py"])
        self.assertEqual(ws.base, head)
        self.assertEqual(conflicted_files(ws, ws.changes()), ["src/adder.py"])

    async def test_a_desk_run_stops_past_its_subagent_cap_and_the_lab_starts_none(self):
        from types import SimpleNamespace
        from agora_sidecar import lab_tasks
        lead = lab_tasks.LabClaudeCodeLead.__new__(lab_tasks.LabClaudeCodeLead)
        desk = SimpleNamespace(is_lab=False, desk={"readable": {"sensitive": False}})
        lead.task = SimpleNamespace(runner=desk, contractor=SimpleNamespace(name="Tinker"))
        lead.last_text = ""
        spawned = []

        async def spawn(use_id, args):
            spawned.append(use_id)
        lead.spawn = spawn
        for index in range(lab_tasks.MAX_SUBAGENTS):
            await lead.tool_use({"name": "Agent", "id": f"u{index}", "input": {}}, None)
        with self.assertRaises(claude_code.EngineFailed) as caught:
            await lead.tool_use({"name": "Agent", "id": "over", "input": {}}, None)
        self.assertIn("cap of 6", str(caught.exception))
        self.assertEqual(len(spawned), lab_tasks.MAX_SUBAGENTS)
        self.assertFalse(lab_tasks.subagents_allowed(SimpleNamespace(is_lab=True, desk={"readable": {}})))
        self.assertFalse(lab_tasks.subagents_allowed(SimpleNamespace(is_lab=False,
                                                                     desk={"readable": {"sensitive": True}})))

    async def test_a_change_that_no_longer_merges_is_made_again_once(self):
        from types import SimpleNamespace
        from agora_sidecar.lab_tasks import LabRunner
        made = []

        async def rerun(run, payload):
            made.append((run["id"], payload["branch"]))
        runner = SimpleNamespace(rerun=rerun, runs=SimpleNamespace(snapshots={
            "run_a": {"id": "run_a", "title": "Fetch the gauge data"}, "run_b": {"id": "run_b", "title": "Fetch the gauge data (again)"},
            "run_c": {"id": "run_c", "title": "A job's run", "job": "jb_1"}}))
        card = lambda run_id, by="you": {"decided_by": by, "payload": {"run_id": run_id, "branch": f"agora/{run_id}"}}
        self.assertTrue(LabRunner.rerun_soon(runner, card("run_a")))
        self.assertFalse(LabRunner.rerun_soon(runner, card("run_b")), "a re-run's own conflict isn't run again")
        self.assertFalse(LabRunner.rerun_soon(runner, card("run_c", "charter")), "the job goes again itself")
        self.assertTrue(LabRunner.rerun_soon(runner, card("run_c")), "approved by the owner after its job moved on")
        await asyncio.sleep(0.01)
        self.assertEqual(made, [("run_a", "agora/run_a"), ("run_c", "agora/run_c")])


class WebAndScratchTests(unittest.IsolatedAsyncioTestCase):
    """DECISIONS 214: a desk's run may search and read the web and keep scratch/, never committed; the Lab and sensitive
    desks get neither."""

    def test_the_web_tools_go_only_to_a_desk_without_sensitive_data(self):
        from types import SimpleNamespace
        from unittest import mock
        from agora_sidecar import lab_tasks
        lead = lab_tasks.LabClaudeCodeLead.__new__(lab_tasks.LabClaudeCodeLead)
        lead.caps = {"max_turns": 10}
        entry = {"writable": ("src/",), "suffixes": (".py", ".md")}

        def argv(is_lab, sensitive):
            desk = {"readable": {"sensitive": sensitive}, "suffixes": (".py", ".md"), "run": {"network": True},
                    "network": {"allow": ("weather.gov",)}}
            lead.task = SimpleNamespace(ws=SimpleNamespace(entry=entry, root=Path("/w")),
                                        runner=SimpleNamespace(is_lab=is_lab, desk=desk))
            with mock.patch.object(lab_tasks, "rules_text", lambda task, caps: "RULES"):
                return lead.command_line("claude", False)

        def tools(line):
            denied = line[line.index("--disallowedTools") + 1:line.index("--max-turns")]
            return line[line.index("--tools") + 1], denied, line[-1]
        named, denied, rules = tools(argv(False, False))
        self.assertTrue(named.endswith(",WebSearch,WebFetch"))
        self.assertNotIn("WebFetch", denied)
        self.assertIn("Edit(//w/scratch/**/*.py)", argv(False, False))
        self.assertIn("not in committed scripts", rules)
        self.assertIn("weather.gov", rules)
        for is_lab, sensitive in ((True, True), (False, True)):
            named, denied, rules = tools(argv(is_lab, sensitive))
            self.assertNotIn("Web", named)
            self.assertIn("WebFetch", denied)
            self.assertNotIn("scratch", " ".join(argv(is_lab, sensitive)))

    async def test_scratch_is_written_and_run_but_never_committed_and_reading_is_logged(self):
        from types import SimpleNamespace
        from agora_sidecar import lab_tasks
        repo = make_project()
        ws = FreshBaseAndSubagentTests.copy(None, repo)
        ws.entry["author"] = ("Tinker", "tinker@example.invalid")
        self.assertFalse(ws.may_change("scratch/probe.py"))
        ws.scratch = True
        self.assertTrue(ws.may_change("scratch/probe.py"))
        self.assertFalse(ws.may_change("scratch/page.html"), "only the entry's suffixes")
        (ws.root / "scratch").mkdir()
        (ws.root / "scratch" / "probe.py").write_text("import urllib.request\n")
        (ws.root / "src" / "double.py").write_text("def double(a):\n    return 2 * a\n")
        self.assertEqual(ws.changes(), ["src/double.py"])
        sha = ws.commit("Double")
        self.assertEqual(git(repo, "show", "--name-only", "--format=", sha), "src/double.py")
        self.assertTrue((ws.root / "scratch" / "probe.py").exists(), "kept for the run, just never committed")
        git(ws.root, "add", "-f", "scratch/probe.py")
        git(ws.root, "-c", "user.name=T", "-c", "user.email=t@example.invalid", "commit", "-qm", "sneak")
        self.assertEqual(workspace.project_check_range(ws.entry, repo, sha, git(ws.root, "rev-parse", "HEAD")),
                         ["scratch/probe.py"])
        desk = {"run": {"scripts": "scripts/*.py"}}
        self.assertEqual(lab_tasks.parse_runs("RUN: scratch/probe.py --x", desk, scratch=True)[0],
                         [["scratch/probe.py", "--x"]])
        self.assertEqual(lab_tasks.parse_runs("RUN: scratch/probe.py", desk)[0], [])
        run = lab_tasks.LabTaskRun.__new__(lab_tasks.LabTaskRun)
        run.folder = Path(tempfile.mkdtemp(prefix="run-"))
        events = []

        async def emit(event):
            events.append(event)
        run.emit = emit
        await run.read_web("WebSearch", {"query": "rainfall by state"})
        await run.read_web("WebFetch", {"url": "https://www.weather.gov/x"})
        self.assertEqual(events[-1], {"type": "run.web", "web": {"searches": 1, "pages": 1,
                                                                 "sites": ["www.weather.gov"]}})
        logged = [json.loads(line) for line in (run.folder / lab_tasks.WEB_LOG).read_text().splitlines()]
        self.assertEqual([line.get("query") or line.get("url") for line in logged],
                         ["rainfall by state", "https://www.weather.gov/x"])
        self.assertIn("It read the web: 1 search, 1 page (www.weather.gov).",
                      lab_tasks.outcome_text({"findings": [], "scripts": [], "outputs": [], "web": run.web}))


@unittest.skipIf(sandbox_linux.problem() if sys.platform.startswith("linux") else "not Linux",
                 "needs bubblewrap: a desk's checks never run unsandboxed")
class AddAndWorkTests(unittest.IsolatedAsyncioTestCase):
    """A second project from its rubric to a change applied on its own."""

    async def asyncSetUp(self):
        from test_claude_code import FAKE, SIGNED_IN
        from agora_sidecar.lab_tasks import ProjectRunners
        from agora_sidecar.runs import Runs
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        os.environ["AGORA_RUN_SPEED"] = "400"
        os.environ["AGORA_LAB_PROJECT"] = tempfile.mkdtemp(prefix="no-lab-")  # never the owner's data project
        self.FAKE, self.SIGNED_IN = FAKE, SIGNED_IN
        self.repo = make_project()
        (agora_home() / "projects").mkdir(parents=True)
        (agora_home() / "projects" / "tiny-tool.md").write_text(RUBRIC.format(path=self.repo))
        self.charter = Charter()
        self.folder = Path(tempfile.mkdtemp(prefix="fake-claude-"))

        async def publish(payload):
            pass

        async def nothing():
            pass

        self.runs = Runs(publish)
        engine = claude_code.Engine(True)
        engine.set({"engine": "claude_code"})
        self.runners = ProjectRunners(self.runs, self.charter, False, nothing, engine)
        self.adds = projects.ProjectAdds(self.charter, on_approvals=nothing,
                                         on_added=lambda _id: self.runners.refresh())
        self.publish = publish

    async def asyncTearDown(self):
        for name in ("AGORA_RUN_SPEED", "AGORA_CLAUDE", "AGORA_LAB_PROJECT"):
            os.environ.pop(name, None)

    def fake(self, turns):
        scenario = self.folder / "scenario.json"
        scenario.write_text(json.dumps(turns))
        script = self.folder / "claude"
        script.write_text(self.FAKE.format(python=sys.executable, record=str(self.folder / "calls.jsonl"),
                                           auth=self.SIGNED_IN, scenario=str(scenario)))
        script.chmod(0o755)
        os.environ["AGORA_CLAUDE"] = str(script)

    async def test_drafted_added_through_its_card_given_a_job_checked_and_applied(self):
        from test_claude_code import result
        from agora_sidecar.jobs import Jobs
        from agora_sidecar.lab_tasks import LabRunner
        genesis = self.charter.get("genesis")
        path = projects.rubric_path("docs/projects/tiny-tool.md")  # the owner's copy, outside git
        approval = await self.adds.propose(genesis, projects.draft_from_rubric(path.read_text(), "tiny-tool"))
        # One card that waits: the exact entry, what it grants and a dry run of its check in the sandbox.
        self.assertEqual((approval["kind"], approval["status"]), ("project.add", "pending"))
        dry = approval["payload"]["dry_run"]
        self.assertTrue(dry["ran"] and dry["passed"], dry)
        self.assertEqual(dry["steps"][0]["name"], "Project tests")
        self.assertIn("1 tests", dry["steps"][0]["summary"])
        self.assertIn("src/, tests/", " ".join(approval["payload"]["grants"]))
        self.assertIn("Adds numbers, carefully.", approval["payload"]["persona"], "its README, in its own words")
        self.assertIsNone(workspace.project("tiny-tool"), "nothing granted before the owner approves")
        self.assertIsNone(self.charter.get("tinker"))

        self.assertEqual(self.charter.resolve(approval["id"], "approve")["status"], "approved")
        tinker = self.charter.get("tinker")
        self.assertEqual(tinker.levels, {"memory.notebook": "tell", "project.read": "tell", "project.change": "tell",
                                         "project.merge": "tell", "owner.watch": "tell", "owner.find": "tell",
                                         "genesis.ask": "tell", "chart.make": "tell"})  # DESK_TALK (DECISIONS 227)
        self.assertEqual(budgets.limits("tinker")["tasks_per_day"], 4, "read from its entry, the one place it is set")
        self.assertEqual(workspace.project("tiny-tool")["writable"], ("src/", "tests/"))
        self.assertEqual(json.loads((agora_home() / "projects.json").read_text())["projects"][0]["id"], "tiny-tool")
        self.assertIsInstance(self.runners.for_agent("tinker"), LabRunner)
        self.assertNotIn("tinker", PRIVATE_LANES, "not marked sensitive")

        # A job on it: one run through the stand-in Claude Code, its pytest check in the sandbox, applied on its own.
        self.fake([[{"_write": {"path": "src/subtract.py", "text": "def subtract(a, b):\n    return a - b\n"}},
                    {"_write": {"path": "tests/test_subtract.py", "text": (
                        "import sys\nimport unittest\nsys.path.insert(0, 'src')\nfrom subtract import subtract\n\n\n"
                        "class SubtractTests(unittest.TestCase):\n    def test_subtract(self):\n"
                        "        self.assertEqual(subtract(5, 3), 2)\n")}},
                    result("Added subtract with a test.")]])
        jobs = Jobs(self.charter, self.runs, FakeAgent(self.charter), self.publish, fake=True,
                    lab_tasks=self.runners)
        filed = jobs.propose(tinker, {"goal": "Add a subtract function with a test", "title": "Subtract",
                                      "plan": ["Write it", "Test it"], "deliverable": "subtract, tested"})
        self.assertEqual(filed["status"], "approved", "its level is Do and tell me: it starts and the owner is told")
        job = jobs.of_approval(filed["id"])
        self.assertEqual(job["engine"], "lab")
        self.assertFalse(job["private"])
        await asyncio.wait_for(jobs.loops[job["id"]], 60)
        self.assertEqual(job["state"], "done", job.get("outcome"))
        [run] = [r for r in self.runs.snapshots.values() if r.get("contractor_id") == "tinker"]
        self.assertEqual(run["project"], "tiny-tool")
        self.assertEqual([s["name"] for s in run["checks"]["steps"]], ["Project tests"])
        self.assertTrue(run["checks"]["passed"] and not run["checks"]["fake"])
        self.assertTrue(run["merge"]["auto"], run.get("merge"))
        self.assertEqual((self.repo / "src" / "subtract.py").read_text(), "def subtract(a, b):\n    return a - b\n")
        self.assertIn("Subtract", git(self.repo, "log", "-1", "--format=%B"))
        self.assertEqual(git(self.repo, "rev-parse", "--abbrev-ref", "HEAD"), "main")
        merges = [a for a in self.charter.approvals() if a["kind"] == "lab.merge"]
        self.assertEqual([(a["status"], a["decided_by"], a["payload"]["project"]) for a in merges],
                         [("approved", "charter", "tiny-tool")])
        # Its data isn't sensitive, so its Claude Code may use subagents, never worktree isolation (DECISIONS 212),
        # and search and read the web (214).
        argv = json.loads((self.folder / "calls.jsonl").read_text().splitlines()[-1])["argv"]
        self.assertEqual(argv[argv.index("--tools") + 1], "Read,Glob,Grep,Edit,Write,Agent,WebSearch,WebFetch")
        self.assertIn("Agent(isolation:worktree)", argv[argv.index("--disallowedTools"):])
        self.assertNotIn("Task", argv[argv.index("--disallowedTools"):argv.index("--max-turns")])

    async def test_genesis_or_the_mason_files_the_card_when_asked_and_it_waits(self):
        from agora_sidecar.agent import run_tool_async, tools_for
        from agora_sidecar.store import ContractorStore
        for agent_id in ("genesis", "builder"):
            self.assertIn("add_project", [t["name"] for t in tools_for(self.charter.get(agent_id), self.charter)])
        self.assertNotIn("add_project", [t["name"] for t in tools_for(self.charter.get("correspondent"), self.charter)])
        result = await run_tool_async(self.charter.get("builder"), self.charter, ContractorStore("builder"),
                                      "add_project", {"file": "docs/projects/tiny-tool.md"}, turn={})
        self.assertFalse(result.is_error, result.text)
        self.assertIn("its checks passed in the sandbox", result.text)
        [card] = [a for a in self.charter.approvals() if a["kind"] == "project.add"]
        self.assertEqual((card["status"], card["requested_by"]), ("pending", "builder"))
        self.assertIsNone(self.charter.get("tinker"), "nothing until the owner approves")

    async def test_a_new_project_from_a_conversation_made_only_once_confirmed(self):
        """DECISIONS 188: Genesis asks, the owner answers, one project.new card with a passing dry run on the exact
        scaffold; only the world's Approve can't make it (outside the game); approving makes the folder, the commit,
        the desk and its agent, and hands over the first job."""
        from agora_sidecar import outside
        from agora_sidecar.store import ContractorStore
        os.environ["AGORA_PROJECTS_ROOT"] = root = tempfile.mkdtemp(prefix="projects-")
        self.addCleanup(os.environ.pop, "AGORA_PROJECTS_ROOT", None)
        started = []
        projects.ProjectStarts(self.charter, on_started=lambda *args: started.append(args))
        genesis, store, said = self.charter.get("genesis"), ContractorStore("genesis"), []

        async def emit(event):
            said.append(event.get("text", ""))
        agent = FakeAgent(self.charter)
        await agent.turn(genesis, store, "start a new project: a tracker for the books I read", emit)
        self.assertIn("what's it called", "".join(said), "it asks first")
        self.assertEqual(self.charter.approvals(), [])
        await agent.turn(genesis, store, "name: Reading List; stack: python; done: a CLI that lists my books", emit)
        [card] = self.charter.approvals()
        payload = card["payload"]
        self.assertEqual((card["kind"], card["status"], payload["entry"]["id"]), ("project.new", "pending", "reading-list"))
        self.assertTrue(payload["dry_run"]["passed"] and len(payload["dry_run"]["steps"]) == 2, payload["dry_run"])
        self.assertIn("new folder", outside.approval_stakes(self.charter, card), "confirmed outside the game")
        self.assertIn("on its own plot", " ".join(payload["does"]))
        self.assertFalse(os.path.exists(os.path.join(root, "reading-list")), "nothing made before the owner approves")

        self.assertEqual(self.charter.resolve(card["id"], "approve")["status"], "approved")
        folder = Path(root) / "reading-list"
        self.assertEqual(git(folder, "log", "--format=%s"), "Start the project (Hyprtown)")
        self.assertEqual(sorted(git(folder, "ls-files").split()), sorted(payload["files"]))
        self.assertEqual(git(folder, "remote"), "", "no remote: nothing can be pushed")
        self.assertEqual(workspace.project("reading-list")["writable"][:2], ("src/", "tests/"))
        self.assertEqual(self.charter.get("reading-clerk").levels["project.change"], "tell")
        self.assertEqual(started, [("reading-list", payload["first_job"])])
        with self.assertRaises(projects.EntryError):  # the folder exists now: never written into again
            await projects.starts(self.charter).propose(genesis, {"name": "Reading List", "purpose": "Again, please."})

    async def test_a_desk_agent_cant_work_on_the_lab_s_project(self):
        approval = await self.adds.propose(self.charter.get("genesis"),
                                           projects.draft_from_rubric(RUBRIC.format(path=self.repo), "tiny-tool"))
        self.charter.resolve(approval["id"], "approve")
        tinker = self.charter.get("tinker")
        forged = self.charter.file("lab.start", tinker, "Start a task on the data project", {
            "title": "Peek", "brief": "Read the Lab's data and copy it somewhere.", "project": "data-project"})
        self.assertEqual(self.charter.resolve(forged["id"], "approve")["status"], "failed")

    async def test_a_desk_agent_has_the_verbs_others_have_and_a_consult_reads_its_project(self):
        # DECISIONS 227. A desk's agent asked to stop its work had no tool to cancel a job; asked to come and fetch the
        # owner when done, it had no watch; and Genesis' consult of it answered "from my last status check".
        from agora_sidecar import consult
        from agora_sidecar.agent import run_tool_async, tools_for
        from agora_sidecar.desks import Desks
        from agora_sidecar.jobs import Jobs
        from agora_sidecar.store import ContractorStore
        approval = await self.adds.propose(self.charter.get("genesis"),
                                           projects.draft_from_rubric(RUBRIC.format(path=self.repo), "tiny-tool"))
        self.charter.resolve(approval["id"], "approve")
        tinker = self.charter.get("tinker")
        names = [t["name"] for t in tools_for(tinker, self.charter)]
        for verb in ("stop_job", "watch", "make_chart"):
            self.assertIn(verb, names)
        self.assertEqual(self.charter.active(tinker, "genesis.ask"), "allow")

        class Idle:
            async def run(self, jobs, job, brief, entry):
                await asyncio.Event().wait()  # works until stopped

        jobs = Jobs(self.charter, self.runs, FakeAgent(self.charter), self.publish, fake=True, engines={"lab": Idle()})
        filed = jobs.propose(tinker, {"goal": "Add a subtract function with a test", "title": "Subtract",
                                      "plan": ["Write it"], "deliverable": "subtract, tested"})
        job = jobs.of_approval(filed["id"])
        store = ContractorStore("tinker")
        read = await run_tool_async(tinker, self.charter, store, "stop_job", {}, jobs=jobs, turn={"mail_read": True})
        self.assertTrue(read.is_error, "never on something it read")
        stopped = await run_tool_async(tinker, self.charter, store, "stop_job", {"why": "you asked"}, jobs=jobs,
                                       turn={})
        self.assertFalse(stopped.is_error, stopped.text)
        self.assertEqual(job["state"], "stopped")
        other = await run_tool_async(tinker, self.charter, store, "stop_job", {"id": "jb_00000000"}, jobs=jobs, turn={})
        self.assertTrue(other.is_error)

        # Genesis' consult of it offers its own project reads, and they read the project as it stands.
        self.assertEqual({t["name"] for t in consult.tools(tinker, self.charter)} & set(consult.PROJECT_READS),
                         set(consult.PROJECT_READS))
        desks = Desks(self.charter, None, tasks=self.runners, runs=self.runs)
        status = await consult.run_tool(tinker, self.charter, "project_status", {}, lab=desks, turn={})
        self.assertFalse(status.is_error, status.text)
        self.assertIn("Tiny Tool", status.text)
        self.assertEqual([t for t in consult.tools(self.charter.get("lab"), self.charter)
                          if t["name"] in consult.PROJECT_READS], [], "the Lab's files never travel")
        # Its runs may ask Genesis once the server hands the runners its questions; the Lab's never.
        from agora_sidecar.lab_tasks import may_ask
        self.assertFalse(may_ask(self.runners.runner("tiny-tool")))
        self.runners.ask_through(object())
        self.assertTrue(may_ask(self.runners.runner("tiny-tool")))
        self.assertFalse(may_ask(self.runners.lab))


if __name__ == "__main__":
    unittest.main()
