import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from agora_sidecar import world_reads


class WorldReads(unittest.TestCase):
    """The Mason's reads in conversation (harness batch 2): committed text in the allowed places only."""

    def setUp(self):
        self.repo = Path(tempfile.mkdtemp(prefix="agora-world-"))
        (self.repo / "scripts").mkdir()
        (self.repo / "docs" / "research").mkdir(parents=True)
        (self.repo / "scripts" / "stairs.gd").write_text("extends Node\nvar rise := 0.42\n")
        (self.repo / "docs" / "research" / "web.md").write_text("a page from the web\n")

        def git(*args):
            subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args], cwd=self.repo, check=True,
                           capture_output=True)
        git("init", "-q", "-b", "main")
        git("add", "-A")
        git("commit", "-qm", "the stairs")
        (self.repo / "scripts" / "secret.gd").write_text("uncommitted\n")  # never committed: never read
        self.enterContext(mock.patch.dict(os.environ, {"AGORA_REPO": str(self.repo)}))

    def test_reads_only_committed_text_in_the_allowed_places(self):
        self.assertIn("var rise := 0.42", world_reads.read("scripts/stairs.gd"))
        self.assertIn("scripts/stairs.gd:2:var rise := 0.42", world_reads.search("RISE"))
        self.assertIn("the stairs", world_reads.status(5))
        self.assertIn("var rise := 0.42", world_reads.commit("HEAD"))
        for refused in ("scripts/secret.gd", "docs/research/web.md", "../outside.gd", "/etc/passwd"):
            with self.subTest(path=refused), self.assertRaises(world_reads.ReadError):
                world_reads.read(refused)
        with self.assertRaises(world_reads.ReadError):
            world_reads.commit("main; rm -rf /")


if __name__ == "__main__":
    unittest.main()
