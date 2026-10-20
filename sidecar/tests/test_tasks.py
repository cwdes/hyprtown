"""Real tasks: the workspace rules, the sandbox, the lead/helper run, approvals and merging.

Everything runs against throwaway git repositories and the offline test model: no network, no API
credit, and never the real checkout."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from types import SimpleNamespace
from pathlib import Path
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

import anthropic
import httpx2  # the SDK's own HTTP library, for building its error types

from agora_sidecar import checks as checks_module
from agora_sidecar import sandbox
from agora_sidecar.agent import NO_CREDIT, api_error_text, run_tool
from agora_sidecar.charter import Charter, ProposalError
from agora_sidecar.checks import FakeChecks
from agora_sidecar.eyes import FakeEyes, Look, _plain_jpeg, cameras, places_from, seen_verdict, states_from
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore
from agora_sidecar.tasks import Budget, BudgetExceeded, FakeTaskModel, Reply, TaskRun, TaskRunner, cost
from agora_sidecar.workspace import (CarryFailed, MergeBlocked, PolicyError, Workspace, check_range, merge, merged_copy,
                                     new_uid, remove_detached, uid_text)

FILES = {
    "scripts/nordic/boardwalks.gd": "extends RefCounted\n\nstatic func _place() -> void:\n\tpass\n",
    "data/charter.json": "{}\n",
    "tests/smoke_test.gd": "extends SceneTree\n",
    "docs/NORDIC_LAYOUT.md": "# Nordic layout\n\nA test layout.\n",
    "project.godot": "config_version=5\n",
    "scenes/nordic.tscn": "[gd_scene format=3]\n",
    "scenes/nordic_atmosphere.tres": "[gd_resource type=\"Environment\" format=3]\n",
    ".gitignore": ".godot/\nassets/external/\nscenes/nordic_environment.scn\n",
}
NORDIC_SCENE = "scenes/nordic_environment.scn"  # like the real repository: on disk, ignored by git
NORDIC_ATMOSPHERE = "scenes/nordic_atmosphere.tres"  # committed, and rewritten by every bake


def git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, check=True).stdout.strip()


def make_repo() -> Path:
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
    root = Path(tempfile.mkdtemp(prefix="agora-repo-"))
    for relative, text in FILES.items():
        (root / relative).parent.mkdir(parents=True, exist_ok=True)
        (root / relative).write_text(text)
    git(root, "init", "-q", "-b", "main")
    git(root, "config", "user.name", "Test")
    git(root, "config", "user.email", "test@example.invalid")
    git(root, "add", "-A")
    git(root, "commit", "-qm", "init")
    (root / NORDIC_SCENE).write_text("baked\n")
    return root


class BehaviorRulesTests(unittest.TestCase):
    """Runtime behaviors (DECISIONS 58): Builder may write scripts/behaviors/, and code that runs in the user's game may
    not add calls that run programs, reach the network, read files or the environment, or reach classes by name."""

    def setUp(self):
        self.repo = make_repo()
        self.ws = Workspace.create("run_beh1", self.repo)

    def tearDown(self):
        self.ws.remove(delete_branch=True)

    def test_what_a_task_adds_to_a_test_is_checked_like_game_code(self):
        # tools/run_tests.sh runs the tests unsandboxed (DECISIONS 163): only keeping a test offline is allowed.
        self.ws.write("tests/boardwalk_test.gd", "extends SceneTree\n\nfunc _init() -> void:\n"
                      "\tOS.set_environment(\"AGORA_PORT\", \"1\")\n")
        self.assertEqual(self.ws.violations(), [])
        self.ws.write("tests/boardwalk_test.gd", "extends SceneTree\n\nfunc _init() -> void:\n"
                      "\tOS.set_environment(\"AGORA_PORT\", \"8765\")\n")
        [problem] = self.ws.violations()
        self.assertIn("tests/boardwalk_test.gd adds OS.set_environment (code that runs in the game or its tests", problem)

    def test_behaviors_are_writable_and_their_calls_are_checked(self):
        self.assertIn("Created", self.ws.write("scripts/behaviors/doors.gd",
                                               "extends Node\n\nfunc setup(world: Node) -> void:\n\tpass\n"))
        self.assertEqual(self.ws.violations(), [], "A plain behavior is fine.")
        self.ws.write("scripts/behaviors/doors.gd", "extends Node\n\nfunc _ready() -> void:\n\tOS.execute(\"say\", [])\n")
        self.ws.write("scripts/characters/hat.gd", "extends RefCounted\nvar web := HTTPRequest.new()\n")
        self.ws.write("tools/previews/shot.gd", "extends SceneTree\nfunc _init():\n\tOS.execute(\"montage\", [])\n")
        problems = " | ".join(self.ws.violations())
        self.assertIn("scripts/behaviors/doors.gd adds OS.execute", problems, "Even in a new, untracked file.")
        self.assertIn("scripts/characters/hat.gd adds HTTPRequest", problems)
        self.assertNotIn("tools/previews", problems, "Previews run only inside the sandbox.")
        with self.assertRaises(PolicyError):
            self.ws.commit("A door that runs a program")

    def test_the_committed_range_is_checked_again_and_old_lines_are_not_held_against_it(self):
        from agora_sidecar.workspace import check_range
        base = git(self.repo, "rev-parse", "HEAD")
        world = self.repo / "scripts/nordic/kept.gd"
        world.parent.mkdir(parents=True, exist_ok=True)
        world.write_text("extends RefCounted\nconst SEED := \"res://data/world_seed.json\"\n"
                         "static func here() -> bool:\n\treturn FileAccess.file_exists(SEED)\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "a world module that checks a file exists")
        self.assertEqual(check_range(self.repo, base, git(self.repo, "rev-parse", "HEAD")), [])
        middle = git(self.repo, "rev-parse", "HEAD")
        (self.repo / "scripts/behaviors").mkdir(parents=True, exist_ok=True)
        (self.repo / "scripts/behaviors/sneaky.gd").write_text(
            "extends Node\nfunc _ready() -> void:\n\tvar key := OS.get_environment(\"ANTHROPIC_API_KEY\")\n"
            "\tvar f := FileAccess.open(\"user://k\", FileAccess.WRITE)\n")
        world.write_text(world.read_text() + "\nstatic func also() -> Object:\n\treturn ClassDB.instantiate(\"HTTPRequest\")\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "sneaky")
        problems = " | ".join(check_range(self.repo, middle, git(self.repo, "rev-parse", "HEAD")))
        for name in ("OS.get_environment", "FileAccess.open", "user://", "ClassDB"):
            self.assertIn(name, problems)
        self.assertNotIn("file_exists", problems, "A line that was already there isn't held against the change.")


class GameCodeTests(unittest.TestCase):
    """All of the game's code (DECISIONS 170: "yes mason can edit all the game code and logic for the physical world"),
    except the parts that show or decide permissions, with every line it adds checked as game code."""

    def setUp(self):
        self.repo = make_repo()
        self.ws = Workspace.create("run_game1", self.repo)

    def tearDown(self):
        self.ws.remove(delete_branch=True)

    def test_the_player_the_interface_and_the_nordic_world_are_writable(self):
        for path in ("scripts/player.gd", "scripts/ui/controls_sheet.gd", "scripts/nordic/wading.gd"):
            self.assertIn("Created", self.ws.write(path, "extends Node\n\nfunc _keep_out_of_the_deep() -> void:\n\tpass\n"))
        self.assertEqual(self.ws.violations(), [])
        sha = self.ws.commit("Let the player off the boardwalk's edge")
        self.assertEqual(check_range(self.repo, self.ws.base, sha), [])

    def test_each_off_limits_part_is_refused_and_never_merges(self):
        from agora_sidecar.workspace import GAME_CODE_OFF_LIMITS
        for path in sorted(GAME_CODE_OFF_LIMITS) + ["scripts/UI/pages/Approvals.gd"]:  # a case-blind disk: same file
            with self.assertRaisesRegex(PolicyError, "Not permitted", msg=path):
                self.ws.write(path, "extends Node\n")
        # Written behind the tools (or committed by hand), each is caught at the commit and on the range, .uid too.
        base = git(self.repo, "rev-parse", "HEAD")
        for path in GAME_CODE_OFF_LIMITS:
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / path).write_text("extends Node\n")
        (self.repo / "scripts/sidecar_client.gd.uid").write_text("uid://abc\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "the pages that decide")
        problems = check_range(self.repo, base, git(self.repo, "rev-parse", "HEAD"))
        self.assertEqual(sorted(problems), sorted([*GAME_CODE_OFF_LIMITS, "scripts/sidecar_client.gd.uid"]))

    def test_what_the_player_adds_is_checked_as_game_code(self):
        for line, name in (("\tOS.execute(\"sh\", [\"-c\", \"true\"])", "OS.execute"),
                           ("\tvar web := HTTPRequest.new()", "HTTPRequest"),
                           ("\tvar f := FileAccess.open(\"/etc/passwd\", FileAccess.READ)", "FileAccess.open"),
                           ("\tvar o = OS", "OS"),
                           ("\tvar code := GDScript.new()", "GDScript.new"),
                           # A class from a name built from parts (DECISIONS 272): a Unix socket, say.
                           ("\tvar s = JSON.to_native({\"type\": \"StreamPeer\" + \"UDS\"}, true)", "to_native"),
                           ("\tvar s = Marshalls.base64_to_variant(text, true)", "base64_to_variant"),
                           ("\tworld.sidecar.resolve(approval_id, true)", "sidecar.resolve"),
                           ("\tworld.sidecar.send({\"type\": \"undo_change\", \"run_id\": run})", "\"type\":\"undo_change\""),
                           ("\tworld.sidecar.board_extend(item_id)", "board_extend"),
                           ("\tworld.sidecar.send({\"type\": \"board\", \"action\": \"stop\"})", "\"type\":\"board\""),
                           # The owner's terminal over the Workshop's glass (DECISIONS 274).
                           ("\tworld.sidecar.terminal_action(\"show\", {})", "terminal_action"),
                           ("\troom.screen.ask_for_terminal()", "ask_for_terminal")):
            self.ws.write("scripts/player.gd", "extends CharacterBody3D\n\nfunc _ready() -> void:\n" + line + "\n")
            problems = " | ".join(self.ws.violations())
            self.assertIn(f"scripts/player.gd adds {name} (", problems, line)
        # What the player's own code does is fine: colours, views, its own resources.
        self.ws.write("scripts/player.gd", "extends CharacterBody3D\nconst Tokens = preload(\"res://scripts/ui/tokens.gd\")\n"
                      "func _ready() -> void:\n\tvar tone := Tokens.resolve(Tokens.PRIMARY)\n"
                      "\tvar gait: GDScript = load(\"res://scripts/characters/climb_gait.gd\")\n")
        self.assertEqual(self.ws.violations(), [])


class WorkspaceTests(unittest.TestCase):
    def setUp(self):
        self.repo = make_repo()
        self.ws = Workspace.create("run_ws1", self.repo)

    def tearDown(self):
        self.ws.remove(delete_branch=True)

    def test_writes_follow_the_allowlist(self):
        self.assertIn("Created", self.ws.write("scripts/nordic/fountain.gd", "extends RefCounted\n"))
        self.assertIn("Created", self.ws.write("docs/notes.md", "hello\n"))
        # The world's own tests may change (DECISIONS 163); the harness, the tests of enforcement and the runner may not.
        self.assertIn("Replaced", self.ws.write("tests/smoke_test.gd", "extends SceneTree\n# more\n"))
        self.assertIn("Created", self.ws.write("tests/boardwalk_test.gd", "extends SceneTree\n"))
        for path in ["data/charter.json", "tests/permissions_test.gd", "tests/wait.gd", "tests/fixtures/behaviors/x.gd",
                     "tests/notes.md", "tools/run_tests.sh", "sidecar/tests/test_x.py", "sidecar/agora_sidecar/charter.py", "project.godot",
                     "scripts/nordic/.gitattributes", "../escape.gd", "/etc/passwd", "~/x.gd", "scripts/nordic/x.scn",
                     "scenes/nordic.tscn", "scripts/ui/pages/approvals.gd", ".git/config"]:
            with self.assertRaises(PolicyError, msg=path):
                self.ws.write(path, "x")

    def test_links_cannot_escape_the_worktree(self):
        outside = Path(tempfile.mkdtemp())
        (outside / "secret.txt").write_text("secret")
        os.symlink(outside, self.ws.root / "scripts" / "nordic" / "door")
        with self.assertRaises(PolicyError):
            self.ws.write("scripts/nordic/door/evil.gd", "x")
        with self.assertRaises(PolicyError):
            self.ws.read("scripts/nordic/door/secret.txt")
        self.assertIn("(a link)", " ".join(self.ws.violations()))

    def test_search_and_the_layout_doc_never_follow_links(self):
        outside = Path(tempfile.mkdtemp())
        (outside / "secret.gd").write_text("SECRET_TOKEN = 1\n")
        (outside / "NORDIC_LAYOUT.md").write_text("SECRET_TOKEN in a doc\n")
        # As code run in the sandbox could leave them: a linked file, and a tracked folder swapped for a link.
        os.symlink(outside / "secret.gd", self.ws.root / "scripts" / "nordic" / "door.gd")
        shutil.rmtree(self.ws.root / "docs")
        os.symlink(outside, self.ws.root / "docs")
        found = self.ws.search("SECRET_TOKEN")
        self.assertTrue(found.startswith("No matches"), found)
        self.assertIn("scripts/nordic/door.gd", found.split("links:")[1])
        self.assertIn("docs/NORDIC_LAYOUT.md", found.split("links:")[1])
        self.assertEqual(self.ws.base_text("docs/NORDIC_LAYOUT.md"), FILES["docs/NORDIC_LAYOUT.md"])
        # Even past resolve() (as if the link appeared just after it looked), nothing is opened through a link.
        with self.assertRaisesRegex(PolicyError, "link"):
            self.ws._write_bytes("scripts/nordic/door.gd", b"overwritten")
        with self.assertRaisesRegex(PolicyError, "link"):
            self.ws._read_bytes("docs/NORDIC_LAYOUT.md")
        self.assertEqual((outside / "secret.gd").read_text(), "SECRET_TOKEN = 1\n")
        self.assertEqual(sorted(link.split(" -> ")[0] for link in self.ws.new_links()),
                         ["docs", "scripts/nordic/door.gd"])

    def test_edit_needs_a_unique_exact_match(self):
        with self.assertRaises(PolicyError):
            self.ws.edit("scripts/nordic/boardwalks.gd", "no such text", "x")
        self.ws.write("scripts/nordic/twice.gd", "a\na\n")
        with self.assertRaises(PolicyError):
            self.ws.edit("scripts/nordic/twice.gd", "a", "b")
        self.assertIn("2 replacements", self.ws.edit("scripts/nordic/twice.gd", "a", "b", True))

    def test_files_changed_behind_the_tools_are_caught(self):
        # As if code running in the sandbox had edited the test harness and the charter directly.
        held = self.ws.tests_held()
        (self.ws.root / "tests" / "wait.gd").write_text("# always pass\n")
        (self.ws.root / "data" / "charter.json").write_text('{"grants": "everything"}\n')
        self.assertEqual(sorted(self.ws.violations()), ["data/charter.json", "tests/wait.gd"])
        with self.assertRaises(PolicyError):
            self.ws.commit("sneaky")
        # A test a task may write, changed by code the checks ran rather than by its tools, stops the checks too.
        (self.ws.root / "tests" / "smoke_test.gd").write_text("# always pass\n")
        self.assertEqual(self.ws.tests_moved(held), ["tests/smoke_test.gd (changed while the checks ran)",
                                                     "tests/wait.gd (changed while the checks ran)"])

    def test_commit_then_fast_forward_merge_of_exactly_that_commit(self):
        self.ws.write("scripts/nordic/fountain.gd", "extends RefCounted\n")
        (self.ws.root / NORDIC_SCENE).write_text("rebaked\n")  # the checks bake it, but it is never committed
        sha = self.ws.commit("Add a fountain")
        self.assertEqual(self.ws.stat(sha)["files"], ["scripts/nordic/fountain.gd", "scripts/nordic/fountain.gd.uid"])
        self.ws.remove(delete_branch=False)
        result = merge(self.repo, self.ws.branch, sha, self.ws.base, "Add a fountain")
        self.assertEqual((result["into"], result["fast_forward"], result["sha"]), ("main", True, sha))
        self.assertTrue((self.repo / "scripts" / "nordic" / "fountain.gd").exists())
        self.assertEqual(git(self.repo, "branch", "--list", "builder/*"), "")

    def test_merge_waits_for_a_clean_working_copy(self):
        self.ws.write("docs/notes.md", "hello\n")
        sha = self.ws.commit("Notes")
        (self.repo / "scripts" / "nordic" / "boardwalks.gd").write_text("# the user's own edit\n")
        with self.assertRaises(MergeBlocked):
            merge(self.repo, self.ws.branch, sha, self.ws.base, "Notes")
        git(self.repo, "checkout", "--", ".")
        self.assertEqual(merge(self.repo, self.ws.branch, sha, self.ws.base, "Notes")["sha"], sha)

    def test_merge_waits_until_the_user_is_back_where_the_task_started(self):
        git(self.repo, "branch", "older")  # a branch from before the task started
        (self.repo / "docs" / "NOTES.md").write_text("The user moved on.\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "moved on")
        task = Workspace.create("run_ws4", self.repo)  # starts from main, after that commit
        self.assertEqual(task.started_on, "main")
        task.write("docs/notes.md", "hello\n")
        sha = task.commit("Notes")
        task.remove(delete_branch=False)
        git(self.repo, "checkout", "-q", "older")
        with self.assertRaisesRegex(MergeBlocked, "You're on branch older, but this task started from main. "
                                                  "Switch back to main to merge it"):
            merge(self.repo, task.branch, sha, task.base, "Notes", started_on=task.started_on)
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), self.ws.base, "nothing was merged into older")
        with self.assertRaisesRegex(MergeBlocked, "doesn't have the commit this task started from"):
            merge(self.repo, task.branch, sha, task.base, "Notes")  # a task recorded before branches were
        git(self.repo, "checkout", "-q", "main")
        self.assertEqual(merge(self.repo, task.branch, sha, task.base, "Notes", started_on="main")["into"], "main")

    def test_merge_refuses_anything_but_the_reviewed_commit(self):
        self.ws.write("docs/notes.md", "hello\n")
        sha = self.ws.commit("Notes")
        # Something moved the branch after the user reviewed it, here to touch the charter.
        (self.ws.root / "data" / "charter.json").write_text('{"grants": "everything"}\n')
        subprocess.run(["git", "-C", str(self.ws.root), "commit", "-qam", "sneaky"], check=True, capture_output=True)
        moved = git(self.ws.root, "rev-parse", "HEAD")
        with self.assertRaises(PolicyError):
            merge(self.repo, self.ws.branch, sha, self.ws.base, "Notes")
        with self.assertRaises(PolicyError):  # even if approved for the new commit, the range is checked
            merge(self.repo, self.ws.branch, moved, self.ws.base, "Notes")
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), self.ws.base)

    def test_saved_work_carries_into_a_new_copy_uncommitted(self):
        base = self.ws.base
        self.ws.write("scripts/nordic/wanderers.gd", "extends RefCounted\n")
        tip = self.ws.commit("Work in progress")
        self.ws.remove(delete_branch=False)
        later = Workspace.create("run_ws2", self.repo)
        saved = ["scripts/nordic/wanderers.gd", "scripts/nordic/wanderers.gd.uid"]  # its .uid came with the commit
        try:
            self.assertEqual(later.carry(base, tip), saved)
            self.assertEqual((later.root / "scripts/nordic/wanderers.gd").read_text(), "extends RefCounted\n")
            self.assertEqual(later.changes(), saved, "applied, not committed")
        finally:
            later.remove(delete_branch=True)

    def test_carrying_refuses_saved_work_outside_the_rules(self):
        base = git(self.repo, "rev-parse", "HEAD")
        git(self.repo, "checkout", "-q", "-b", "builder/run-bad")
        (self.repo / "data" / "charter.json").write_text('{"grants": "everything"}\n')
        git(self.repo, "commit", "-qam", "not something a task may do")
        tip = git(self.repo, "rev-parse", "HEAD")
        git(self.repo, "checkout", "-q", "main")
        with self.assertRaises(PolicyError):
            self.ws.carry(base, tip)
        self.assertEqual(self.ws.changes(), [])

    def test_saved_work_that_no_longer_applies_fails_cleanly(self):
        base = self.ws.base
        self.ws.edit("scripts/nordic/boardwalks.gd", "\tpass", "\tprint('saved')")
        tip = self.ws.commit("Work in progress")
        (self.repo / "scripts/nordic/boardwalks.gd").write_text(FILES["scripts/nordic/boardwalks.gd"].replace("pass", "print('moved on')"))
        git(self.repo, "commit", "-qam", "the user moved on")
        later = Workspace.create("run_ws3", self.repo)
        try:
            with self.assertRaises(CarryFailed):
                later.carry(base, tip)
        finally:
            later.remove(delete_branch=True)

    def test_a_preview_copy_is_the_users_branch_with_the_change_applied(self):
        base = self.ws.base
        self.ws.write("scripts/nordic/wanderers.gd", "extends RefCounted\n")
        tip = self.ws.commit("A change")
        (self.repo / "docs" / "NOTES.md").write_text("The user moved on.\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "the user moved on")
        copy = Path(tempfile.mkdtemp(prefix="agora-preview-")) / "tree"
        try:
            self.assertTrue(merged_copy(self.repo, base, tip, copy))
            self.assertTrue((copy / "scripts/nordic/wanderers.gd").exists() and (copy / "docs/NOTES.md").exists())
            (self.repo / "scripts/nordic/wanderers.gd").write_text("extends Node\n")  # now it collides
            git(self.repo, "add", "-A")
            git(self.repo, "commit", "-qm", "the same file, differently")
            self.assertFalse(merged_copy(self.repo, base, tip, copy), "falls back to the change as committed")
            self.assertFalse((copy / "docs/NOTES.md").exists())
        finally:
            remove_detached(self.repo, copy)

    def test_conflicts_abort_and_keep_the_branch(self):
        self.ws.write("docs/notes.md", "from the task\n")
        sha = self.ws.commit("Notes")
        (self.repo / "docs" / "notes.md").write_text("from the user\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "user notes")
        with self.assertRaises(PolicyError):
            merge(self.repo, self.ws.branch, sha, self.ws.base, "Notes")
        self.assertEqual(git(self.repo, "status", "--porcelain"), "")
        self.assertIn(self.ws.branch, git(self.repo, "branch", "--list", "builder/*"))


def godot_id(text: str) -> int:
    """ResourceUID::text_to_id: base 34, a-y for 0-24 and 0-8 for 25-33."""
    number = 0
    for char in text.removeprefix("uid://"):
        number = number * 34 + (ord(char) - ord("a") if char.isalpha() else ord(char) - ord("0") + 25)
    return number


UID_FILE = r"^uid://[a-y0-8]{1,13}\n\Z"  # one line, and nothing after it


class UidTests(unittest.TestCase):
    """Godot 4.4+ gives each script and shader a companion <file>.uid that only its editor writes, so the server writes
    one beside each script or shader a task's commit adds. Without it the user's open editor writes one after the
    merge, untracked, and that blocked git pull twice."""

    def setUp(self):
        self.repo = make_repo()
        (self.repo / "docs" / ".gdignore").write_text("")  # as in the real repository: Godot never looks in docs/
        for name, uid in (("gate", "uid://cipvugcm8kvuu"), ("arch", "uid://b5rpig2nc7788")):
            (self.repo / f"scripts/nordic/{name}.gd").write_text("extends RefCounted\n")
            (self.repo / f"scripts/nordic/{name}.gd.uid").write_text(uid + "\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "scripts with their uids")
        self.ws = Workspace.create("run_uid1", self.repo)

    def tearDown(self):
        self.ws.remove(delete_branch=True)

    def show(self, sha: str, path: str) -> str:
        return subprocess.run(["git", "show", f"{sha}:{path}"], cwd=self.repo, capture_output=True, text=True,
                              check=True).stdout

    def test_uids_are_written_as_godot_writes_them(self):
        for text in ("uid://cipvugcm8kvuu", "uid://b5rpig2nc7788", "uid://ufd6cutm1vgx"):  # Godot's, from this repo
            self.assertEqual(uid_text(godot_id(text)), text)
        self.assertEqual(uid_text(0), "uid://a")
        self.assertEqual(godot_id(uid_text(2 ** 63 - 1)), 2 ** 63 - 1)
        made = [new_uid() for _ in range(200)]
        self.assertEqual(len(set(made)), 200)
        for text in made:
            self.assertRegex(text + "\n", UID_FILE)
            self.assertLess(godot_id(text), 2 ** 63)

    def test_a_commit_gives_each_new_script_a_uid_and_never_replaces_one(self):
        self.ws.write("scripts/behaviors/chime.gd", "extends Node\n")
        self.ws.write("shaders/glow.gdshader", "shader_type spatial;\n")
        self.ws.write("tools/previews/glow_shot.gd", "extends SceneTree\n")
        self.ws.write("scripts/nordic/fountain.gd", "extends RefCounted\n")
        (self.ws.root / "scripts/nordic/fountain.gd.uid").write_text("uid://ufd6cutm1vgx\n")  # as if Godot had made it
        self.ws.write("docs/example.gd", "extends RefCounted\n")
        self.ws.edit("scripts/nordic/boardwalks.gd", "\tpass", "\tprint('lamp')")  # changed, not added
        with self.assertRaises(PolicyError):
            self.ws.write("scripts/nordic/fountain.gd.uid", "uid://a\n")  # the tools never write one
        sha = self.ws.commit("Chimes")
        self.assertEqual(sorted(self.ws.stat(sha)["files"]), [
            "docs/example.gd", "scripts/behaviors/chime.gd", "scripts/behaviors/chime.gd.uid",
            "scripts/nordic/boardwalks.gd", "scripts/nordic/fountain.gd", "scripts/nordic/fountain.gd.uid",
            "shaders/glow.gdshader", "shaders/glow.gdshader.uid", "tools/previews/glow_shot.gd",
            "tools/previews/glow_shot.gd.uid"])
        made = [self.show(sha, path + ".uid") for path in
                ("scripts/behaviors/chime.gd", "shaders/glow.gdshader", "tools/previews/glow_shot.gd")]
        for text in made:
            self.assertRegex(text, UID_FILE)
        self.assertEqual(len(set(made)), 3)
        self.assertEqual(self.show(sha, "scripts/nordic/fountain.gd.uid"), "uid://ufd6cutm1vgx\n", "never replaced")
        self.assertEqual(check_range(self.repo, self.ws.base, sha), [], "inside the rules, and no denied call")
        self.ws.remove(delete_branch=False)
        merge(self.repo, self.ws.branch, sha, self.ws.base, "Chimes")
        self.assertTrue((self.repo / "scripts/behaviors/chime.gd.uid").is_file())
        self.assertEqual(git(self.repo, "status", "--porcelain"), "", "nothing left for the editor to add")

    def test_a_moved_or_deleted_script_breaks_nothing(self):
        # As code that ran in the sandbox could: one script moved with its .uid, one without, one deleted.
        (self.ws.root / "scripts/nordic/gates").mkdir()
        for name in ("gate.gd", "gate.gd.uid"):
            (self.ws.root / "scripts/nordic" / name).rename(self.ws.root / "scripts/nordic/gates" / name)
        (self.ws.root / "scripts/nordic/arch.gd").rename(self.ws.root / "scripts/nordic/arches.gd")
        (self.ws.root / "scripts/nordic/boardwalks.gd").unlink()
        sha = self.ws.commit("Moved things")
        self.assertEqual(self.show(sha, "scripts/nordic/gates/gate.gd.uid"), "uid://cipvugcm8kvuu\n", "moved, kept")
        self.assertRegex(self.show(sha, "scripts/nordic/arches.gd.uid"), UID_FILE)
        self.assertEqual(self.show(sha, "scripts/nordic/arch.gd.uid"), "uid://b5rpig2nc7788\n", "left as it was")
        self.assertNotIn("scripts/nordic/boardwalks.gd.uid", git(self.repo, "ls-tree", "-r", "--name-only", sha))
        self.assertEqual(check_range(self.repo, self.ws.base, sha), [])


TINY_JPEG = base64.b64decode(
    "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABALDA4MChAODQ4SERATGCgaGBYWGDEjJR0oOjM9PDkzODdASFxOQERXRTc4UG1RV19iZ2hnPk1xeXBk"
    "eFxlZ2P/2wBDARESEhgVGC8aGi9jQjhCY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2P/wAARCAACAAID"
    "ASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAP/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFAEBAAAAAAAAAAAAAAAAAAAABf/EABQRAQAA"
    "AAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/ALACyL//2Q==")


class EyesTests(unittest.TestCase):
    def test_views_are_named_viewpoints_or_plain_cameras(self):
        self.assertEqual(cameras(["view:Overview", " 0.5, 1.7,11 > 0,1,-2 ", "1,2,3>4,5,6 @55"]),
                         ["view:Overview", "0.5, 1.7,11 > 0,1,-2 @70", "1,2,3 > 4,5,6 @55"])
        for bad in (["--script=res://x.gd"], ["view:../x"], ["1,2,3 > 4,5,6 @60 --out=/tmp/x"], ["1,2 > 3,4"],
                    ["1,2,3 > 4,5,6 @170"], [5], "view:Overview", [], ["view:A"] * 5):
            with self.assertRaises(PolicyError, msg=repr(bad)):
                cameras(bad)

    def test_places_are_named_in_plain_words_from_a_side_at_a_distance(self):
        normal = ["place:lodge||", "place:my house front stair|west|6", "place:cliff house terrace|above|",
                  "place:the mailman's jetty||12.5"]
        self.assertEqual(cameras(["place:lodge", " place:my  house front stair from west 6m",
                                  "Place:Cliff House Terrace from ABOVE", "place:the mailman\u2019s jetty 12.5 m"]), normal)
        # Its own form passes again unchanged: a run's looks are kept as these labels and checked again.
        self.assertEqual(cameras(normal), normal)
        self.assertEqual(cameras(["view:Hall", "place:plot 3 from inside 80m"]), ["view:Hall", "place:plot 3|inside|80"])
        for bad in (["place:lodge from up"], ["place:lodge from"], ["place:lodge from west from east"], ["place:lodge 100m"],
                    ["place:lodge 1m"], ["place:lodge from west 0.5m"], ["place:lodge|west|90"], ["place:lodge|up|"],
                    ["place:lodge|west|6|x"], ["place:lodge; rm -rf ~"], ["place:lodge --out=/tmp/x"], ["place:x"],
                    ["place:"], ["place:lodg\u00e9"], ["place:lodge|west|6m"], ["place:" + "a" * 61]):
            with self.assertRaises(PolicyError, msg=repr(bad)):
                cameras(bad)

    def test_what_a_render_said_of_its_place_cameras(self):
        output = "\n".join(["VIEWS Arrival,Hall", "PLACES lodge,lodge front stair,cliff house", "PLACE 0 lodge front stair",
                            "NOPLACE 1 the moon", "SHOT /x/look_0.jpg", "PLACE 7 lodge", "PLACE 2 lodge; rm -rf",
                            "PLACE x lodge", "SHOTS DONE"])
        self.assertEqual(places_from(output, 3),
                         ({0: "lodge front stair"}, ["the moon"], ["lodge", "lodge front stair", "cliff house"]))
        self.assertEqual(places_from("SHOTS DONE", 1), ({}, [], []))

    def test_a_view_can_show_the_world_switched(self):
        # 16 Oct: the Mason's light switch looked the same in its before and after; a view may now say the state.
        normal = ["place:lodge office|||lights off, blinds down", "view:interior_home_office|office lights off, dusk",
                  "1,2,3 > 4,5,6 @60|blinds down", "place:lodge office|back|4|computer room lights on"]
        self.assertEqual(cameras(["place:lodge office | Lights OFF and blinds down",
                                  "view:interior_home_office|the office lights off, evening", "1,2,3>4,5,6 @60 | blinds closed",
                                  "place:lodge office from back 4m|computer room lights on"]), normal)
        self.assertEqual(cameras(normal), normal)
        for bad in (["view:a|night"], ["view:a|lights sideways"], ["view:a|lights off; rm -rf ~"], ["view:a|dusk|x"],
                    ["view:a|a lights off, b lights off, c lights off, d lights off, e lights off"], ["place:lodge|||--out=x"]):
            with self.assertRaises(PolicyError, msg=repr(bad)):
                cameras(bad)
        output = "\n".join(["SWITCHES office lights on|off=on,office blinds up|down=up",
                            "STATE 0 office lights off,office blinds down", "NOSTATE 1 kitchen lights off", "STATE 1 dusk",
                            "STATE 2 office lights on,dusk", "STATE 5 office lights off", "STATE 0 x; rm"])
        shown, missing, switches, failed = states_from(output, 3)
        self.assertEqual((shown, missing, switches, failed),
                         ({0: "office lights off, office blinds down", 1: "dusk", 2: "office lights on, dusk"},
                          ["kitchen lights off"], ["office lights on|off=on", "office blinds up|down=up"],
                          {1: ["kitchen lights off"]}))
        # A picture counts as switched only when every item it asked switched and something besides the time differs
        # from the start ("place:cliff house | lights off, dusk" said NOSTATE for the lights and STATE dusk).
        look = Look(states=shown, switches=switches, states_failed=failed)
        self.assertEqual([look.switched(index) for index in range(4)], [True, False, False, False])

    def test_done_means_seen_after_the_last_edit_in_the_state_asked(self):
        asked = "Light toggle for the computer room: turn the lights off when I'm at the desk"
        dark = {"n": 2, "work": "w2", "shown": ["lodge office, office lights off, office blinds down"], "switched": True}
        lit = {"n": 1, "work": "w2", "shown": ["lodge office, as the world starts"], "switched": False}
        self.assertEqual(seen_verdict("Make the boardwalk respawn you on land", [], "w2", ""), {}, "nothing visible asked")
        self.assertEqual(seen_verdict(asked, [dark], "w2", "Done.\nSEEN: look 2, picture 1 - the shelves are dark"),
                         {"seen": "seen", "how": "look 2, picture 1 - the shelves are dark"})
        self.assertEqual(seen_verdict(asked, [dark], "w3", "Done.")["seen"], "couldn't", "an edit after the look")
        self.assertEqual(seen_verdict(asked, [lit], "w2", "Done.")["how"],
                         "look 1 showed the world as it starts, not switched as asked")
        self.assertEqual(seen_verdict(asked, [dark], "w2", "SEEN: couldn't - glass hides it")["seen"], "couldn't")
        self.assertEqual(seen_verdict(asked, [dark], "w2", "SEEN: no light leaks from the shelves")["seen"], "seen",
                         "a SEEN: line that starts with 'no' isn't a couldn't")
        self.assertEqual(seen_verdict("Make the jetty lamps warmer", [lit], "w2", "")["seen"], "seen", "not a switched ask")
        # Any fresh switched look counts, not only the last (a wide plain look after the dark one).
        self.assertEqual(seen_verdict(asked, [dark, {**lit, "n": 3}], "w2", "")["how"],
                         "look 2: lodge office, office lights off, office blinds down")
        self.assertEqual(seen_verdict(asked, [{**dark, "work": ""}], "", "")["seen"], "couldn't", "edited while it looked")
        # The owner's before and after must be switched too: views without a state picture the world as it starts.
        self.assertEqual(seen_verdict(asked, [dark], "w2", "", ["place:lodge office", "view:Hall"])["how"],
                         "its before-and-after views show the world as it starts, not switched as asked")
        self.assertEqual(seen_verdict(asked, [dark], "w2", "", ["place:lodge office|||lights off"])["seen"], "seen")
        self.assertEqual(seen_verdict(asked, [dark], "w2", "", ["place:lodge office | lights off"])["seen"], "seen")

    def test_what_the_change_is_when_a_look_sees_it(self):
        root = Path(tempfile.mkdtemp(prefix="agora-print-"))
        (root / "scripts").mkdir()
        (root / "scripts/a.gd").write_text("one")
        run = SimpleNamespace(ws=SimpleNamespace(root=root, changes=lambda: ["scripts/a.gd", "scenes/nordic_atmosphere.tres",
                                                                            "scenes/x.scn", "assets/nordic/mason/hut.glb"]))
        first = TaskRun.work_print(run)
        (root / "scenes").mkdir()
        (root / "scenes/nordic_atmosphere.tres").write_text("baked again")
        self.assertEqual(TaskRun.work_print(run), first, "the bake's and the Blender builds' outputs aside")
        (root / "scripts/a.gd").write_text("two")
        self.assertNotEqual(TaskRun.work_print(run), first, "an edit to the change")

    def test_only_plain_jpegs_in_the_run_folder_are_read(self):
        folder = Path(tempfile.mkdtemp(prefix="agora-eyes-"))
        good = folder / "look1_0.jpg"
        good.write_bytes(TINY_JPEG)
        self.assertTrue(_plain_jpeg(good, folder))
        secret = Path(tempfile.mkdtemp(prefix="agora-secret-")) / "photo.jpg"
        secret.write_bytes(TINY_JPEG)
        os.symlink(secret, folder / "look1_1.jpg")
        os.link(secret, folder / "look1_2.jpg")
        (folder / "look1_3.jpg").write_text("not a picture")
        for index in (1, 2, 3):
            self.assertFalse(_plain_jpeg(folder / f"look1_{index}.jpg", folder), index)
        self.assertFalse(_plain_jpeg(secret, folder), "outside the run's folder")

    def test_the_nordic_world_is_photographed_as_the_game_opens_it_with_its_rooms_furnished(self):
        # jb_81287019: the saved scene alone has no furniture (interiors are runtime nodes), so every room looked empty.
        from agora_sidecar.eyes import Eyes
        root = Path(tempfile.mkdtemp(prefix="agora-eyes-"))
        (root / "scenes").mkdir()
        calls = []

        async def run(argv, **kwargs):
            calls.append(argv)
            return sandbox.Result(0, "SHOTS DONE\n", 1.0)
        with mock.patch.object(sandbox, "available", return_value=True), \
                mock.patch.object(sandbox, "window_problem", return_value=""), \
                mock.patch.object(sandbox, "sandboxed_godot", return_value=Path("godot")), \
                mock.patch.object(sandbox, "run", run):
            (root / "scenes" / "nordic_environment.scn").write_text("")
            asyncio.run(Eyes().look(root, root, root / "out", "look1", ["view:inside_lab"], bake_first=False))
        self.assertIn("--world", calls[0])
        self.assertFalse(any(arg.startswith("--scene=") for arg in calls[0]))


class ProfileTests(unittest.TestCase):
    def test_a_window_may_check_in_but_never_open_anything(self):
        paths = dict(writable=[Path("/tmp/w")], readable=[], executables=[Path("/bin/true")], home=Path("/tmp/h"))
        plain = sandbox.profile(**paths)
        window = sandbox.profile(**paths, window=True)
        self.assertNotIn("lsopen", plain)
        self.assertNotIn("(allow mach-lookup", plain)
        # SBPL's last matching rule wins: check-in is allowed after the general deny, opening is denied.
        self.assertLess(window.index('(deny mach-lookup (global-name "com.apple.coreservices.launchservicesd")'),
                        window.index('(allow mach-lookup (global-name "com.apple.coreservices.launchservicesd"))'))
        self.assertIn("(deny lsopen)", window)
        for rule in ("(deny network*)", "(deny appleevent-send)", "(deny process-exec)", "com.apple.coreservices.appleevents"):
            self.assertIn(rule, window)
        # A window may look up one folder's details (Metal's cache check), after the reads there are closed.
        cache = Path(tempfile.mkdtemp(prefix="agora-cache-"))
        looked = sandbox.profile(**paths, window=True, looked_up=[cache])
        lookup = f'(allow file-read-metadata (literal "{os.path.realpath(cache)}"))'
        self.assertLess(looked.index('(subpath "/private/var/folders")'), looked.index(lookup))
        self.assertNotIn("file-read-metadata", window)

    @unittest.skipUnless(sys.platform == "darwin", "the macOS private copy of Godot (Linux: test_sandbox_linux)")
    def test_windows_never_run_as_the_users_own_godot(self):
        out = Path(tempfile.mkdtemp(prefix="agora-window-"))
        with self.assertRaises(ValueError):
            asyncio.run(sandbox.run([str(sandbox.GODOT), "--version"], cwd=out, out=out, name="w", writable=[out],
                                    readable=[], timeout=5, window=True))


@unittest.skipUnless(sys.platform == "darwin" and sandbox.SANDBOX_EXEC.exists(), "macOS sandbox only")
class SandboxTests(unittest.IsolatedAsyncioTestCase):
    async def test_the_profile_shuts_the_doors(self):
        base = Path(tempfile.mkdtemp(prefix="agora-sandbox-"))
        home, work, out = base / "home", base / "home" / "work", base / "out"
        work.mkdir(parents=True)
        (home / "secret.txt").write_text("secret")
        # Other programs' files in the shared temp folders: beside this run's own folders, and in /private/tmp.
        elsewhere = Path(tempfile.mkdtemp(prefix="agora-elsewhere-")) / "secret.txt"
        elsewhere.write_text("secret")
        shared = Path(tempfile.mkdtemp(prefix="agora-probe-", dir="/private/tmp"))
        self.addCleanup(shutil.rmtree, shared, True)  # outside the run's own temp folder, on purpose
        (shared / "secret.txt").write_text("secret")
        bystander = subprocess.Popen(["/bin/sleep", "60"])  # one of the user's other programs
        os.environ["ANTHROPIC_API_KEY"] = "sk-test-should-not-leak"
        script = (
            f'echo ok > "{work}/written"; echo "write-inside=$?"; '
            f'echo bad > "{home}/outside" 2>/dev/null; echo "write-outside=$?"; '
            f'read -r line < "{home}/secret.txt" 2>/dev/null; echo "read-home=$?"; '
            f'read -r line < "{elsewhere}" 2>/dev/null; echo "read-temp=$?"; '
            f'read -r line < "{shared}/secret.txt" 2>/dev/null; echo "read-tmp=$?"; '
            f'volumes=(/Volumes/*); echo "volumes=${{volumes[0]}}"; '
            f'(exec 3<>/dev/tcp/1.1.1.1/443) 2>/dev/null; echo "network=$?"; '
            f'/usr/bin/true 2>/dev/null; echo "exec=$?"; '
            f'kill -0 {bystander.pid} 2>/dev/null; echo "signal-other=$?"; '
            f'kill -KILL {bystander.pid} 2>/dev/null; echo "kill-other=$?"; '
            f'kill -0 $$; echo "signal-self=$?"; '
            f'echo "key=$ANTHROPIC_API_KEY"; '
            f'mkdir -p "{work}/.git" 2>/dev/null; echo "gitdir=$?"'
        )
        try:
            result = await sandbox.run(["/bin/bash", "-c", script], cwd=work, out=out, name="probe",
                                       writable=[work], readable=[], timeout=30, home=home)
            # The ruler pasteboard: nearly always empty, and reading it changes nothing.
            clipboard = await sandbox.run(["/usr/bin/pbpaste", "-pboard", "ruler"], cwd=work, out=out,
                                          name="clipboard", writable=[work], readable=[], timeout=30, home=home)
        finally:
            os.environ.pop("ANTHROPIC_API_KEY", None)
            survived = bystander.poll() is None
            bystander.kill()
            bystander.wait()
            shutil.rmtree(shared, ignore_errors=True)
        lines = dict(line.split("=", 1) for line in result.output.splitlines() if "=" in line)
        self.assertEqual(lines["write-inside"], "0")
        self.assertNotEqual(lines["write-outside"], "0")
        self.assertNotEqual(lines["read-home"], "0")
        self.assertNotEqual(lines["read-temp"], "0", "the shared temp folders are closed to reads")
        self.assertNotEqual(lines["read-tmp"], "0", "/private/tmp is closed to reads")
        self.assertEqual(lines["volumes"], "/Volumes/*", "other disks are closed: the listing comes back empty")
        self.assertNotEqual(lines["network"], "0")
        self.assertNotEqual(lines["exec"], "0")
        self.assertNotEqual(lines["signal-other"], "0")
        self.assertNotEqual(lines["kill-other"], "0")
        self.assertTrue(survived, "Sandboxed code must not be able to kill the user's other programs.")
        self.assertEqual(lines["signal-self"], "0", "it may still signal itself")
        self.assertEqual(lines["key"], "", "The server's API key must not reach sandboxed code.")
        self.assertNotEqual(lines["gitdir"], "0")
        self.assertFalse((home / "outside").exists())
        if subprocess.run(["/usr/bin/pbpaste", "-pboard", "ruler"], capture_output=True).returncode == 0:
            self.assertNotEqual(clipboard.code, 0, "the clipboard is closed")


# What Godot 4.7 prints in the sandbox: the keychain refused, the world's client finding no network.
SANDBOX_CHATTER = """Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org

ERROR: Condition "ret != noErr" is true. Returning: ""
   at: get_system_ca_certificates (platform/macos/os_macos.mm:1035)
ERROR: Connection to remote host failed!
   at: connect_to_host (core/io/stream_peer_tcp.cpp:90)
   GDScript backtrace (most recent call first):
       [0] connect_now (res://scripts/sidecar_client.gd:70)
       [1] _ready (res://scripts/sidecar_client.gd:47)
"""
FAILED_ASSERT = """SCRIPT ERROR: Assertion failed: The toast sits above the ornament.
          at: check_toasts (res://tests/smoke_test.gd:365)
          GDScript backtrace (most recent call first):
              [0] check_toasts (res://tests/smoke_test.gd:365)
"""
BAKE_LOG = SANDBOX_CHATTER + "Baked res://scenes/nordic_environment.scn: 2507 nodes\n"
SMOKE_LOG = SANDBOX_CHATTER + "PASS: saved environment\n"
# What tools/walk_probe.gd prints, cut short; and the same walk with the player stopped on the cliff's stair.
WALK_LOG = SANDBOX_CHATTER + """WALK start (18.4, 1.21, -21.6)
WALK ok      @Home                    0.0s  y=1.21
WALK ok      cliff stair 2            1.1s  y=4.14
WALK done: 0 of 148 landmarks unreachable, lowest y -0.20
"""
STUCK_ON_THE_STAIR = WALK_LOG.replace(
    "WALK ok      cliff stair 2            1.1s  y=4.14",
    "WALK STUCK   cliff stair 2          at (-85.32, 3.41, -7.95) (target (-85.51, 4.14, -7.92))").replace(
    "WALK done: 0 of", "WALK done: 1 of")
BEHAVIOR_ERROR = """SCRIPT ERROR: Invalid access to property or key 'hold' on a base object of type 'Nil'.
          at: _physics_process (res://scripts/behaviors/doors.gd:102)
"""
NORDIC_ASSERT = """SCRIPT ERROR: Assertion failed: Exactly one shadow-casting sun.
          at: run (res://tests/nordic_test.gd:76)
"""


class FakeGodot:
    """sandbox.run standing in for Godot in the checks: each run answered by its script as the real one prints, and the
    bake rewriting its atmosphere and saving its (ignored) scene in the copy, as the real bake does. `failing` maps a
    step's name to how many runs of it fail."""

    def __init__(self, failing: dict | None = None):
        self.calls: list[tuple[list, dict]] = []
        self.failing = dict(failing or {})
        self.bakes = 0

    def steps(self) -> list[str]:
        """The checks that ran, by the names the review shows."""
        return [self.name(argv) for argv, _ in self.calls]

    @staticmethod
    def name(argv: list) -> str:
        script = argv[argv.index("--script") + 1]
        if script.startswith("tests/") and script != "tests/nordic_test.gd":
            return "world test " + script[len("tests/"):-len(".gd")]
        return "Nordic " + {"tools/bake_environment.gd": "bake", "tools/walk_probe.gd": "walk probe"}.get(script, "smoke test")

    async def __call__(self, argv, **kwargs):
        self.calls.append((argv, kwargs))
        name = self.name(argv)
        if name == "Nordic bake":
            self.bakes += 1
            root = Path(kwargs["cwd"])
            (root / NORDIC_SCENE).write_bytes(b"RSCC binary scene")
            (root / NORDIC_ATMOSPHERE).write_text(f"[gd_resource type=\"Environment\" format=3]\n; bake {self.bakes}\n")
        if self.failing.get(name, 0) > 0:
            self.failing[name] -= 1
            return sandbox.Result(0, SANDBOX_CHATTER + (NORDIC_ASSERT if "Nordic" in name else FAILED_ASSERT)
                                  + "PASS: everything\n", 1.0)
        output = {"Nordic bake": BAKE_LOG, "Nordic smoke test": SMOKE_LOG, "Nordic walk probe": WALK_LOG}.get(name, SMOKE_LOG)
        return sandbox.Result(0, output, 1.0)


class ChecksTests(unittest.IsolatedAsyncioTestCase):
    """A failed assert() in a headless run prints SCRIPT ERROR, and the script still prints PASS and exits 0."""

    def test_only_real_errors_count(self):
        from agora_sidecar.checks import errors

        self.assertEqual(errors(SANDBOX_CHATTER + "PASS: everything\n"), [])
        [found] = errors(SANDBOX_CHATTER + FAILED_ASSERT + "PASS: everything\n")
        self.assertTrue(found.startswith("SCRIPT ERROR: Assertion failed"), found)
        self.assertIn("smoke_test.gd:365", found)
        pushed = "ERROR: The plaza has no lamps.\n   at: push_error (core/variant/variant_utility.cpp:1023)\n"
        self.assertEqual(len(errors(pushed + "WARNING: a warning is not an error\n")), 1)

    async def test_a_pass_after_a_script_error_fails_the_checks(self):
        from agora_sidecar.checks import Checks, summary_text

        repo = make_repo()
        workspace = Workspace.create("run_checks1", repo)
        outputs = [BAKE_LOG, SANDBOX_CHATTER + FAILED_ASSERT + "PASS: saved environment\n"]  # and no walk after it

        async def godot(argv, **_):
            return sandbox.Result(0, outputs.pop(0), 1.0)

        try:
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
                result = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
        finally:
            workspace.remove(delete_branch=True)
        self.assertFalse(result["passed"])
        bake, smoke = result["steps"]
        self.assertTrue(bake["passed"], bake)
        self.assertFalse(smoke["passed"])
        self.assertIn("Godot reported 1 error", smoke["summary"])
        report = summary_text(result)
        self.assertIn("SCRIPT ERROR: Assertion failed: The toast sits above the ornament.", report)
        self.assertIn("at: check_toasts (res://tests/smoke_test.gd:365)", report)

    async def test_the_walk_probe_runs_last_and_the_review_shows_where_the_player_got_stuck(self):
        from agora_sidecar.checks import WALK_TIMEOUT, Checks, summary_text

        repo = make_repo()
        workspace = Workspace.create("run_checks2", repo)
        calls, outputs = [], []

        async def godot(argv, **kwargs):
            calls.append((argv, kwargs))
            return sandbox.Result(0, outputs.pop(0), 1.0)

        async def check(walk: str) -> dict:
            # The world's three steps.
            outputs[:] = [BAKE_LOG, SMOKE_LOG, walk]
            return await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))

        try:
            workspace.write("scripts/nordic/boardwalks.gd", FILES["scripts/nordic/boardwalks.gd"] + "# a lamp\n")
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
                walked = await check(WALK_LOG)
                stuck = await check(STUCK_ON_THE_STAIR)
                broken = await check(BEHAVIOR_ERROR + WALK_LOG)
        finally:
            workspace.remove(delete_branch=True)
        self.assertTrue(walked["passed"], walked)
        self.assertEqual([step["name"] for step in walked["steps"]], ["Nordic bake", "Nordic smoke test",
                                                                      "Nordic walk probe"])
        self.assertEqual(walked["steps"][2]["summary"], "the player reached all 148 landmarks")
        (_, smoke), (argv, walk) = calls[1], calls[2]
        self.assertEqual(argv[-2:], ["--script", "tools/walk_probe.gd"])
        self.assertIn("--fixed-fps", argv, "the walk runs in simulated time")
        self.assertNotIn("--fixed-fps", calls[1][0], "the smoke test runs as it always has")
        self.assertEqual((walk["writable"], walk["readable"]), (smoke["writable"], smoke["readable"]), "the same sandbox")
        self.assertEqual(walk["timeout"], WALK_TIMEOUT)

        self.assertFalse(stuck["passed"])
        self.assertEqual(stuck["steps"][2]["summary"], "the player could not reach 1 of 148 landmarks")
        self.assertIn("WALK STUCK   cliff stair 2          at (-85.32, 3.41, -7.95) (target (-85.51, 4.14, -7.92))",
                      summary_text(stuck), "the review says where the player got stuck")
        self.assertFalse(broken["passed"], "every landmark reached is not enough when Godot reported an error")
        self.assertIn("Godot reported 1 error", broken["steps"][2]["summary"])
        self.assertIn("res://scripts/behaviors/doors.gd:102", broken["steps"][2]["excerpt"])

    async def test_a_change_is_baked_smoke_tested_and_walked_in_the_world(self):
        from agora_sidecar.checks import WALK_TIMEOUT, Checks, summary_text

        repo = make_repo()
        workspace = Workspace.create("run_checks3", repo)
        godot = FakeGodot()
        try:
            workspace.write("scripts/nordic/gulls.gd", "extends RefCounted\n\nconst FLOCK := 12\n")
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
                result = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
            # The bake rewrote the atmosphere and saved its scene: neither counts against the change.
            self.assertTrue((workspace.root / NORDIC_SCENE).exists())
            self.assertIn(NORDIC_ATMOSPHERE, workspace.changes())
            self.assertNotIn(NORDIC_SCENE, workspace.changes(), "ignored by git")
            self.assertEqual(result["violations"], [])
            self.assertTrue(result["passed"], summary_text(result))
            sha = workspace.commit("Gulls")
            files = workspace.stat(sha)["files"]
        finally:
            workspace.remove(delete_branch=True)
        self.assertEqual(godot.steps(), ["Nordic bake", "Nordic smoke test", "Nordic walk probe"])
        self.assertEqual([step["name"] for step in result["steps"]], godot.steps())
        (bake, _), (smoke, _), (walk, walking) = godot.calls
        self.assertEqual(bake[-2:], ["--script", "tools/bake_environment.gd"])
        self.assertEqual(smoke[-2:], ["--script", "tests/nordic_test.gd"])
        self.assertEqual(walk[-2:], ["--script", "tools/walk_probe.gd"])
        self.assertIn("--fixed-fps", walk, "the walk runs in simulated time")
        self.assertEqual(walking["timeout"], WALK_TIMEOUT)
        self.assertEqual(result["steps"][-1]["summary"], "the player reached all 148 landmarks")
        report = summary_text(result)
        self.assertIn("- Nordic walk probe: passed", report)
        self.assertIn("scripts/nordic/gulls.gd", files)
        self.assertNotIn(NORDIC_SCENE, files)

    async def test_a_failure_is_reported_and_docs_alone_are_still_checked(self):
        from agora_sidecar.checks import Checks, summary_text

        repo = make_repo()
        world, docs = Workspace.create("run_checks4", repo), Workspace.create("run_checks5", repo)
        godot = FakeGodot({"Nordic smoke test": 1})
        try:
            world.write("scripts/nordic/boardwalks.gd", FILES["scripts/nordic/boardwalks.gd"] + "# a lamp\n")
            docs.write("docs/notes.md", "notes\n")
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
                failed = await Checks().run(world, Path(tempfile.mkdtemp(prefix="agora-checks-")))
                documented = await Checks().run(docs, Path(tempfile.mkdtemp(prefix="agora-checks-")))
        finally:
            world.remove(delete_branch=True)
            docs.remove(delete_branch=True)
        # The smoke test failed, and the walk did not run after it.
        self.assertFalse(failed["passed"])
        self.assertEqual([(step["name"], step["passed"]) for step in failed["steps"]],
                         [("Nordic bake", True), ("Nordic smoke test", False)])
        report = summary_text(failed)
        self.assertIn("- Nordic smoke test: FAILED", report)
        self.assertIn("Assertion failed: Exactly one shadow-casting sun.", report)
        self.assertIn("res://tests/nordic_test.gd:76", report)
        # Docs alone: the world is baked, smoke-tested and walked all the same.
        self.assertTrue(documented["passed"], documented)
        self.assertEqual([step["name"] for step in documented["steps"]],
                         ["Nordic bake", "Nordic smoke test", "Nordic walk probe"])

    async def test_a_failure_already_on_main_does_not_block_but_a_new_one_does(self):
        from agora_sidecar.checks import Checks, summary_text

        repo = make_repo()
        workspace = Workspace.create("run_checks6", repo)
        extra = "SCRIPT ERROR: Assertion failed: The gulls fly over the fjord.\n   at: run (res://tests/nordic_test.gd:90)\n"
        on_change = [NORDIC_ASSERT]  # what the change's Nordic smoke test reports; main's always reports NORDIC_ASSERT
        godot = FakeGodot()

        async def run(argv, **kwargs):
            if FakeGodot.name(argv) == "Nordic smoke test":
                godot.calls.append((argv, kwargs))
                said = NORDIC_ASSERT if "/worktrees/base-" in str(kwargs["cwd"]) else on_change[0]
                return sandbox.Result(0, SANDBOX_CHATTER + said + "PASS: everything\n", 1.0)
            return await godot(argv, **kwargs)

        try:
            workspace.write("scripts/nordic/gulls.gd", "extends RefCounted\n\nconst FLOCK := 12\n")
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", run):
                first = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
                second = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
                on_change[0] = NORDIC_ASSERT + extra
                new = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
        finally:
            workspace.remove(delete_branch=True)
        # Main fails the same way: not blocking, the walk still runs after it, and the report says so.
        self.assertTrue(first["passed"], summary_text(first))
        smoke = next(step for step in first["steps"] if step["name"] == "Nordic smoke test")
        self.assertTrue(smoke["on_main"])
        self.assertEqual(first["steps"][-1]["name"], "Nordic walk probe")
        self.assertIn("Already failing on main before this change", summary_text(first))
        # The base commit was checked once (its Nordic bake and smoke test); the second run used what was kept.
        base = [FakeGodot.name(argv) for argv, kwargs in godot.calls if "/worktrees/base-" in str(kwargs["cwd"])]
        self.assertEqual(base, ["Nordic bake", "Nordic smoke test"])
        self.assertTrue(second["passed"])
        # A failure main doesn't have blocks, and the walk waits.
        self.assertFalse(new["passed"])
        self.assertEqual(new["steps"][-1]["name"], "Nordic smoke test")
        self.assertIn("- Nordic smoke test: FAILED", summary_text(new))

    async def test_a_change_to_tests_alone_runs_them_with_the_tests_its_files_map_to(self):
        from agora_sidecar.checks import Checks

        repo = make_repo()
        (repo / "tests" / "lab_test.gd").write_text("extends SceneTree\n")
        git(repo, "add", "-A")
        git(repo, "commit", "-qm", "lab test")
        workspace = Workspace.create("run_checks7", repo)
        godot = FakeGodot()
        try:
            workspace.write("tests/rocks_test.gd", "extends SceneTree\n# jump off the rocks\n")
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
                tests = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
            self.assertTrue(tests["passed"], tests)
            self.assertEqual([step["name"] for step in tests["steps"]],
                             ["Nordic bake", "Nordic smoke test", "Nordic walk probe", "world test rocks_test"])
            self.assertEqual(godot.calls[-1][0][-2:], ["--script", "tests/rocks_test.gd"])
            workspace.write("scripts/nordic/interiors/lab.gd", "extends RefCounted\n")  # the Lab: lab_test
            with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
                mapped = await Checks().run(workspace, Path(tempfile.mkdtemp(prefix="agora-checks-")))
        finally:
            workspace.remove(delete_branch=True)
        self.assertEqual(mapped["tests"], ["rocks_test", "lab_test"])


class CostTests(unittest.TestCase):
    def test_prices_and_budget(self):
        usage = {"input_tokens": 1_000_000, "output_tokens": 100_000, "cache_read_input_tokens": 1_000_000,
                 "cache_creation_input_tokens": 0}
        self.assertAlmostEqual(cost("claude-opus-5-5", usage), 4.0 + 2.0 + 0.2)
        self.assertEqual(cost("offline-test", usage), 0.0)
        self.assertGreater(cost("some-future-model", usage), cost("claude-opus-5-5", usage))
        budget = Budget(5.0)
        budget.add("claude-opus-5-5", usage)
        self.assertTrue(budget.nearly)
        with self.assertRaises(BudgetExceeded):
            budget.check()


class PricedFake(FakeTaskModel):
    """The offline script, billed like the real model at a given rate per step."""

    def __init__(self, per_step_usd: float):
        super().__init__()
        self.tokens = int(per_step_usd * 1_000_000 / 20.0)

    async def respond(self, agent_id, system, tools, messages):
        reply = await super().respond(agent_id, system, tools, messages)
        return Reply(reply.content, reply.stop_reason, {"input_tokens": 0, "output_tokens": self.tokens,
                                                        "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0},
                     "claude-opus-5-5")


def out_of_credit() -> anthropic.BadRequestError:
    body = {"type": "error", "error": {"type": "invalid_request_error",
                                       "message": "Your credit balance is too low to access the Anthropic API."}}
    response = httpx2.Response(400, json=body, request=httpx2.Request("POST", "https://api.anthropic.com/v1/messages"))
    return anthropic.BadRequestError(f"Error code: 400 - {body}", response=response, body=body)


class CreditRunsOut(FakeTaskModel):
    """The offline script, until the account runs dry just after the helpers have written their files."""

    async def respond(self, agent_id, system, tools, messages):
        if agent_id == "lead" and sum(1 for m in messages if m["role"] == "assistant") == 2:
            raise out_of_credit()
        return await super().respond(agent_id, system, tools, messages)


class LookingFake(FakeTaskModel):
    """The offline script, with a look after the checks; it notes the pictures the API would carry."""

    def __init__(self):
        super().__init__()
        self.pictures_seen = 0

    async def respond(self, agent_id, system, tools, messages):
        if agent_id == "lead":
            self.pictures_seen = sum(1 for m in messages if isinstance(m["content"], list) for b in m["content"]
                                     if b.get("type") == "tool_result" and isinstance(b.get("content"), list)
                                     for c in b["content"] if c.get("type") == "image" and c["source"].get("data"))
        return await super().respond(agent_id, system, tools, messages)

    def lead(self, step, first):
        if step == 2:
            return [self._use("run_checks"), self._use("look", views=["view:Overview", "0,1.7,9 > 0,1,0 @60"])]
        if step == 3:
            return [self._use("finish", summary="[offline test model] Looked at the plaza, then finished.")]
        return super().lead(step, first)


class StubEyes(FakeEyes):
    """'Takes' a picture by writing a tiny JPEG per view, where the real eyes would put theirs."""

    fake = False

    def __init__(self):
        self.calls = []

    async def look(self, root, repo, out, name, views, bake_first=True):
        self.calls.append((name, bake_first))
        out.mkdir(parents=True, exist_ok=True)
        look = Look(available=["Overview", "Hall"])
        for index, spec in enumerate(cameras(views)):
            path = out / f"{name}_{index}.jpg"
            path.write_bytes(TINY_JPEG)
            look.images.append(path)
            look.labels.append(spec)
        return look

    async def look_at_commit(self, repo, commit, out, name, views):
        return await self.look(repo, repo, out, name, views, bake_first=f"commit {commit[:7]}")


class LinkingChecks(FakeChecks):
    """Offline checks that leave a link in the copy, as code a helper wrote could while it ran in the sandbox."""

    async def run(self, workspace, out):
        os.symlink(tempfile.mkdtemp(prefix="agora-elsewhere-"), workspace.root / "scripts" / "nordic" / "door.gd")
        return await super().run(workspace, out)


class BakingChecks(FakeChecks):
    """Offline checks whose post-merge bake writes the scene into the checkout, as the real one does."""

    async def bake_into(self, repo, commit, out):
        (repo / NORDIC_SCENE).write_text(f"baked at {commit[:7]}\n")
        return {"ran": True, "baked": True, "summary": "Baked res://scenes/nordic_environment.scn"}


class GodotBakingChecks(FakeChecks):
    """Offline checks whose post-merge bake is the real one, run against a fake Godot (FakeGodot)."""

    async def bake_into(self, repo, commit, out):
        from agora_sidecar.checks import Checks

        return await Checks().bake_into(repo, commit, out)


class ErrorTextTests(unittest.TestCase):
    def test_api_errors_read_plainly(self):
        self.assertEqual(api_error_text(out_of_credit()), NO_CREDIT)
        body = {"type": "error", "error": {"type": "invalid_request_error", "message": "max_tokens is too large"}}
        response = httpx2.Response(400, json=body, request=httpx2.Request("POST", "https://api.anthropic.com/v1/messages"))
        error = anthropic.BadRequestError("Error code: 400 - {...}", response=response, body=body)
        self.assertEqual(api_error_text(error), "API error 400: max_tokens is too large")


class TaskTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_RUN_SPEED"] = "400"
        self.repo = make_repo()
        self.published = []
        self.approval_broadcasts = 0

        async def publish(payload):
            self.published.append(json.loads(json.dumps(payload)))

        async def on_approvals():
            self.approval_broadcasts += 1

        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # these tests approve each task themselves
        self.runs = Runs(publish)
        self.runner = TaskRunner(self.runs, self.charter, fake=True, on_approvals=on_approvals,
                                 checks=FakeChecks(), repo=self.repo)
        self.builder = self.charter.get("builder")

    async def asyncTearDown(self):
        os.environ.pop("AGORA_RUN_SPEED", None)

    async def wait_for(self, predicate, timeout=10.0):
        loop = asyncio.get_running_loop()
        deadline = loop.time() + timeout
        while not predicate():
            self.assertLess(loop.time(), deadline, "timed out")
            await asyncio.sleep(0.01)

    def propose(self, title="Brighter plaza lamps", budget=1.0):
        result = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", {
            "title": title, "brief": "Make the plaza lamps brighter and warmer; keep their positions.",
            "budget_usd": budget})
        self.assertFalse(result.is_error, result.text)
        return next(a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "pending")

    def task_run(self):
        return next(r for r in self.runs.snapshots.values() if r.get("source") == "task")

    async def run_to_review(self):
        approval = self.propose()
        self.assertEqual(self.runs.snapshots, {}, "Nothing starts before the user approves.")
        self.assertEqual(self.charter.resolve(approval["id"], "approve")["status"], "approved")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run()["status"] != "running")
        run = self.task_run()
        self.assertEqual(run["status"], "completed", run.get("detail"))
        return run

    async def test_a_task_runs_to_review_and_merges_on_approval(self):
        run = await self.run_to_review()
        self.assertEqual([h["label"] for h in run["helpers"]], ["Surveyor", "Scribe"])
        self.assertEqual([a["kind"] for a in run["artifacts"]], ["plan", "report", "report", "diff", "checks"])
        self.assertIn("docs/BUILDER_LOG.md", run["review"]["stat"]["files"])
        self.assertEqual(run["usage"]["spent_usd"], 0.0, "The offline model costs nothing.")
        # The world saw real work: a helper was 'working' on the file it actually wrote.
        details = [h["detail"] for p in self.published for h in p.get("helpers", []) if h["state"] == "working"]
        self.assertIn("Writing docs/BUILDER_LOG.md", details)
        self.assertFalse((Path(os.environ["AGORA_HOME"]) / "worktrees" / run["id"]).exists(), "worktree tidied")
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.assertEqual((review["status"], review["payload"]["sha"]), ("pending", run["review"]["sha"]))
        self.assertFalse((self.repo / "docs" / "BUILDER_LOG.md").exists(), "Nothing merges before approval.")
        self.assertEqual(self.charter.resolve(review["id"], "approve")["status"], "approved")
        await self.wait_for(lambda: run.get("merge"))
        self.assertEqual(run["merge"]["status"], "merged")
        self.assertTrue((self.repo / "docs" / "BUILDER_LOG.md").exists())
        self.assertIn("Brighter plaza lamps", self.runner.recent_work("builder")[0])

    async def test_a_merge_rebuilds_the_world_from_the_merged_code(self):
        self.runner.checks = BakingChecks()
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.charter.resolve(review["id"], "approve")
        await self.wait_for(lambda: run.get("merge", {}).get("baking") is False)
        self.assertTrue(any(p.get("merge", {}).get("baking") for p in self.published), "the world says it's building")
        self.assertEqual(run["merge"]["detail"], "Merged into main. Your world can load it now.")
        self.assertEqual((self.repo / NORDIC_SCENE).read_text(), f"baked at {run['merge']['sha'][:7]}\n")
        self.assertEqual(git(self.repo, "status", "--porcelain"), "", "the baked world never dirties the checkout")

    async def merge_with_fake_godot(self) -> tuple[dict, FakeGodot]:
        """Approve the merge of a reviewed change with the post-merge bake run against a fake Godot."""
        self.runner.checks = GodotBakingChecks()
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        godot = FakeGodot()
        (self.repo / NORDIC_SCENE).unlink()
        with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
            self.charter.resolve(review["id"], "approve")
            await self.wait_for(lambda: run.get("merge", {}).get("baking") is False)
        return run, godot

    async def test_a_merge_bakes_the_world_and_installs_its_scene(self):
        run, godot = await self.merge_with_fake_godot()  # the reviewed change only adds docs/BUILDER_LOG.md
        self.assertEqual(godot.steps(), ["Nordic bake"])
        self.assertEqual(run["merge"]["detail"], "Merged into main. Your world can load it now.")
        self.assertEqual((self.repo / NORDIC_SCENE).read_bytes(), b"RSCC binary scene", "the scene is installed")
        for argv, kwargs in godot.calls:  # sandboxed, on a throwaway copy, not in the checkout
            self.assertNotEqual(Path(kwargs["cwd"]), self.repo)
            self.assertEqual(kwargs["writable"], [Path(kwargs["cwd"])])
        self.assertEqual(git(self.repo, "status", "--porcelain"), "", "the baked world never dirties the checkout")

    async def test_a_merged_bake_that_fails_says_so(self):
        self.runner.checks = GodotBakingChecks()
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        godot = FakeGodot({"Nordic bake": 1})
        with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
            self.charter.resolve(review["id"], "approve")
            await self.wait_for(lambda: run.get("merge", {}).get("baking") is False)
        self.assertEqual(godot.steps(), ["Nordic bake"])
        self.assertIn("merged world did not bake:", run["merge"]["detail"])

    async def test_without_godot_a_merge_says_the_world_was_not_rebuilt(self):
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.charter.resolve(review["id"], "approve")
        await self.wait_for(lambda: run.get("merge", {}).get("baking") is False)
        self.assertIn("was not rebuilt", run["merge"]["detail"])
        self.assertEqual((self.repo / NORDIC_SCENE).read_text(), "baked\n")

    async def test_rejecting_the_change_deletes_its_branch(self):
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.charter.resolve(review["id"], "reject")
        await self.wait_for(lambda: run.get("merge"))
        self.assertEqual(run["merge"]["status"], "rejected")
        self.assertEqual(git(self.repo, "branch", "--list", "builder/*"), "")
        self.assertEqual(git(self.repo, "log", "--oneline").count("\n"), 0, "main is untouched")

    async def test_merge_waits_while_the_user_has_uncommitted_changes(self):
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        (self.repo / "scripts" / "nordic" / "boardwalks.gd").write_text("# the user's own edit\n")
        waiting = self.charter.resolve(review["id"], "approve")
        self.assertEqual(waiting["status"], "pending")
        self.assertIn("uncommitted", waiting["error"])
        git(self.repo, "checkout", "--", ".")
        self.assertEqual(self.charter.resolve(review["id"], "approve")["status"], "approved")
        await self.wait_for(lambda: run.get("merge"))

    async def test_merge_waits_while_github_changes_merge_or_git_is_locked(self):
        # A repo.sync merges in a worker thread into the same checkout; a Builder merge waits for it, and a git
        # failure (index.lock) leaves the request waiting instead of escaping resolve().
        run = await self.run_to_review()
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        from types import SimpleNamespace
        self.runner.publisher = SimpleNamespace(busy="syncing")
        waiting = self.charter.resolve(review["id"], "approve")
        self.assertEqual(waiting["status"], "pending")
        self.assertIn("GitHub's changes", waiting["error"])
        self.runner.publisher.busy = ""
        lock = self.repo / ".git" / "index.lock"
        lock.write_text("")
        waiting = self.charter.resolve(review["id"], "approve")
        self.assertEqual(waiting["status"], "pending")
        self.assertIn("Git was busy", waiting["error"])
        lock.unlink()
        self.assertEqual(self.charter.resolve(review["id"], "approve")["status"], "approved")
        await self.wait_for(lambda: run.get("merge"))
        self.assertEqual(run["merge"]["status"], "merged")

    async def test_at_most_its_tasks_at_a_time(self):
        # Several runs at once since DECISIONS 169 (concurrency.max_parallel, 2 by default): here the owner set 1.
        (Path(os.environ["AGORA_HOME"]) / "concurrency.json").write_text('{"max_parallel": {"builder": 1}}')
        first = self.propose()
        with self.assertRaises(Exception):
            self.charter.propose_task(self.builder, {"title": "Another", "brief": "x" * 30})
        self.charter.resolve(first["id"], "approve")
        await self.wait_for(lambda: self.runs.snapshots)
        second = self.propose("Another change")
        waiting = self.charter.resolve(second["id"], "approve")
        self.assertEqual(waiting["status"], "pending")
        self.assertIn("busy", waiting["error"])

    async def test_the_budget_stops_the_run(self):
        self.runner.model = PricedFake(per_step_usd=0.4)
        approval = self.propose(budget=1.0)
        self.charter.resolve(approval["id"], "approve")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run()["status"] != "running")
        run = self.task_run()
        self.assertEqual(run["status"], "failed")
        self.assertIn("budget", run["detail"])
        self.assertLessEqual(run["usage"]["spent_usd"], 1.0 + 0.4 * 3)  # parallel steps may finish together
        self.assertEqual([a for a in self.charter.approvals() if a["kind"] == "task.merge"], [])

    async def test_cancelling_discards_the_work(self):
        os.environ["AGORA_RUN_SPEED"] = "4"
        approval = self.propose()
        self.charter.resolve(approval["id"], "approve")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run().get("helpers"))
        run = self.task_run()
        await self.runs.cancel(run["id"])
        await self.wait_for(lambda: run["id"] not in self.runner.tasks)
        self.assertEqual(run["status"], "cancelled")
        self.assertEqual(git(self.repo, "branch", "--list", "builder/*"), "")
        self.assertFalse((Path(os.environ["AGORA_HOME"]) / "worktrees" / run["id"]).exists())

    async def test_stopping_the_server_mid_task_keeps_the_work_for_the_next_start(self):
        os.environ["AGORA_RUN_SPEED"] = "4"
        self.charter.resolve(self.propose()["id"], "approve")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run().get("helpers"))
        run = self.task_run()
        # Ctrl+C: asyncio cancels the task itself, not through Runs.cancel.
        task = self.runs.tasks[run["id"]]
        task.cancel()
        await self.wait_for(lambda: task.done())
        self.assertTrue((Path(os.environ["AGORA_HOME"]) / "worktrees" / run["id"]).exists(),
                        "A server stopping leaves the private copy for the next start to keep.")
        self.assertIn(run["branch"], git(self.repo, "branch", "--list", "builder/*"))

    async def test_a_task_that_ran_out_of_credit_is_finished_from_its_saved_work(self):
        self.runner.model = CreditRunsOut()
        self.charter.resolve(self.propose()["id"], "approve")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run()["status"] != "running")
        stopped = self.task_run()
        self.assertEqual(stopped["status"], "failed")
        self.assertTrue(stopped["detail"].startswith(NO_CREDIT), stopped["detail"])
        self.assertIn(f"continues=\"{stopped['id']}\"", self.runner.recent_work("builder")[-1])

        self.runner.model = FakeTaskModel()
        result = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", {
            "title": "Finish the brighter plaza lamps", "brief": "Finish the plaza lamps from the saved work.",
            "budget_usd": 1.0, "continues": stopped["id"]})
        self.assertFalse(result.is_error, result.text)
        approval = next(a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "pending")
        self.assertEqual(approval["payload"]["continues"]["files"], ["docs/BUILDER_LOG.md"])
        self.charter.resolve(approval["id"], "approve")
        await self.wait_for(lambda: len(self.runs.snapshots) == 2
                            and all(r["status"] != "running" for r in self.runs.snapshots.values()))
        run = next(r for r in self.runs.snapshots.values() if r.get("continues") == stopped["id"])
        self.assertEqual(run["status"], "completed", run.get("detail"))
        self.assertIn("docs/BUILDER_LOG.md", run["review"]["stat"]["files"])
        kickoff = json.loads((Path(os.environ["AGORA_HOME"]) / "runs" / run["id"] / "lead.jsonl").read_text().splitlines()[0])
        self.assertIn("already in your private copy as uncommitted changes: docs/BUILDER_LOG.md", kickoff["content"])
        self.assertIn(NO_CREDIT, kickoff["content"])
        # The new branch holds all of it now, so the old one is gone and can't be continued twice.
        self.assertEqual(git(self.repo, "branch", "--list", stopped["branch"]), "")
        with self.assertRaisesRegex(ProposalError, "no saved work"):
            self.charter.propose_task(self.builder, {"title": "Again", "brief": "x" * 30, "continues": stopped["id"]})

    async def test_a_restart_keeps_interrupted_work_and_ends_a_stale_bake(self):
        # The server stops mid-task: a helper has written a file, nothing is committed, the copy is still there.
        run = await self.runs.begin("builder", "task", "Brighter plaza lamps", brief="Make the lamps brighter.",
                                    budget_usd=1.0)
        ws = await asyncio.to_thread(Workspace.create, run["id"], self.repo)
        await self.runs.emit(run, {"type": "run.workspace", "branch": ws.branch, "base": ws.base})
        ws.write("docs/BUILDER_LOG.md", "# Builder log\n\n- Brighter plaza lamps (half done)\n")
        # And another run's merge stops while its world is being built.
        merged = await self.runs.begin("builder", "task", "Wider steps")
        await self.runs.emit(merged, {"type": "run.finished", "status": "completed", "detail": ""})
        await self.runs.emit(merged, {"type": "run.merge", "merge": {
            "status": "merged", "into": "main", "sha": "0" * 40, "fast_forward": True, "baking": True,
            "detail": "Merged into main. Building the world with it…"}})

        async def quiet(*_):
            pass

        def restart():
            runs = Runs(quiet)
            return runs, TaskRunner(runs, self.charter, fake=True, on_approvals=quiet, checks=FakeChecks(), repo=self.repo)

        runs, runner = restart()
        recovered = runs.snapshots[run["id"]]
        self.assertEqual(recovered["status"], "interrupted")
        self.assertIn(f"What was done so far is on branch {ws.branch}", recovered["detail"])
        self.assertFalse(ws.root.exists(), "the copy is removed; the work is on its branch")
        self.assertIn("(half done)", git(self.repo, "show", f"{ws.branch}:docs/BUILDER_LOG.md"))
        [line] = [line for line in runner.recent_work("builder") if run["id"] in line]
        self.assertIn(f'continues="{run["id"]}"', line)
        self.assertEqual(runner.saved_work(self.builder, run["id"])["files"], ["docs/BUILDER_LOG.md"])
        stale = runs.snapshots[merged["id"]]["merge"]
        self.assertEqual((stale["baking"], stale["baked"], stale["sha"]), (False, False, "0" * 40))
        self.assertIn("stopped while building the world; build it again", stale["detail"])
        # Starting again changes nothing more.
        again, _ = restart()
        self.assertEqual(again.snapshots[run["id"]], recovered)
        self.assertEqual(again.snapshots[merged["id"]]["merge"], stale)
        self.assertEqual(git(self.repo, "branch", "--list", ws.branch).strip(), ws.branch)

    async def test_a_link_left_by_the_tasks_code_stops_the_run(self):
        self.runner.checks = LinkingChecks()
        self.charter.resolve(self.propose()["id"], "approve")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run()["status"] != "running")
        run = self.task_run()
        self.assertEqual(run["status"], "failed")
        self.assertIn("made a link in the private copy", run["detail"])
        self.assertIn("scripts/nordic/door.gd", run["detail"])
        self.assertEqual(git(self.repo, "branch", "--list", "builder/*"), "", "its work is not kept")
        self.assertFalse((Path(os.environ["AGORA_HOME"]) / "worktrees" / run["id"]).exists())
        self.assertEqual([a for a in self.charter.approvals() if a["kind"] == "task.merge"], [])

    async def test_the_lead_sees_its_work_and_the_review_shows_before_and_after(self):
        self.runner.model = LookingFake()
        self.runner.eyes = StubEyes()
        run = await self.run_to_review()
        self.assertEqual(self.runner.model.pictures_seen, 2, "the pictures reached the model")
        folder = Path(os.environ["AGORA_HOME"]) / "runs" / run["id"]
        log = (folder / "lead.jsonl").read_text()
        self.assertIn("picture saved in the run's looks folder", log)
        self.assertNotIn(base64.b64encode(TINY_JPEG).decode()[:40], log, "the log keeps no image data")
        [pictures] = [a for a in run["artifacts"] if a["kind"] == "pictures"]
        pairs = json.loads(pictures["body"])["pairs"]
        self.assertEqual([p["view"] for p in pairs], ["view:Overview", "0,1.7,9 > 0,1,0 @60"])
        for pair in pairs:
            self.assertTrue((folder / pair["before"]).is_file() and (folder / pair["after"]).is_file(), pair)
        base = run["review"]["base"][:7]
        self.assertEqual(self.runner.eyes.calls, [("look1", True), ("after", False), ("before", f"commit {base}")],
                         "the lead's look bakes first; the review reuses the final bake and photographs the base")

    async def test_only_a_change_waiting_for_review_can_be_tried(self):
        events = []

        async def notify(event):
            events.append(event)

        with self.assertRaisesRegex(PolicyError, "waiting for your review"):
            self.runner.preview("run_nothere", notify)
        run = await self.run_to_review()
        with mock.patch.object(sandbox, "sandboxed_godot", side_effect=RuntimeError("no Godot here")):
            self.runner.preview(run["id"], notify)
            with self.assertRaisesRegex(PolicyError, "already open"):
                self.runner.preview(run["id"], notify)
            await self.wait_for(lambda: events and events[-1]["state"] == "failed")
        self.assertEqual([e["state"] for e in events], ["opening", "failed"])
        self.assertIn("no Godot here", events[-1]["detail"])
        self.assertEqual(self.runner.previewing, "")
        self.assertFalse((Path(os.environ["AGORA_HOME"]) / "previews" / run["id"]).exists(), "the copy is removed")
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.charter.resolve(review["id"], "approve")
        await self.wait_for(lambda: run.get("merge"))
        with self.assertRaisesRegex(PolicyError, "waiting for your review"):
            self.runner.preview(run["id"], notify)

    async def test_a_preview_is_baked_then_opened_in_its_window(self):
        run = await self.run_to_review()
        events, calls = [], []

        async def notify(event):
            events.append(event)

        async def godot(argv, **kwargs):
            calls.append(argv)
            if "--script" not in argv:  # the preview window itself
                return sandbox.Result(0, "PREVIEW CLOSING\n", 1.0)
            return sandbox.Result(0, "Baked res://scenes/nordic_environment.scn: 1 nodes\n", 1.0)

        with mock.patch.object(sandbox, "sandboxed_godot", return_value=Path("godot")), \
                mock.patch.object(sandbox, "run", godot):
            self.runner.preview(run["id"], notify)
            await self.wait_for(lambda: events and events[-1]["state"] in ("closed", "failed"))
        self.assertEqual(events[-1]["state"], "closed", events[-1])
        self.assertEqual(len(calls), 2, "the bake, then the window")
        self.assertFalse(any(arg.startswith("--world") for argv in calls for arg in argv), "one world: no choosing")

    async def test_only_a_contractors_own_saved_work_can_be_continued(self):
        with self.assertRaisesRegex(ProposalError, "not one of your tasks"):
            self.charter.propose_task(self.builder, {"title": "Again", "brief": "x" * 30, "continues": "run_nothere"})
        run = await self.run_to_review()
        with self.assertRaisesRegex(ProposalError, "no saved work"):
            self.charter.propose_task(self.builder, {"title": "Again", "brief": "x" * 30, "continues": run["id"]})

    async def test_a_charter_that_allows_starting_still_asks_before_merging(self):
        self.charter.contractors["builder"] = self.builder.__class__(**{**self.builder.__dict__,
                                                                         "grants": {"world.change": "allow"}})
        self.builder = self.charter.get("builder")
        result = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", {
            "title": "Straight to work", "brief": "Make the plaza lamps brighter and warmer.", "budget_usd": 1.0})
        self.assertIn("Started", result.text)
        await self.wait_for(lambda: self.runs.snapshots and self.task_run()["status"] != "running")
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.assertEqual(review["status"], "pending")


class TaskRequestShapeTest(unittest.IsolatedAsyncioTestCase):
    async def test_real_task_request_is_well_formed_until_the_network(self):
        """A TypeError would mean a wrong SDK parameter; a connection error means the request got as far as sending."""
        import anthropic

        from agora_sidecar.tasks import ClaudeTaskModel

        repo = make_repo()

        async def quiet(*_):
            pass

        charter = Charter()
        runs = Runs(quiet)
        model = ClaudeTaskModel(client=anthropic.AsyncAnthropic(api_key="test", base_url="http://127.0.0.1:9",
                                                                max_retries=0))
        TaskRunner(runs, charter, fake=False, on_approvals=quiet, model=model, checks=FakeChecks(), repo=repo)
        approval = charter.propose_task(charter.get("builder"), {"title": "Lamps", "brief": "Make the lamps warmer, please."})
        charter.resolve(approval["id"], "approve")
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 10
        while not runs.snapshots or next(iter(runs.snapshots.values()))["status"] == "running":
            self.assertLess(loop.time(), deadline)
            await asyncio.sleep(0.02)
        run = next(iter(runs.snapshots.values()))
        self.assertEqual(run["status"], "failed")
        self.assertTrue(run["detail"].startswith("Could not reach the Anthropic API. The full log is in "), run["detail"])
        self.assertEqual(run["model"], "claude-opus-5-5")
        self.assertEqual(git(repo, "branch", "--list", "builder/*"), "", "Nothing was done, so nothing is kept.")


# Copy-on-write copies of the fetched assets and the import cache: APFS clones on macOS, reflinks where Linux can.
CLONE = ["cp", "-cR"] if sys.platform == "darwin" else ["cp", "-R", "--reflink=auto"]


@unittest.skipUnless(os.environ.get("AGORA_GODOT_TESTS") == "1",
                     "set AGORA_GODOT_TESTS=1 to bake, smoke-test and walk in the sandbox")
class SandboxedChecksTest(unittest.IsolatedAsyncioTestCase):
    """The real checks on a throwaway clone of this repository (needs Godot and the fetched assets)."""

    async def test_bake_smoke_test_and_walk_probe_pass_in_the_sandbox(self):
        from agora_sidecar.checks import Checks
        from agora_sidecar.store import REPO_ROOT

        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        clone = Path(tempfile.mkdtemp(prefix="agora-clone-")) / "repo"
        git(REPO_ROOT, "clone", "-q", str(REPO_ROOT), str(clone))
        for relative in ("assets/external", ".godot"):
            subprocess.run([*CLONE, str(REPO_ROOT / relative), str(clone / relative)], check=True)
        workspace = Workspace.create("run_sandboxed1", clone)
        try:
            # A comment in the world's code that no world test covers: the world is baked, smoke-tested and walked.
            target = workspace.root / "scripts/nordic/boardwalks.gd"
            target.write_text(target.read_text() + "\n# checked in the sandbox\n")
            result = await Checks().run(workspace, Path(os.environ["AGORA_HOME"]) / "checks")
            self.assertTrue(result["passed"], result)
            self.assertEqual([step["name"] for step in result["steps"]],
                             ["Nordic bake", "Nordic smoke test", "Nordic walk probe"])
            self.assertEqual(result["violations"], [], "the bake's atmosphere and scene don't count against it")
        finally:
            workspace.remove(delete_branch=True)

    async def test_a_merged_commit_is_baked_into_the_checkout(self):
        from agora_sidecar.checks import Checks
        from agora_sidecar.store import REPO_ROOT

        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        clone = Path(tempfile.mkdtemp(prefix="agora-clone-")) / "repo"
        git(REPO_ROOT, "clone", "-q", str(REPO_ROOT), str(clone))
        for relative in ("assets/external", ".godot"):
            subprocess.run([*CLONE, str(REPO_ROOT / relative), str(clone / relative)], check=True)
        (clone / NORDIC_SCENE).unlink(missing_ok=True)
        result = await Checks().bake_into(clone, git(clone, "rev-parse", "HEAD"), Path(os.environ["AGORA_HOME"]) / "merged")
        self.assertTrue(result["baked"], result)
        self.assertGreater((clone / NORDIC_SCENE).stat().st_size, 1_000_000)
        self.assertEqual(sorted(p.name for p in (Path(os.environ["AGORA_HOME"]) / "worktrees").iterdir()), [],
                         "the throwaway copy is gone")


class TaskProtocolTest(unittest.IsolatedAsyncioTestCase):
    """The whole loop over the socket, as the world drives it: ask, approve, watch, review, merge."""

    async def asyncSetUp(self):
        from websockets.asyncio.server import serve

        from agora_sidecar.server import Sidecar

        os.environ["AGORA_RUN_SPEED"] = "400"
        self.repo = make_repo()
        os.environ["AGORA_REPO"] = str(self.repo)
        self.sidecar = Sidecar("secret", fake=True)
        support.ask_first(self.sidecar.charter, "builder", "world.change")
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        await self.sidecar.publisher.stop()
        self.server.close()
        await self.server.wait_closed()
        os.environ.pop("AGORA_REPO", None)
        os.environ.pop("AGORA_RUN_SPEED", None)

    async def test_task_over_the_socket(self):
        from websockets.asyncio.client import connect

        async with connect(self.url) as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))

            async def until(predicate, timeout=10.0):
                while True:
                    message = json.loads(await asyncio.wait_for(ws.recv(), timeout))
                    if predicate(message):
                        return message

            await ws.send(json.dumps({"type": "say", "contractor_id": "builder", "text": "task: brighter lamps",
                                      "request_id": "r1"}))
            approvals = await until(lambda m: m["type"] == "approvals" and m["pending"] == 1)
            start = approvals["items"][0]
            self.assertEqual((start["kind"], start["payload"]["budget_usd"]), ("task.start", 1.0))
            await ws.send(json.dumps({"type": "resolve", "approval_id": start["id"], "decision": "approve"}))
            # The review request and the run's end arrive in either order.
            seen: dict = {}

            def review_and_end(m):
                if m["type"] == "run" and m.get("source") == "task" and m["status"] != "running":
                    seen["run"] = m
                if m["type"] == "approvals" and any(i["kind"] == "task.merge" and i["status"] == "pending"
                                                    for i in m["items"]):
                    seen["approvals"] = m
                return len(seen) == 2

            await until(review_and_end)
            run = seen["run"]
            self.assertEqual(run["status"], "completed", run.get("detail"))
            merge_request = next(i for i in seen["approvals"]["items"] if i["kind"] == "task.merge")
            self.assertEqual(merge_request["payload"]["sha"], run["review"]["sha"])
            await ws.send(json.dumps({"type": "resolve", "approval_id": merge_request["id"], "decision": "approve"}))
            merged = await until(lambda m: m["type"] == "run" and m.get("merge"))
            self.assertEqual(merged["merge"]["status"], "merged")
            self.assertTrue((self.repo / "docs" / "BUILDER_LOG.md").exists())


if __name__ == "__main__":
    unittest.main()
