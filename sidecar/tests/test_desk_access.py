"""DECISIONS 222: "Approve and allow these sites for this desk" on a merge card, a desk's agent asking for a site or a
key on a card only the owner decides, and per-desk API keys that only the desk's sandboxed scripts see. Never the owner's
real registry, keyring or projects; no network."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import desk_keys, lab_merge, lab_tasks, projects, sandbox_linux  # noqa: E402
from agora_sidecar.charter import Charter, ProposalError  # noqa: E402
from agora_sidecar.store import agora_home, write_json  # noqa: E402

KEY = "k3y-0123456789abcdef"


def git(root: Path, *args: str) -> str:
    return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args], cwd=root, check=True,
                          capture_output=True, text=True).stdout.strip()


def owner_desk(**more) -> dict:
    """A desk of the owner's own in a fresh AGORA_HOME/projects.json, with scripts that get the internet."""
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
    draft = {"id": "maps", "name": "Maps", "path": "/srv/maps", "agent": {"id": "noticer", "name": "Noticer"},
             "writable": ["scripts/"], "suffixes": [".py"], "run": {"network": True, "timeout_minutes": 5},
             "network": {"allow": ["weather.gov"]}, **more}
    write_json(agora_home() / "projects.json", {"projects": [projects.stored(projects.check_entry(draft))]})
    return projects.entry("maps")


class AllowTheseSitesTests(unittest.TestCase):

    def test_a_merge_that_asks_only_for_off_list_sites_offers_them_and_only_the_owner_s_press_adds_them(self):
        desk = owner_desk()
        repo = Path(tempfile.mkdtemp(prefix="repo-"))
        git(repo, "init", "-q")
        git(repo, "commit", "-q", "--allow-empty", "-m", "base")
        base = git(repo, "rev-parse", "HEAD")
        (repo / "scripts").mkdir()

        def offer(body: str) -> list[str]:
            (repo / "scripts" / "gauges.py").write_text(body)
            git(repo, "add", "-A")
            git(repo, "commit", "-q", "-m", "change")
            return lab_merge.sites_to_allow(repo, {"base": base, "sha": git(repo, "rev-parse", "HEAD")}, desk)

        good = "import urllib.request\nA = 'https://api.weather.gov/x'\nB = 'https://waterdata.usgs.gov/data'\n"
        self.assertEqual(offer(good), ["waterdata.usgs.gov"])
        self.assertEqual(offer(good + "import subprocess\n"), [], "it asks for more than sites")
        self.assertEqual(offer(good + "C = 'https://' + host\n"), [], "an address built from parts")
        self.assertEqual(offer(good + "D = 'https://10.0.0.1/x'\n"), [], "not a site the list takes")
        self.assertEqual(offer(good), ["waterdata.usgs.gov"])
        self.assertEqual(lab_merge.sites_to_allow(repo, {"base": base, "sha": git(repo, "rev-parse", "HEAD")},
                                                  {**desk, "shipped": True}), [], "a shipped desk's list is code")
        approval = {"payload": {"project": "maps", "allow_sites": ["waterdata.usgs.gov"]}, "decided_by": "charter"}
        runner = SimpleNamespace(is_lab=False, project_id="maps")
        with self.assertRaises(ProposalError):
            lab_tasks.LabRunner.allow_sites(runner, approval)
        approval["decided_by"] = "you (browser)"
        lab_tasks.LabRunner.allow_sites(runner, approval)
        self.assertEqual(projects.entry("maps")["network"]["allow"], ("weather.gov", "waterdata.usgs.gov"))
        self.assertEqual(approval["allowed_sites"], ["waterdata.usgs.gov"])

    def test_charter_takes_an_option_only_from_the_owner_and_only_one_the_card_offers(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        charter = Charter()
        seen = []
        charter.register("test.kind", lambda approval: seen.append(approval.get("option")), None)
        filed = charter.file("test.kind", charter.get("genesis"), "Try", {"options": ["allow_sites"]})
        for by, option in (("charter", "allow_sites"), ("job apr_x", "allow_sites"), ("you", "something_else")):
            with self.subTest(by), self.assertRaises(ValueError):
                charter.resolve(filed["id"], "approve", decided_by=by, option=option)
        self.assertEqual(charter.resolve(filed["id"], "approve", decided_by="you (browser)",
                                         option="allow_sites")["status"], "approved")
        self.assertEqual(seen, ["allow_sites"])


class AccessCardTests(unittest.TestCase):

    def test_an_agent_asks_and_only_approving_widens_its_own_desk(self):
        desk = owner_desk()
        charter = Charter()
        access = projects.ProjectAccess(charter)
        noticer = charter.get("genesis")
        for sites, keys, words in ((["weather.gov"], [], "already has"), (["api.weather.gov"], [], "already has"),
                                   ([], ["NOAA_KEY_PLEASE"], "isn't a key's name"),
                                   ([], [], "at least one"), (["waterdata.usgs.gov"], [], "say why")):
            with self.subTest(words), self.assertRaises(projects.EntryError) as caught:
                access.propose(noticer, desk, sites, keys, "" if words == "say why" else "for the readings")
            self.assertIn(words, str(caught.exception))
        card = access.propose(noticer, desk, ["https://waterdata.usgs.gov/x", "noaa.gov"],
                              ["NOAA_API_KEY"], "River gauge readings and the forecast API.",
                              after_reading=True)
        self.assertEqual((card["status"], card["payload"]["sites"], card["payload"]["keys"]),
                         ("pending", ["waterdata.usgs.gov", "noaa.gov"], ["NOAA_API_KEY"]))
        self.assertTrue(card["payload"]["after_reading"])
        self.assertIn(desk_keys.store_command("maps", "NOAA_API_KEY"), " ".join(card["payload"]["plain"]))
        self.assertEqual(projects.entry("maps")["network"], {"allow": ("weather.gov",)}, "nothing until approved")
        with self.assertRaises(projects.EntryError):
            access.propose(noticer, desk, ["epa.gov"], [], "one more while the first waits")
        charter.resolve(card["id"], "approve", decided_by="you (browser)")
        network = projects.entry("maps")["network"]
        self.assertEqual(network, {"allow": ("weather.gov", "waterdata.usgs.gov", "noaa.gov"),
                                   "keys": ("NOAA_API_KEY",)})
        with self.assertRaises(projects.EntryError):
            access.propose(noticer, {**projects.entry("maps"), "shipped": True}, ["epa.gov"], [], "for the gauge data")


class KeysTests(unittest.TestCase):

    def test_only_a_desk_with_the_internet_gets_its_keys_and_they_never_ride_a_command_line(self):
        desk = owner_desk(network={"keys": ["NOAA_API_KEY", "USGS_API_KEY"]})
        found = {("maps", "NOAA_API_KEY"): KEY}
        keys, missing = desk_keys.values(desk, lambda project, name: found.get((project, name)))
        self.assertEqual((keys, missing), ({"NOAA_API_KEY": KEY}, ["USGS_API_KEY"]))
        offline = {**desk, "run": {**desk["run"], "network": False}}
        self.assertEqual(desk_keys.values(offline, lambda project, name: KEY), ({}, []))
        self.assertEqual(desk_keys.store_command("maps", "NOAA_API_KEY", platform="linux"),
                         "secret-tool store --label='NOAA_API_KEY for the maps desk' service agora-desk-key "
                         "account maps.NOAA_API_KEY")
        self.assertEqual(sandbox_linux.secret_args(keys), b"--setenv\0NOAA_API_KEY\0" + KEY.encode() + b"\0")
        copy, venv = Path(tempfile.mkdtemp(prefix="copy-")), Path(tempfile.mkdtemp(prefix="venv-"))
        (copy / ".venv").mkdir()
        (copy / "outputs").mkdir()
        (venv / "bin").mkdir()
        (venv / "bin" / "python").symlink_to(sys.executable)
        argv = [str(copy / ".venv" / "bin" / "python"), "-B", "scripts/x.py"]
        line = sandbox_linux.project_command(argv, worktree=copy, venv=venv, env={}, secrets_fd=7,
                                             home=Path("/home/owner"))
        self.assertLess(line.index("--clearenv"), line.index("--args"))
        self.assertEqual(line[line.index("--args") + 1], "7", "the keys come from the pipe, never the command line")
        with self.assertRaises(ValueError):
            sandbox_linux.project_command(argv, worktree=copy, venv=venv, env={}, secrets_fd=7, network=False,
                                          home=Path("/home/owner"))
        for bad in ({"PATH": KEY}, {"LD_PRELOAD_KEY": "a b c d e f g h"}, {"X_KEY": "short"}):
            with self.subTest(bad), self.assertRaises(ValueError):
                sandbox_linux.secret_args(bad)
        self.assertEqual(desk_keys.redact(f"GET https://api.weather.gov/data?key={KEY} 200", keys),
                         "GET https://api.weather.gov/data?key=[NOAA_API_KEY] 200")
        folder = Path(tempfile.mkdtemp(prefix="out-"))
        (folder / "cache.json").write_text(json.dumps({"url": f"https://api.weather.gov/?key={KEY}"}))
        (folder / "clean.csv").write_text("a,b\n1,2\n")
        self.assertEqual(desk_keys.scrub_files(folder, ["cache.json", "clean.csv"], keys), ["cache.json"])
        self.assertNotIn(KEY, (folder / "cache.json").read_text())

    @unittest.skipIf(sandbox_linux.problem() if sys.platform.startswith("linux") else "not Linux", "needs bubblewrap")
    def test_a_script_reads_its_key_and_what_it_prints_shows_only_the_name(self):
        desk = owner_desk(network={"keys": ["NOAA_API_KEY"]})
        repo = Path(tempfile.mkdtemp(prefix="maps-"))
        subprocess.run([sys.executable, "-m", "venv", "--without-pip", str(repo / ".venv")], check=True)
        copy = Path(tempfile.mkdtemp(prefix="maps-copy-"))
        (copy / "scripts").mkdir()
        (copy / "scripts" / "key.py").write_text(
            "import os, sys\nkey = os.environ['NOAA_API_KEY']\nprint('got', key, len(key))\n"
            "open('outputs/cache.txt', 'w').write(key)\n")
        desk = {**desk, "readable": {**desk["readable"], "data": None}, "results": "outputs/"}
        ws = SimpleNamespace(root=copy, scratch=False)
        result = asyncio.run(lab_tasks.run_script(ws, repo, ["scripts/key.py"], copy / "logs", "run1", desk=desk,
                                                  keys={"NOAA_API_KEY": KEY}))
        self.assertEqual(result.code, 0, result.output)
        self.assertIn(f"got [NOAA_API_KEY] {len(KEY)}", result.output)
        self.assertNotIn(KEY, result.output + (copy / "logs" / "run1.log").read_text())
        self.assertEqual(desk_keys.scrub_files(copy / "outputs", ["cache.txt"], {"NOAA_API_KEY": KEY}), ["cache.txt"])


if __name__ == "__main__":
    unittest.main()
