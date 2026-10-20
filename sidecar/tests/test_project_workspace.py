"""The owner's other repositories (workspace.PROJECTS, DECISIONS 148): a listed project's tasks work in a private
worktree of it on an `agora/` branch, write only what its allowlist names, and merge only the exact commit the owner
approved. Against a throwaway repository shaped like ~/Projects/data-project, never the real one."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from agora_sidecar import workspace
from agora_sidecar.workspace import (PolicyError, ProjectWorkspace, MergeBlocked, git, project, project_merge,
                                     project_may_write)

FILES = {
    ".gitignore": "data/raw/\noutputs/\n*.duckdb\ndocs/requests/*.private.txt\n",
    "CLAUDE.md": "# The owner's own instructions\n",
    "README.md": "# Data project\n",
    "scripts/screens.py": "print('screens')\n",
    "scripts/pull_data.sh": "#!/bin/sh\n",
    "findings/2026-10-08-first.md": "# First pass\n",
    "docs/primer.md": "# Primer\n",
    "docs/requests/README.txt": "RECORDS REQUESTS TRACKER\n",
    "docs/notes/Welcome.md": "notes\n",
    "data/README.md": "# Data\n",
}
UNTRACKED = {
    "outputs/dashboard/headline.csv": "metric,value\nRows,3\n",
    "outputs/names.csv": "name\nSample Person\n",
    "data/raw/local.csv": "Name\nSample Person\n",
    "docs/requests/05-x.private.txt": "a contact\n",
}


def make_project() -> Path:
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
    root = Path(tempfile.mkdtemp(prefix="ledger-"))
    for relative, text in FILES.items():
        (root / relative).parent.mkdir(parents=True, exist_ok=True)
        (root / relative).write_text(text)
    git(root, "init", "-q", "-b", "main")
    git(root, "config", "user.name", "Owner")
    git(root, "config", "user.email", "owner@example.invalid")
    git(root, "add", "-A")
    git(root, "commit", "-qm", "init")
    for relative, text in UNTRACKED.items():
        (root / relative).parent.mkdir(parents=True, exist_ok=True)
        (root / relative).write_text(text)
    return root


class AllowlistTests(unittest.TestCase):
    def test_the_listed_project_is_exactly_what_the_owner_approved(self):
        # Pinned so any widening shows up in review (DECISIONS 68): one project, one contractor, these paths.
        self.assertEqual(list(workspace.PROJECTS), ["data-project"])
        entry = project("data-project")
        self.assertEqual(entry["root"], Path.home() / "Projects" / "data-project")
        self.assertEqual(entry["contractor"], "lab")
        self.assertEqual(entry["writable"], ("scripts/", "findings/", "docs/", "tests/", "README.md"))
        self.assertEqual(entry["suffixes"], (".py", ".md", ".txt", ".sql"))
        self.assertIsNone(project("agent-agora"), "Hyprtown itself is Builder's, under its own rules")
        self.assertIsNone(project("../etc"))

    def test_what_a_task_may_write(self):
        entry = project("data-project")
        for allowed in ("scripts/templates.py", "scripts/sql/flags.sql", "findings/2026-10-09-stations.md",
                        "docs/requests/08-state-office.txt", "docs/requests/README.txt", "tests/test_flags.py", "README.md"):
            self.assertTrue(project_may_write(entry, allowed), allowed)
        for refused in ("data/README.md", "data/raw/local.csv", "outputs/dashboard/x.csv", "outputs/notes.md",
                        ".gitignore", "CLAUDE.md", "docs/requests/05-x.private.txt",
                        "scripts/pull_data.sh", "scripts/data.csv", "findings/chart.png", ".git/config",
                        "scripts/.git/x.py", "scripts/../CLAUDE.md", "README.txt", "readme.md", "docs"):
            self.assertFalse(project_may_write(entry, refused), refused)
        # Agora's own allowlist is unchanged by the project's.
        self.assertFalse(workspace.may_write("scripts/templates.py"))


class ProjectWorkspaceTests(unittest.TestCase):
    def setUp(self):
        self.repo = make_project()
        self.ws = ProjectWorkspace.create("data-project", "run_lab1", self.repo)

    def tearDown(self):
        self.ws.remove(delete_branch=True)

    def test_a_private_worktree_on_its_own_branch_outside_the_repository(self):
        self.assertEqual(self.ws.branch, "agora/lab-run-lab1")
        self.assertEqual(self.ws.root, Path(os.environ["AGORA_HOME"]) / "worktrees" / "run_lab1")
        self.assertFalse(str(self.ws.root.resolve()).startswith(str(self.repo.resolve())))
        self.assertEqual(self.ws.started_on, "main")
        self.assertEqual(git(self.repo, "rev-parse", "--abbrev-ref", "HEAD"), "main", "the owner's checkout is untouched")
        self.assertEqual(git(self.repo, "status", "--porcelain"), "")
        # The project's outputs are there to read; its raw data and private files are not copied.
        self.assertIn("Rows,3", self.ws.read("outputs/dashboard/headline.csv"))
        self.assertFalse((self.ws.root / "data" / "raw").exists())
        self.assertFalse((self.ws.root / "docs" / "requests" / "05-x.private.txt").exists())

    def test_writes_follow_the_projects_allowlist(self):
        self.assertIn("Created", self.ws.write("findings/2026-10-09-stations.md", "# Stations\n"))
        self.assertIn("Edited", self.ws.edit("scripts/screens.py", "screens", "screens, again"))
        self.ws.write("README.md", "# Ledger\n\nMore.\n")
        for refused in ("CLAUDE.md", ".gitignore", "data/raw/x.py", "outputs/dashboard/x.md",
                        "docs/requests/05-x.private.txt", "scripts/pull_data.sh"):
            with self.assertRaises(PolicyError, msg=refused):
                self.ws.write(refused, "x\n")
        os.symlink("/etc", self.ws.root / "scripts" / "elsewhere")
        with self.assertRaises(PolicyError):
            self.ws.write("scripts/elsewhere/passwd.py", "x\n")

    def test_the_commit_holds_only_what_the_rules_allow_and_outputs_never(self):
        self.ws.write("findings/2026-10-09-stations.md", "# Stations\n")
        (self.ws.root / "outputs" / "dashboard" / "headline.csv").write_text("changed\n")
        (self.ws.root / "CLAUDE.md").write_text("# Changed behind the tools' back\n")
        self.assertEqual(self.ws.violations(), ["CLAUDE.md"])
        with self.assertRaises(PolicyError):
            self.ws.commit("Stations")
        git(self.ws.root, f"--git-dir={self.ws.gitdir}", "checkout", "--", "CLAUDE.md")
        sha = self.ws.commit("Stations")
        files = self.ws.stat(sha)["files"]
        self.assertEqual(files, ["findings/2026-10-09-stations.md"], "outputs/ is gitignored and never committed")
        self.assertEqual(git(self.repo, "log", "-1", "--format=%an", sha), "Lab lead (Hyprtown)")
        self.assertEqual(self.ws.check_range(self.ws.base, sha), [])

    def test_the_merge_is_exactly_the_reviewed_commit_checked_again(self):
        entry = project("data-project")
        self.ws.write("findings/2026-10-09-stations.md", "# Stations\n")
        sha = self.ws.commit("Stations")
        # A commit slipped onto the branch after review is refused, as is one that touches what tasks may not.
        with self.assertRaises(PolicyError):
            project_merge(entry, self.repo, self.ws.branch, "0" * 40, self.ws.base, "Stations", "main")
        # The owner's uncommitted work (their own session) blocks the merge; nothing is touched.
        (self.repo / "README.md").write_text("# Ledger, being edited by the owner\n")
        with self.assertRaises(MergeBlocked):
            project_merge(entry, self.repo, self.ws.branch, sha, self.ws.base, "Stations", "main")
        git(self.repo, "checkout", "--", "README.md")
        result = project_merge(entry, self.repo, self.ws.branch, sha, self.ws.base, "Stations", "main")
        self.assertEqual(result["into"], "main")
        self.assertEqual((self.repo / "findings" / "2026-10-09-stations.md").read_text(), "# Stations\n")
        # Nothing was pushed: the repository has no remote here, and merging never pushes.
        self.assertEqual(git(self.repo, "remote"), "")

    def test_a_forbidden_commit_on_the_branch_never_merges(self):
        entry = project("data-project")
        (self.ws.root / ".gitignore").write_text("")
        git(self.ws.root, f"--git-dir={self.ws.gitdir}", "add", "-A")
        git(self.ws.root, f"--git-dir={self.ws.gitdir}", "-c", "user.name=x", "-c", "user.email=x@x", "commit", "-qm",
            "sneak", "--no-verify")
        sha = git(self.ws.root, f"--git-dir={self.ws.gitdir}", "rev-parse", "HEAD")
        problems = self.ws.check_range(self.ws.base, sha)
        self.assertIn(".gitignore", problems)
        self.assertTrue(any(p.startswith("outputs/") for p in problems), "un-ignored outputs show as forbidden")
        with self.assertRaises(PolicyError):
            project_merge(entry, self.repo, self.ws.branch, sha, self.ws.base, "Sneak", "main")
        with self.assertRaises(PolicyError):
            project_merge(entry, self.repo, "builder/run-x", sha, self.ws.base, "Sneak", "main")

    def test_an_unlisted_project_has_no_worktree(self):
        with self.assertRaises(PolicyError):
            ProjectWorkspace.create("agent-agora", "run_lab2", self.repo)
        with mock.patch.dict(workspace.PROJECTS, {}, clear=True):
            with self.assertRaises(PolicyError):
                ProjectWorkspace.create("data-project", "run_lab3", self.repo)
        self.assertNotIn("agora/lab-run-lab2", subprocess.run(["git", "branch"], cwd=self.repo, capture_output=True,
                                                              text=True).stdout)


if __name__ == "__main__":
    unittest.main()
