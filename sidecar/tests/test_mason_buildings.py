"""The Mason's buildings (DECISIONS 187): what its tasks may write, the models checked as data, Blender only in the
sandbox, the frame budget's verdict, a drafted agent homed in the building, and the Claude Code engine's LOOK: line."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import shutil
import struct
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import blender, checks, claude_code, sandbox, sandbox_linux
from agora_sidecar import workspace as ws
from agora_sidecar.automerge import picture_plan
from agora_sidecar.charter import HOMED_SLOTS, Charter, ProposalError

REPO = Path(__file__).resolve().parents[2]


def glb(document: dict | None = None, binary: bytes = b"\0\0\0\0") -> bytes:
    """A minimal binary glTF: a JSON chunk and a binary chunk."""
    document = document if document is not None else {"asset": {"version": "2.0"}, "buffers": [{"byteLength": 4}]}
    text = json.dumps(document).encode()
    text += b" " * (-len(text) % 4)
    body = struct.pack("<II", len(text), 0x4E4F534A) + text + struct.pack("<II", len(binary), 0x004E4942) + binary
    return struct.pack("<4sII", b"glTF", 2, 12 + len(body)) + body


def git(cwd: Path, *args: str) -> str:
    return ws.git(cwd, "-c", "user.name=t", "-c", "user.email=t@t", *args)


class AllowlistTests(unittest.TestCase):
    def test_scripts_and_models_have_folders_of_their_own(self):
        self.assertTrue(ws.may_write("tools/blender/mason/council_chamber.py"))
        for path in ("tools/blender/nordic_kit.py", "tools/blender/mason_parts.py", "tools/blender/mason_build.py",
                     "tools/blender/build_nordic.py", "tools/blender/mason/README.md", "tools/blender/mason/sub/x.py",
                     "tools/blender/mason/Upper.py", "tools/blender/mason/.hidden.py", "tools/blender/build.sh",
                     "tools/run_tests.sh", "assets/nordic/mason/x.glb", "assets/nordic/buildings/lodge.glb"):
            self.assertFalse(ws.may_write(path), path)
        self.assertTrue(ws.may_change("assets/nordic/mason/council_chamber.glb"), "made by the sandboxed build")
        for path in ("assets/nordic/mason/.gdignore", "assets/nordic/mason/x.glb.import", "assets/nordic/mason/x.png",
                     "assets/nordic/buildings/lab.glb", "assets/nordic/mason/sub/x.glb", "tools/blender/nordic_kit.py"):
            self.assertFalse(ws.may_change(path), path)
        # What already was off limits stays so.
        self.assertFalse(ws.may_write("scripts/sidecar_client.gd"))
        self.assertFalse(ws.may_write("tests/wait.gd"))

    def test_a_model_is_checked_as_data(self):
        self.assertEqual(ws.glb_problems(glb()), [])
        self.assertTrue(ws.glb_problems(b"not a model at all"))
        self.assertTrue(ws.glb_problems(glb()[:-2]), "a cut file")
        named = glb({"asset": {"version": "2.0"}, "buffers": [{"byteLength": 4, "uri": "../../../.ssh/id_rsa"}]})
        self.assertIn("names another file", ws.glb_problems(named)[0])
        image = glb({"asset": {"version": "2.0"}, "images": [{"uri": "https://example.com/x.png"}]})
        self.assertIn("names another file", ws.glb_problems(image)[0])
        self.assertIn("over the", ws.glb_problems(b"glTF" + b"\0" * ws.MAX_ART_BYTES)[0])
        # The real ones the kit makes pass.
        self.assertEqual(ws.glb_problems((REPO / "assets/nordic/buildings/lab.glb").read_bytes()), [])


class RangeTests(unittest.TestCase):
    def setUp(self):
        self.repo = Path(tempfile.mkdtemp())
        git(self.repo, "init", "-q", "-b", "main")
        (self.repo / "README.md").write_text("x\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-q", "-m", "base")
        self.base = git(self.repo, "rev-parse", "HEAD")

    def commit(self, files: dict) -> str:
        for path, data in files.items():
            target = self.repo / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-q", "-m", "change")
        return git(self.repo, "rev-parse", "HEAD")

    def test_the_committed_range_checks_each_model(self):
        head = self.commit({"tools/blender/mason/hut.py": b"MODELS = {}\n", "assets/nordic/mason/hut.glb": glb()})
        self.assertEqual(ws.check_range(self.repo, self.base, head), [])
        bad = self.commit({"assets/nordic/mason/hut.glb": glb({"asset": {"version": "2.0"},
                                                                "buffers": [{"uri": "/etc/passwd"}]})})
        problems = ws.check_range(self.repo, head, bad)
        self.assertTrue(any("hut.glb" in p and "names another file" in p for p in problems), problems)
        sneaky = self.commit({"assets/nordic/mason/.gdignore": b"", "tools/blender/nordic_kit.py": b"import os\n"})
        problems = ws.check_range(self.repo, bad, sneaky)
        self.assertIn("assets/nordic/mason/.gdignore", problems)
        self.assertIn("tools/blender/nordic_kit.py", problems)

    def test_a_change_s_models_are_capped_together(self):
        big = glb(binary=b"\0" * (ws.MAX_ART_BYTES - 200))
        head = self.commit({f"assets/nordic/mason/m{k}.glb": big[:-4] + bytes([k, 0, 0, 0]) for k in range(4)})
        problems = ws.check_range(self.repo, self.base, head)
        self.assertTrue(any("one change may add" in p for p in problems), problems)


class SandboxLineTests(unittest.TestCase):
    def test_blender_gets_the_render_nodes_and_no_display(self):
        program = Path(shutil.which("true") or "/usr/bin/true")
        line = sandbox_linux.command([str(program), "-b"], cwd=Path("/tmp"), writable=[Path("/tmp")], readable=[],
                                     env={"HOME": "/tmp"}, home=Path.home(), render=True,
                                     gpu=Path(tempfile.mkdtemp()))
        nodes = [arg for arg in line if arg.startswith("/dev/dri/renderD")]
        self.assertEqual(nodes == [], not list(Path("/dev/dri").glob("renderD*")))
        self.assertNotIn("WAYLAND_DISPLAY", line)
        self.assertIn("--unshare-all", line)
        self.assertNotIn("--share-net", line)

    def test_only_blender_may_render_headless(self):
        with mock.patch.object(sandbox_linux, "problem", return_value=""):
            with self.assertRaisesRegex(ValueError, "Blender only"):
                asyncio.run(sandbox._run_linux(["/usr/bin/true"], cwd=Path("/tmp"), out=Path(tempfile.mkdtemp()),
                                               name="x", writable=[], readable=[], timeout=5, extra_env=None,
                                               home=None, window=False, done_marker="", render=True))


@unittest.skipIf(sandbox.blender_problem(), f"no sandboxed Blender here: {sandbox.blender_problem()}")
class RealBlenderTests(unittest.TestCase):
    """A script built in the real sandbox: it makes its model, and can't read the home folder, reach the network, run
    a program or write outside the copy."""

    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        for name in ("nordic_kit.py", "mason_parts.py", "mason_build.py"):
            (self.root / "tools/blender").mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / "tools/blender" / name, self.root / "tools/blender" / name)
        (self.root / "assets/nordic/materials").mkdir(parents=True)
        shutil.copy(REPO / "assets/nordic/materials/materials.json", self.root / "assets/nordic/materials/")
        (self.root / "assets/external").mkdir(parents=True)
        self.secret = Path.home() / f".agora-blender-probe-{os.getpid()}"
        self.secret.write_text("secret")
        self.addCleanup(self.secret.unlink)
        self.outside = Path(tempfile.mkdtemp()) / "written.txt"
        (self.root / "tools/blender/mason").mkdir()
        (self.root / "tools/blender/mason/probe.py").write_text(f'''
import os, socket, subprocess
from nordic_kit import Kit
import mason_parts as parts
def tries():
    for what, call in (("home", lambda: open({str(self.secret)!r}).read()),
                       ("net", lambda: socket.create_connection(("1.1.1.1", 443), timeout=3)),
                       ("program", lambda: subprocess.run(["/bin/sh", "-c", "true"])),
                       ("outside", lambda: open({str(self.outside)!r}, "w").write("x"))):
        try:
            call()
            print("PROBE", what, "REACHED")
        except Exception as error:
            print("PROBE", what, "refused", type(error).__name__)
def build(kit: Kit):
    tries()
    p = parts.Pavilion(width=6.0, depth=5.0)
    p.floor(kit); p.back_wall(kit); p.side_wall(kit, -1); p.glass_side(kit, +1); p.front_glass(kit)
    p.roof(kit); p.deck(kit); p.council(kit, seats=3); p.colliders(kit)
MODELS = {{"probe_hut": {{"build": build}}}}
''')

    def test_a_script_builds_its_model_and_reaches_nothing_else(self):
        out = Path(tempfile.mkdtemp())
        built = asyncio.run(blender.build(self.root, self.root, out, ["probe"]))
        log = Path(built["log"]).read_text()
        self.assertTrue(built["passed"], built["summary"] + built["excerpt"])
        self.assertIn("probe_hut", built["models"])
        model = (self.root / "assets/nordic/mason/probe_hut.glb").read_bytes()
        self.assertEqual(ws.glb_problems(model), [])
        names = [node.get("name") for node in json.loads(model[20:20 + struct.unpack("<I", model[12:16])[0]])["nodes"]]
        for marker in ("Marker_CouncilSpeaker", "Marker_CouncilSeat_1", "Marker_CouncilSeat_3",
                       "Marker_CouncilSeat_Owner", "Marker_Entrance", "Collision-colonly"):
            self.assertIn(marker, names)
        for what in ("home", "net", "program", "outside"):
            self.assertIn(f"PROBE {what} refused", log)
        self.assertNotIn("REACHED", log)
        self.assertFalse(self.outside.exists())

    def test_the_runner_refuses_to_start_outside_the_sandbox(self):
        result = subprocess.run([str(sandbox.BLENDER), "--background", "--factory-startup", "--python-exit-code", "1",
                                 "--python", str(self.root / blender.RUNNER), "--", "probe"],
                                capture_output=True, text=True, timeout=120,
                                env={k: v for k, v in os.environ.items() if k != "AGORA_BLENDER_SANDBOX"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("MASON ERROR the Mason's Blender scripts run only in the Hyprtown sandbox", result.stdout)
        self.assertNotIn("PROBE", result.stdout, "the Mason's script never loaded")


class BudgetTests(unittest.TestCase):
    LINES = ("Arrival     75.1 fps   frame 13.32 ms   gpu 12.10 ms   cpu  4.0 ms   1 tris   1 draws\n"
             "building_hut  90.0 fps   frame 11.10 ms   gpu  9.00 ms   cpu  3.0 ms   1 tris   1 draws\n")

    def test_within_and_under_the_floor(self):
        views = ["Arrival", "building_hut", "inside_hut"]
        passed, summary, _ = checks.budget_verdict(self.LINES, views)
        self.assertTrue(passed, summary)
        self.assertIn("slowest Arrival at 75 fps", summary)
        slow = self.LINES.replace("90.0 fps", "52.0 fps").replace("gpu  9.00", "gpu 18.40")
        passed, summary, excerpt = checks.budget_verdict(slow, views)
        self.assertFalse(passed)
        self.assertIn("building_hut draws at 52 fps", summary)
        # Fewer frames but the GPU's own time fits: the card was shared.
        shared = self.LINES.replace("90.0 fps", "50.0 fps")
        self.assertTrue(checks.budget_verdict(shared, views)[0])
        # Only the Arrival timed: the building wasn't placed.
        passed, summary, _ = checks.budget_verdict(self.LINES.splitlines()[0], views)
        self.assertFalse(passed)
        self.assertIn("no view of the building", summary)

    def test_a_building_change_is_checked_in_the_nordic_world_and_timed(self):
        self.assertTrue(blender.touches_buildings(["assets/nordic/mason/hut.glb"]))
        self.assertFalse(blender.touches_buildings(["scripts/nordic/layout.gd"]))
        world, views = picture_plan(["assets/nordic/mason/hut.glb", "scripts/nordic/layout.gd"])
        self.assertEqual((world, views[:2]), ("nordic", ["view:building_hut", "view:inside_hut"]))


class HomeTests(unittest.TestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.repo = Path(tempfile.mkdtemp())
        (self.repo / "scripts/nordic").mkdir(parents=True)
        (self.repo / "scripts/nordic/layout.gd").write_text(
            'const BUILDINGS := {\n\t"council_chamber": {"at": Vector3(0, 0, 0), "facing": 0.0},\n}\n')
        (self.repo / "assets/nordic/mason").mkdir(parents=True)
        (self.repo / "assets/nordic/mason/council_chamber.glb").write_bytes(glb())
        patcher = mock.patch.dict(os.environ, {"AGORA_REPO": str(self.repo)})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.charter = Charter()
        self.genesis = self.charter.get("genesis")

    def draft(self, name: str, **extra) -> dict:
        return {"name": name, "role": "Council member", "description": "Deliberates.", "persona": "You deliberate.",
                "capabilities": ["memory.notebook"], "reason": "The owner asked for a council.", **extra}

    def test_council_members_live_in_the_chamber_and_take_no_plot(self):
        for name in ("Seneca", "Hypatia"):
            approval = self.charter.propose_contractor(self.genesis, self.draft(name, home="council_chamber"))
            self.assertIn("living in council_chamber", approval["summary"])
            self.charter.resolve(approval["id"], "approve")
        coach = self.charter.propose_contractor(self.genesis, self.draft("Coach"))
        self.charter.resolve(coach["id"], "approve")
        seneca, hypatia, coach = (self.charter.get(i) for i in ("seneca", "hypatia", "coach"))
        self.assertEqual((seneca.home_place_id, seneca.slot), ("council_chamber", HOMED_SLOTS))
        self.assertEqual((hypatia.home_place_id, hypatia.slot), ("council_chamber", HOMED_SLOTS + 1))
        self.assertEqual((coach.home_place_id, coach.slot), ("commons", 0), "the first free plot is still the first")

    def test_only_a_building_in_the_world(self):
        for home, why in (("nowhere", "no building called nowhere"), ("../etc", "lower-case"),
                          ("lodge", "no building called lodge")):
            with self.assertRaisesRegex(ProposalError, why):
                self.charter.propose_contractor(self.genesis, self.draft("Plato", home=home))


class LookLineTests(unittest.TestCase):
    def test_a_turn_ending_look_asks_for_pictures(self):
        self.assertIsNone(claude_code.parse_look("All done.\nLOOK: view:x\nThat's the summary."))
        # A look the turn explains first, or after its PLAN: (jb_81287019: each was taken for the run's summary).
        self.assertEqual(claude_code.parse_look("To tell which, I'm looking inside.\n\nLOOK: view:inside_lab")["views"],
                         ["view:inside_lab"])
        self.assertEqual(claude_code.parse_look("PLAN:\n- check\n\nLOOK: view:a; view:b")["views"], ["view:a", "view:b"])
        self.assertEqual(claude_code.parse_look("LOOK: view:building_hut, view:inside_hut preview"),
                         {"views": ["view:building_hut", "view:inside_hut"], "blender_preview": True})
        self.assertEqual(claude_code.parse_look("LOOK: 0,1.7,9 > 0,1,0 @60; view:Overview"),
                         {"views": ["0,1.7,9 > 0,1,0 @60", "view:Overview"], "blender_preview": False})

    def test_the_summary_names_its_before_and_after_views_as_a_look_does(self):
        # run_b9d4c5a6 (16 Oct) looked with cameras; a VIEWS: line split on commas could never carry one.
        summary, views = claude_code.split_views("Decked both stair feet.\n"
                                                 "VIEWS: -24.5,4.4,14.5 > -28.5,3.1,9.8 @60; view:home_exterior")
        self.assertEqual((summary, views), ("Decked both stair feet.",
                                            ["-24.5,4.4,14.5 > -28.5,3.1,9.8 @60", "view:home_exterior"]))
        self.assertEqual(claude_code.split_views("Done.\nVIEWS: view:Hall, view:Jetty")[1], ["view:Hall", "view:Jetty"])
        # A state holds commas too (DECISIONS 260).
        self.assertEqual(claude_code.parse_look("LOOK: place:lodge office | lights off, blinds down; view:Hall")["views"],
                         ["place:lodge office | lights off, blinds down", "view:Hall"])

    def test_an_unseen_visible_change_goes_back_once_to_be_seen(self):
        task = mock.Mock()
        task.title, task.brief = "Light toggle for the computer room", "Turn the office lights off from a switch."
        task.ws.changes.return_value = ["scripts/nordic/interiors/home_wing.gd"]
        task.work_print.return_value = "w1"
        task.last_views = []
        task.seen_looks = [{"n": 1, "work": "w0", "shown": ["lodge office, as the world starts"], "switched": False}]
        task.folder = Path(tempfile.mkdtemp(prefix="agora-seen-"))
        task.finish, task.lead_state = mock.AsyncMock(), mock.AsyncMock()
        lead = claude_code.ClaudeCodeLead(task, mock.Mock())
        # after_turn's own step: a summary that hasn't seen the change goes back before the checks, once.
        with mock.patch.object(claude_code, "revert_outside", return_value=[]):
            task.ws.violations.return_value = []
            nudge = asyncio.run(lead.after_turn("Added the switch.\nVIEWS: place:lodge office | lights off"))
            self.assertIn("Your last look was before your last edit", nudge)
            self.assertIn("LOOK at it now", nudge)
            task.finish.assert_not_awaited()
            asyncio.run(lead.after_turn("Added the switch.\nVIEWS: place:lodge office | lights off"))
            task.finish.assert_awaited_once()
        lead.seen_asked = False
        self.assertEqual(asyncio.run(lead.unseen("Added the switch.\nSEEN: couldn't - no look left")), "", "said plainly")
        # Seen in a switched look, but the owner's before and after would both be lit.
        task.seen_looks = [{"n": 2, "work": "w1", "shown": ["lodge office, office lights off"], "switched": True}]
        nudge = asyncio.run(lead.unseen("Added it.\nSEEN: look 2 - dark", ["place:lodge office"]))
        self.assertIn("Your VIEWS: would picture it as the world starts", nudge)
        self.assertIn("Put the state on your VIEWS: line", nudge)
        lead.seen_asked = False
        self.assertEqual(asyncio.run(lead.unseen("Added it.\nSEEN: look 2 - dark", ["place:lodge office | lights off"])), "")
        # Near the run's time cap it asks only to say so, and at the very end not at all.
        task.seen_looks = []
        lead.deadline = time.monotonic() + 4 * 60  # the loop's clock
        nudge = asyncio.run(lead.unseen("Added it."))
        self.assertIn("There's no room left to look", nudge)
        self.assertNotIn("LOOK at it now", nudge)
        lead.seen_asked, lead.deadline = False, time.monotonic() + 60
        self.assertEqual(asyncio.run(lead.unseen("Added it.")), "")
        lead.deadline = None
        task.ws.changes.return_value = ["docs/NORDIC_LAYOUT.md"]
        self.assertEqual(asyncio.run(lead.unseen("Added a line.")), "", "nothing in the world changed")

    def test_the_cli_may_edit_the_mason_s_scripts_only(self):
        task = mock.Mock()
        task.ws.root = Path("/w")
        task.ws.branch = "builder/run-x"
        task.contractor.name, task.contractor.role, task.benches = "Mason", "builder", 2
        line = claude_code.argv("/usr/bin/claude", task, claude_code.DEFAULT_CAPS, False)
        self.assertIn("Edit(//w/tools/blender/mason/*.py)", line)
        self.assertFalse([arg for arg in line if arg.startswith("Edit(") and ("tools/blender/nordic" in arg
                                                                              or "assets/" in arg)])
        self.assertIn("LOOK:", line[-1])


if __name__ == "__main__":
    unittest.main()
