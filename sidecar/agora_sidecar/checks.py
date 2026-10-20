"""The evidence a task's change carries into review: does the world still bake, do the tests pass, and can
the player still walk everywhere?

Three steps, each only after the one before passed, every time: the world's bake (`tools/bake_environment.gd`), its
smoke test (tests/nordic_test.gd), then the walk probe (tools/walk_probe.gd, 148 legs, seconds), which walks the real
player capsule between the world's landmarks, up the cliff's stair to the cliff house and back, and fails if any of
them can't be reached. (A stair once merged with colliders the player couldn't climb: the bake and the smoke test can't
tell.) All three run the helpers' code, so all three run in the sandbox (sandbox.py), and the workspace's rules are
checked after each step: code that ran during the bake cannot quietly change a test, the charter or anything else
outside what tasks may touch. (A task's tools may write the world's tests since DECISIONS 163, so tests/ is
fingerprinted before any of the change's code runs, Workspace.tests_held, and a test that differs after a step stops the
checks.)

Then the world's own tests (world_tests(), "world test <name>" steps, once the bake is there): every test the change
adds or edits (a test change once merged 113 lines that never ran, DECISIONS 217), and the few that cover the files it
touches (TESTS_FOR, a small map kept by hand), at most MAX_WORLD_TESTS, each retried once when it fails (a test can be
flaky).

The steps stop at the first failure. A step that fails is compared with the same step on the change's base commit
(Baseline, run once per base commit and kept): a failure already there, the same way, is "already failing on main",
doesn't block the change and doesn't stop the steps after it; the report says so. Only new failures block (two runs
once failed three times each on a failure that was already on main). The bake rewrites scenes/nordic_atmosphere.tres,
which workspace.BAKED lets it, and saves scenes/nordic_environment.scn, which git ignores, so neither counts against
the change.

A step passes only if Godot reported no errors (errors()). A failed assert() in a headless run
prints SCRIPT ERROR and skips the rest of that function, yet the test goes on to print PASS and
exit 0, so neither the exit code nor the PASS line is enough.
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import shutil
from pathlib import Path

from . import blender
from . import sandbox
from .concurrency import godot_turn
from .store import agora_home, log as server_log, write_json
from .workspace import Workspace, detached_copy, git, remove_detached

SCENE = "scenes/nordic_environment.scn"

BAKE_TIMEOUT = 240.0
SMOKE_TIMEOUT = 180.0
# The walk probe runs in simulated time (WALK_FLAGS: every frame advances a fixed 1/60 s, as fast as the machine allows),
# with the same result as walking in real time; the timeout is a backstop: its 148 legs take about 16 s.
WALK_FLAGS = ("--fixed-fps", "60")
WALK_TIMEOUT = 120.0

# Code the world loads.
GAME_CODE = ("scripts/", "shaders/")
# The world's tests: a changed test itself runs.
TESTS = "tests/"
# The world's tests the checks run (world_tests()): at most this many, the change's own first, then at most
# MAX_MAPPED_TESTS of those TESTS_FOR maps its files to; each with the timeout tools/run_tests.sh gives a test.
MAX_WORLD_TESTS = 6
MAX_MAPPED_TESTS = 3
WORLD_TEST_TIMEOUT = 300.0
# Tests that need more than a headless Godot: the Agora server (the end-to-end ones). (The smoke test runs as its own
# step.)
TESTS_NOT_RUN = frozenset({"conversation_test", "connection_reload_test"})
# Tests that watch minutes of the world in simulated time, as tools/run_tests.sh runs them.
TEST_FLAGS = {"movement_test": WALK_FLAGS, "agent_walks_test": WALK_FLAGS}
# Which tests cover which files: (path prefix, tests), the first entry that matches a path wins. Kept small and by
# hand: a test named here should exercise the file (it loads it, or the room it furnishes), so a change to the file
# runs it. A path no entry matches runs none beyond the world's steps.
TESTS_FOR: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("scripts/nordic/interiors/lab", ("lab_test",)),
    ("scripts/nordic/interiors/correspondent_post.gd", ("mailman_test",)),
    ("scripts/nordic/interiors/post_routine.gd", ("mailman_test",)),
    ("scripts/nordic/interiors/council_hall.gd", ("council_test",)),
    ("scripts/nordic/interiors/work_board.gd", ("usability_2_test",)),
    ("scripts/nordic/interiors/fire.gd", ("nordic_life_test",)),
    ("scripts/nordic/interiors/", ("nordic_interiors_test",)),
    ("scripts/nordic/layout.gd", ("nordic_buildings_test", "mason_buildings_test")),
    ("scripts/nordic/buildings.gd", ("nordic_buildings_test", "mason_buildings_test")),
    ("scripts/nordic/building_materials.gd", ("nordic_buildings_test",)),
    ("tools/blender/mason/", ("nordic_buildings_test", "mason_buildings_test")),
    ("assets/nordic/mason/", ("nordic_buildings_test", "mason_buildings_test")),
    ("scripts/nordic/terrain.gd", ("nordic_grounded_test",)),
    ("scripts/nordic/mesher.gd", ("nordic_grounded_test",)),
    ("scripts/nordic/materials.gd", ("nordic_grounded_test",)),
    ("scripts/nordic/ground_contact.gd", ("ground_contact_test",)),
    ("scripts/nordic/cliff_rock.gd", ("ground_contact_test",)),
    ("scripts/nordic/flora.gd", ("ground_contact_test",)),
    ("scripts/nordic/rocks.gd", ("ground_contact_test",)),
    ("scripts/nordic/weather.gd", ("nordic_weather_test",)),
    ("scripts/nordic/rain", ("nordic_weather_test",)),
    ("scripts/nordic/wind.gd", ("nordic_weather_test",)),
    ("scripts/nordic/ambience.gd", ("nordic_life_2_test",)),
    ("scripts/nordic/birds.gd", ("nordic_life_2_test",)),
    ("scripts/nordic/sea_life.gd", ("nordic_life_2_test",)),
    ("scripts/nordic/small_life.gd", ("nordic_life_2_test",)),
    ("scripts/nordic/footsteps.gd", ("nordic_life_2_test",)),
    ("scripts/nordic/light.gd", ("nordic_life_3_test",)),
    ("scripts/nordic/spray.gd", ("nordic_life_3_test",)),
    ("scripts/nordic/traces.gd", ("nordic_life_3_test",)),
    ("scripts/nordic/sky_display.gd", ("sky_display_test",)),
    ("scripts/nordic/clouds.gd", ("sky_display_test",)),
    ("scripts/nordic/work_signs.gd", ("work_poses_test",)),
    ("scripts/characters/work_pose.gd", ("work_poses_test",)),
    ("scripts/characters/", ("nordic_characters_test",)),
    ("scripts/contractor.gd", ("nordic_characters_test",)),
    ("scripts/walker.gd", ("agent_walks_test",)),
    ("scripts/seating/", ("seating_test",)),
    ("scripts/nameplate.gd", ("nameplate_test",)),
    ("scripts/proximity.gd", ("nameplate_test",)),
    ("scripts/residents.gd", ("walks_test",)),
    ("scripts/couriers.gd", ("walks_test",)),
    ("scripts/behaviors/", ("behaviors_test",)),
    ("scripts/voice/", ("voice_test",)),
    ("scripts/explainers/", ("thesis_protos_test",)),
    ("scripts/provenance.gd", ("thesis_protos_test",)),
    ("scripts/ui/chat_format.gd", ("chat_test",)),
)
# The world's steps: the step names' prefix (the names reviews and the base commit's kept results have shown since the
# world was one of two: "Nordic bake", "Nordic smoke test", "Nordic walk probe"), the logs' prefix and the smoke test.
NORDIC = {"scene": SCENE, "prefix": "Nordic ", "log": "nordic-", "smoke": "tests/nordic_test.gd"}
# Its last line, and a line for each landmark the player could not reach (tools/walk_probe.gd).
_WALKED = re.compile(r"^WALK done: (\d+) of (\d+) landmarks unreachable", re.M)
_STUCK = "WALK STUCK"
MAX_STUCK_SHOWN = 20
_PROBLEM = re.compile(r"(SCRIPT ERROR|Parse Error|ERROR:|Assertion failed|Invalid|Identifier|not declared|Cannot)")
# Engine chatter that says nothing about the world (the keychain one, and on Linux xdg-user-dir, which Godot runs at
# start and the sandbox has no programs for, are the sandbox doing its job).
_NOISE = re.compile(r"^(Godot Engine v|\s+at: |ERROR: Condition \"ret != noErr\"|WARNING: \d+ RIDs of type|"
                    r"ERROR: Cannot create pipe from command: \"xdg-user-dir\" |"
                    r"Vulkan|Metal|OpenGL|Using |Shader cache)")
# The first line of every error Godot reports: ERROR, SCRIPT ERROR, SHADER ERROR and the like.
_ERROR = re.compile(r"^(?:[A-Z]+ )*ERROR: ")
_FRAME = re.compile(r"^\s+\[\d+\] ")
# The world's own connection to the Agora server. The sandbox has no network, so it always fails there.
_CLIENT = "(res://scripts/sidecar_client.gd:"
MAX_ERRORS_SHOWN = 8
# One bake or render at a time: they share the private copy's files and the GPU. Taken through concurrency.godot_turn(),
# which also holds a slot in the machine's GPU queue (~/.local/bin/gpu-slot) when there is one.
GODOT_LOCK = asyncio.Lock()


def notes(output: str, limit: int = 20) -> list[str]:
    """What the world's own scripts printed while baking: counts, measurements and their warnings."""
    lines = [line.rstrip() for line in output.splitlines() if line.strip() and not _NOISE.match(line)]
    return [line[:300] for line in lines[-limit:]]


def errors(output: str) -> list[str]:
    """Every error Godot reported, each with the lines under it that say where, leaving out engine chatter
    (_NOISE) and the world's own client failing to reach the Agora server, which the sandbox gives no network.

    The exit code and a PASS line are not enough: in a headless run a failed assert() prints SCRIPT ERROR,
    skips the rest of that function, and the script still goes on to print PASS and exit 0."""
    blocks: list[list[str]] = []
    current: list[str] | None = None
    for line in output.splitlines():
        if _ERROR.match(line):
            current = [line.rstrip()]
            blocks.append(current)
        elif current is not None and line[:1].isspace() and line.strip():
            current.append(line.rstrip())
        else:
            current = None
    return ["\n".join(block) for block in blocks if not _harmless(block)]


def _harmless(block: list[str]) -> bool:
    head = block[0]
    if not head.startswith("ERROR: "):
        return False  # SCRIPT ERROR (a failed assert, a parse or runtime error) always counts
    if _NOISE.match(head):
        return True
    frames = [line for line in block[1:] if _FRAME.match(line)]
    return bool(frames) and _CLIENT in frames[0]


def _reported(found: list[str]) -> str:
    """The errors for the check report, in full, a few at most."""
    shown = found[:MAX_ERRORS_SHOWN]
    more = f"\n… and {len(found) - len(shown)} more" if len(found) > len(shown) else ""
    return ("\n".join(shown) + more)[:6000]


def _counted(found: list[str]) -> str:
    first = found[0].splitlines()[0][:200]
    return f"Godot reported {len(found)} error{'s' if len(found) != 1 else ''}, first: {first}"


def changed_paths(repo: Path, base: str, tip: str) -> list[str] | None:
    """The paths a committed change (base..tip) touches, or None when git can't say."""
    try:
        raw = git(repo, "diff", "--name-only", "-z", "--no-renames", base, tip, raw=True)
    except Exception:
        return None
    return [path for path in raw.split("\0") if path]


def _install(tree: Path, repo: Path, scene: str) -> bool:
    """Copy the scene a bake saved in the throwaway copy into the checkout. Only that file: nothing reached through
    a link, at any depth."""
    source, target = tree / scene, repo / scene
    inside = os.path.realpath(source) == os.path.join(os.path.realpath(tree), scene)
    if not inside or source.is_symlink() or not source.is_file():
        return False
    temp = target.with_name(target.name + ".agora-tmp")
    shutil.copyfile(source, temp)
    os.replace(temp, target)
    return True


def world_tests(changes: list[str], root: Path) -> tuple[list[str], list[str]]:
    """The world's tests the checks run for a change, by name (lab_test), and those left out by the cap: every test
    it adds or edits (tests/<name>_test.gd still there), then those TESTS_FOR maps its other files to (at most
    MAX_MAPPED_TESTS), at most MAX_WORLD_TESTS in all. Never the end-to-end ones (TESTS_NOT_RUN) nor the smoke test,
    which runs as its own step."""
    smoke = {NORDIC["smoke"][len(TESTS):-3]}
    names: list[str] = []
    for path in changes:
        name = path[len(TESTS):-3] if path.startswith(TESTS) and path.endswith("_test.gd") else ""
        if name and "/" not in name and (root / path).is_file() and not (root / path).is_symlink() \
                and name not in TESTS_NOT_RUN and name not in smoke and name not in names:
            names.append(name)
    mapped: list[str] = []
    for path in changes:
        for prefix, tests in TESTS_FOR:
            if path.startswith(prefix):
                mapped += [name for name in tests if name not in names and name not in mapped and name not in smoke
                           and (root / TESTS / f"{name}.gd").is_file()]
                break
    wanted = names + mapped[:MAX_MAPPED_TESTS]
    return wanted[:MAX_WORLD_TESTS], wanted[MAX_WORLD_TESTS:] + mapped[MAX_MAPPED_TESTS:]


# ---- a failure already on main (DECISIONS 217) ------------------------------------------------------------------------
# A failed step is compared with the same step on the change's base commit. Its failure is "already failing on main"
# when the base's failed too and everything the change's said went wrong (the first line of each error, numbers left
# out; for the walk probe each landmark the player couldn't reach) the base's said as well. A failure with nothing to
# compare (a timeout, a bake that saved no scene, no error line) always counts as new. Each base commit's results are
# kept in AGORA_HOME/checks/base/<key>-<sha>.json, so a base is checked once, not on every run.
MAX_BASES_KEPT = 60
_LEG = re.compile(r"^WALK STUCK\s+(.*?)\s+at \(")


def signature(found: list[str], output: str = "") -> list[str] | None:
    """What a failed step said went wrong, comparable across commits: the first line of each error with its numbers
    left out, and each landmark the walk could not reach. None when there is nothing to compare."""
    said = {re.sub(r"\d+(?:\.\d+)?", "#", " ".join(block.splitlines()[0].split())) for block in found}
    said |= {"WALK STUCK " + match[1] for match in map(_LEG.match, output.splitlines()) if match}
    return sorted(said) or None


def already_failing(signature_now: list[str] | None, base: dict | None) -> bool:
    """Whether a failure with this signature is one the base commit had already (`base`: its step's record)."""
    if not signature_now or not isinstance(base, dict) or base.get("passed") or not base.get("signature"):
        return False
    return set(signature_now) <= set(base["signature"])


def _base_path(key: str, sha: str) -> Path:
    return agora_home() / "checks" / "base" / f"{re.sub(r'[^A-Za-z0-9_-]+', '-', key)}-{sha}.json"


def load_base(key: str, sha: str) -> dict:
    """The kept results of the base commit `sha`'s steps, by step name."""
    try:
        records = json.loads(_base_path(key, sha).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return records if isinstance(records, dict) else {}


def save_base(key: str, sha: str, records: dict) -> None:
    path = _base_path(key, sha)
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        write_json(path, records)
        kept = sorted(path.parent.glob("*.json"), key=lambda item: item.stat().st_mtime, reverse=True)
        for old in kept[MAX_BASES_KEPT:]:
            old.unlink(missing_ok=True)
    except OSError as error:
        server_log.warning("couldn't keep the base commit's check results: %s", error)


def mark_on_main(step: dict, base: dict | None, sha: str) -> bool:
    """Mark a failed step "already failing on main" when its base commit's same step failed the same way."""
    if step.get("passed") or not already_failing(step.get("signature"), base):
        return False
    step["on_main"] = True
    step["summary"] = f"already failing on main (base {sha[:7]}), so not this change's: {step.get('summary', '')}"
    return True


def ok(step: dict) -> bool:
    """A step that passed, or failed only as it already did on main."""
    return bool(step.get("passed") or step.get("on_main"))


async def bake(root: Path, repo: Path, out: Path, name: str = "bake") -> tuple[sandbox.Result, bool, str]:
    """Bake the world in the sandbox: the run, whether it baked, and the bake's own "Baked ..." line."""
    result = await sandbox.run([str(sandbox.GODOT), "--headless", "--path", str(root), "--script",
                                "tools/bake_environment.gd"], cwd=root, out=out, name=name,
                               writable=[root], readable=[repo / "assets" / "external"], timeout=BAKE_TIMEOUT)
    baked = re.search(r"^Baked .*$", result.output, re.M)
    return result, result.code == 0 and baked is not None, baked.group(0) if baked else "the world did not bake"


def smoked(result: sandbox.Result) -> tuple[bool, str, str]:
    """The smoke test's verdict, summary and reported errors: exit 0, a PASS line and no error."""
    found = errors(result.output)
    if result.code == 0 and "PASS:" in result.output and not found:
        return True, "all assertions passed", ""
    if found:
        return False, _counted(found), _reported(found)
    return False, "an assertion or script error stopped it", ""


def walked(result: sandbox.Result) -> tuple[bool, str, str]:
    """The walk probe's verdict, summary and excerpt. It passes only on "WALK done: 0 of", with no landmark
    the player got stuck before, exit 0 and no error. On a failure the excerpt is where the player got stuck
    (the probe's WALK STUCK lines: the leg, where the player stood and where it was going), then any errors."""
    found = errors(result.output)
    done = _WALKED.findall(result.output)
    stuck = [line.rstrip() for line in result.output.splitlines() if line.startswith(_STUCK)]
    if result.code == 0 and done and done[-1][0] == "0" and not stuck and not found:
        return True, f"the player reached all {done[-1][1]} landmarks", ""
    shown = stuck[:MAX_STUCK_SHOWN] + ([f"… and {len(stuck) - MAX_STUCK_SHOWN} more"]
                                       if len(stuck) > MAX_STUCK_SHOWN else [])
    excerpt = "\n".join(shown + ([_reported(found)] if found else []))[:6000]
    unreachable = len(stuck) or (int(done[-1][0]) if done else 0)
    if unreachable:
        total = int(done[-1][1]) if done else unreachable
        of = f" of {total}" if done else ""
        summary = f"the player could not reach {unreachable}{of} landmark{'s' if total != 1 else ''}"
    elif found:
        summary = _counted(found)
    elif not done:
        summary = "the walk did not finish"
    else:
        summary = f"the probe exited with code {result.code}"
    return False, summary, excerpt


def _excerpt(output: str, limit: int = 40) -> str:
    """The lines a person (or the lead) needs: errors with the line after each, else the tail."""
    lines = output.splitlines()
    picked: list[str] = []
    for index, line in enumerate(lines):
        if _PROBLEM.search(line) and "sidecar_client.gd" not in line and "Could not open a connection" not in line:
            picked.extend(lines[index: index + 2])
        if len(picked) >= limit:
            break
    if not picked:
        picked = lines[-12:]
    return "\n".join(dict.fromkeys(line.rstrip() for line in picked))[:6000]


def summary_text(result: dict) -> str:
    """A compact report for the lead (and the Checks artifact)."""
    if not result.get("ran"):
        return "Checks did not run: " + result.get("reason", "unknown reason")
    lines = ["Checks " + ("PASSED" if result["passed"] else "FAILED")]
    for step in result["steps"]:
        verdict = "passed" if step["passed"] else "failed, as on main" if step.get("on_main") else "FAILED"
        lines.append(f"- {step['name']}: {verdict} ({step['seconds']:.0f}s) {step['summary']}")
        if not ok(step) and step.get("excerpt"):
            lines.append(step["excerpt"])
        elif step.get("notes"):
            lines.append("  What the world's scripts printed:\n" + "\n".join(f"    {line}" for line in step["notes"]))
    if result.get("tests_not_run"):
        lines.append("- world tests not run (at most " + str(MAX_WORLD_TESTS) + " a check): "
                     + ", ".join(result["tests_not_run"]))
    on_main = on_main_text(result)
    if on_main:
        lines.append(on_main + " Say so in your summary; fix them only if the task asks.")
    if result.get("violations"):
        lines.append("Files tasks may not change were changed: " + ", ".join(result["violations"]))
    return "\n".join(lines)


def review_steps(result: dict) -> list[dict]:
    """The steps as a review records them: name, verdict, time and summary, and whether a failure was already on main
    (automerge and lab_merge let only those through)."""
    return [{**{key: step[key] for key in ("name", "passed", "seconds", "summary")},
             **({"on_main": True} if step.get("on_main") else {})} for step in result["steps"]]


def on_main_text(result: dict) -> str:
    """One sentence naming the checks that failed only as they already did on the base commit, or ""."""
    names = [str(step.get("name")) for step in result.get("steps") or [] if isinstance(step, dict)
             and step.get("on_main")]
    if not names:
        return ""
    base = str(result.get("base") or "")[:7]
    return (f"Already failing on main before this change (base commit {base}), so not blocking it: "
            + ", ".join(names) + ".")


# A step's summary that says only that something went wrong; the reason then quotes the step's first useful line too.
_VAGUE = ("an assertion or script error stopped it", "timed out", "the walk did not finish")


def shown_path(path: object) -> str:
    """A path as the owner reads it: their home folder as ~."""
    text = str(path or "")
    home = str(Path.home())
    return "~" + text[len(home):] if home and text.startswith(home + os.sep) else text


def failure_reason(result: dict) -> str:
    """Why the checks failed, in one plain clause: the first failed step and the first useful thing it said, then
    where its full log is. Put first in any failure's words, so no cut ever drops it (it once sat behind a bake's
    notes and a 600-character cut, and "the cause is unknown" was all the owner heard)."""
    if not result.get("ran"):
        return "the final checks did not run: " + str(result.get("reason") or "no reason given")
    steps = [step for step in result.get("steps", []) if isinstance(step, dict)]
    failed = next((step for step in steps if not ok(step)), None)
    if failed is None:
        if result.get("violations"):
            return "the final checks stopped: files tasks may not change were changed: " + ", ".join(
                str(path) for path in result["violations"][:6])
        return "the final checks did not finish every step"
    said = " ".join(str(failed.get("summary") or "").split()) or "no summary"
    excerpt = [line.strip() for line in str(failed.get("excerpt") or "").splitlines() if line.strip()]
    if excerpt and (said in _VAGUE or not said):
        said = f"{said}: {excerpt[0][:200]}"
    where = f" (full log: {shown_path(failed['log'])})" if failed.get("log") else ""
    return f"the final check failed: {failed.get('name', 'a check')} said {said[:300]}{where}"


# The start of a run's reason when its checks can't run on this computer (jobs.CANT_RUN reads it: the job stops there).
CANT_CHECK = "The checks can't run on this computer"


def cannot_run(result: dict) -> str:
    """Why the checks can't run on this computer at all, or "": none ran (no sandbox, no Godot), or every step that
    failed says it did not run (a project's missing .venv too). Nothing in a change fixes that, so the run ends at once
    rather than sending its lead back to try again (15 October: the Analyst went round three times in each of three
    runs, saying each time that no edit could make the checks start)."""
    if not result.get("ran"):
        return str(result.get("reason") or "no reason given")
    failed = [step for step in result.get("steps", []) if isinstance(step, dict) and not ok(step)]
    if failed and all(str(step.get("summary") or "").startswith("did not run") for step in failed):
        return "; ".join(f"{step.get('name', 'a check')} {step['summary']}" for step in failed)[:400]
    return ""


# ---- the frame budget of a new building (DECISIONS 187) ---------------------------------------------------------------
# The owner plays at Ultra, 2560x1440, at 60 fps or better (DECISIONS 113); a new building must keep that. Timed by
# tools/bench.gd in a sandboxed window (the world the change baked, Ultra, the picture drawn at exactly
# 2560x1440), from the Arrival (the lodge's deck, the world's slowest view: about 75 fps in October 2026, DECISIONS
# 174) and each changed building's generic views (tools/nordic_views.gd: building_<model>, inside_<model>), against
# bench.gd's own Ultra floor: the owner's 60 with a tenth to spare.
BUDGET_FPS = 66.0
ALWAYS_TIMED = ("Arrival",)
BUDGET_MS = 1000.0 / BUDGET_FPS
BUDGET_TIMEOUT = 420.0
_BENCH_VIEW = re.compile(r"^(\S+)\s+([\d.]+) fps\s+frame\s+([\d.]+) ms\s+gpu\s+([\d.]+) ms\s+cpu\s+([\d.]+) ms", re.M)


def budget_verdict(output: str, views: list[str]) -> tuple[bool, str, str]:
    """(passed, summary, excerpt) from bench's per-view lines. A view passes at BUDGET_FPS or more; one under it still
    passes when its own GPU and CPU time each fit in 90% of a frame (the card was shared with other work, which a
    shared machine's gpu-slot allows, so the frame count says less than the GPU's own timestamps)."""
    timed = [(name, float(fps), float(frame), float(gpu), float(cpu)) for name, fps, frame, gpu, cpu
             in _BENCH_VIEW.findall(output) if name in views]
    if not [view for view in timed if view[0] not in ALWAYS_TIMED]:
        return False, ("no view of the building could be timed (is it placed in scripts/nordic/layout.gd's BUILDINGS "
                       "under its model's name?)"), _excerpt(output)
    slowest = min(timed, key=lambda view: view[1])
    over = [view for view in timed if view[1] < BUDGET_FPS
            and (view[3] > BUDGET_MS * 0.9 or view[4] > BUDGET_MS * 0.9)]
    lines = "\n".join(f"{name}: {fps:.0f} fps, gpu {gpu:.2f} ms, cpu {cpu:.1f} ms" for name, fps, _, gpu, cpu in timed)
    name, fps, _, gpu, _ = slowest
    if over:
        worst = over[0]
        return False, (f"{worst[0]} draws at {worst[1]:.0f} fps (gpu {worst[3]:.2f} ms, cpu {worst[4]:.1f} ms) at Ultra "
                       f"2560x1440, under the {BUDGET_FPS:.0f} fps floor"), lines
    shared = "" if fps >= BUDGET_FPS else " (the GPU was shared: its own time fits)"
    return True, (f"Ultra at 2560x1440: slowest {name} at {fps:.0f} fps, gpu {gpu:.2f} ms, within the "
                  f"{BUDGET_FPS:.0f} fps floor{shared}"), ""


async def budget(root: Path, repo: Path, out: Path, models: list[str]) -> dict:
    """The frame budget step: the building views of `models` timed in a sandboxed window. A step dict, as the checks
    record them; it fails when it can't run (no display): a building's cost is then unknown, and the change asks."""
    views = [*ALWAYS_TIMED, *(view for model in models for view in (f"building_{model}", f"inside_{model}"))]
    step = {"name": "Nordic frame budget", "passed": False, "seconds": 0.0, "summary": "", "excerpt": "",
            "log": str(out / "budget.log")}
    problem = sandbox.window_problem()
    if not models:
        step["summary"] = "no building model in the change to time"
        return step
    if problem:
        step["summary"] = f"not timed: {problem}"
        return step
    godot = await asyncio.to_thread(sandbox.sandboxed_godot)
    # No sound device in the sandbox (and none needed to time a picture): the dummy driver, not an error.
    result = await sandbox.run([str(godot), "--path", str(root), "--windowed", "--resolution", "1280x720",
                                "--audio-driver", "Dummy", "--script",
                                "tools/bench.gd", "--", "--quality=ultra", "--size=2560x1440",
                                "--group=buildings", f"--views={','.join(views)}", f"--floor={BUDGET_FPS:g}"],
                               cwd=root, out=out, name="budget", writable=[root],
                               readable=[repo / "assets" / "external"], timeout=BUDGET_TIMEOUT, window=True,
                               done_marker="BENCH slowest per quality")
    step["seconds"] = round(result.seconds, 1)
    passed, summary, excerpt = budget_verdict(result.output, views)
    found = errors(result.output)
    if passed and found:
        passed, summary, excerpt = False, f"timed, but {_counted(found)}", _reported(found)
    if result.timed_out and not result.done:
        passed, summary = False, "timed out"
    step.update(passed=passed, summary=summary, excerpt="" if passed else excerpt)
    return step


async def godot_step(kind: str, root: Path, repo: Path, out: Path, test: str = "", tag: str = "") -> dict:
    """One Godot step on a copy at `root` (the task's worktree, or the base commit's copy with tag "base-"), in the
    sandbox: the world's "bake", "smoke" test or "walk" probe, or a world "test" by name. The step as the checks record
    it, with what went wrong comparable across commits (its "signature") and, for a bake, whether it saved a scene."""
    readable = [repo / "assets" / "external"]
    world = NORDIC
    if kind == "bake":
        result, made, summary = await bake(root, repo, out, name=tag + world["log"] + "bake")
        found = errors(result.output)
        if made and found:
            summary = f"{summary.rstrip('.')}, but {_counted(found)}"
        step = Checks._step(world["prefix"] + "bake", result, made and not found, summary,
                            _reported(found) if found else "")
        step.update(notes=notes(result.output), log=str(out / f"{tag}{world['log']}bake.log"),
                    scene=made and not result.timed_out, signature=signature(found) if made else None)
        return step
    if kind == "test":
        name, script, flags, options = f"world test {test}", f"{TESTS}{test}.gd", TEST_FLAGS.get(test, ()), ()
        timeout, verdict, log = WORLD_TEST_TIMEOUT, smoked, f"{tag}test-{test}"
    elif kind == "smoke":
        name, script, flags, options = world["prefix"] + "smoke test", world["smoke"], (), ()
        timeout, verdict, log = SMOKE_TIMEOUT, smoked, tag + world["log"] + "smoke"
    else:
        name, script, flags, options = world["prefix"] + "walk probe", "tools/walk_probe.gd", WALK_FLAGS, ()
        timeout, verdict, log = WALK_TIMEOUT, walked, tag + world["log"] + "walk"
    result = await sandbox.run([str(sandbox.GODOT), "--headless", *flags, "--path", str(root), "--script", script,
                                *options], cwd=root, out=out, name=log, writable=[root], readable=readable,
                               timeout=timeout)
    step = Checks._step(name, result, *verdict(result))
    step.update(log=str(out / f"{log}.log"),
                signature=None if result.timed_out else signature(errors(result.output), result.output))
    return step


class Baseline:
    """The change's base commit, checked only for the steps that failed on the change, once per base commit (kept in
    AGORA_HOME/checks/base): a throwaway copy of it, the world baked there as needed, removed when the checks end."""

    def __init__(self, workspace: Workspace, out: Path):
        self.repo, self.sha, self.out = workspace.repo, str(workspace.base or ""), out
        self.records = load_base("agora", self.sha) if self.sha else {}
        self.tree: Path | None = None
        self.scene: bool | None = None  # whether the bake saved a scene in the copy (None: not baked yet)

    async def record(self, step: dict) -> dict | None:
        """The base commit's result for this step ({"passed", "signature"}), from what's kept or by running it there;
        None when there is nothing to compare (a test the change adds, a copy git can't make)."""
        name = step["name"]
        if not self.sha:
            return None
        if name in self.records:
            return self.records[name]
        try:
            record = await self._run(step["kind"], step.get("test", ""))
        except Exception as error:  # the base can't be checked: the failure counts as the change's, as it always did
            server_log.warning("couldn't check the base commit %s for %s: %s", self.sha[:12], name, error)
            return None
        if record is not None:
            self.records[name] = record
            await asyncio.to_thread(save_base, "agora", self.sha, self.records)
        return record

    async def _run(self, kind: str, test: str) -> dict | None:
        if self.tree is None:
            tree = agora_home() / "worktrees" / f"base-{self.sha[:12]}"
            self.tree = await asyncio.to_thread(detached_copy, self.repo, self.sha, tree)
        if kind == "bake":
            return await self._bake()
        if kind == "test" and not (self.tree / TESTS / f"{test}.gd").is_file():
            return None  # a test the change adds: nothing on main to compare
        if self.scene is None:
            await self._bake()
        if not self.scene:
            return {"passed": False, "signature": None}  # the base didn't bake: nothing to compare
        step = await godot_step(kind, self.tree, self.repo, self.out, test=test, tag="base-")
        return {"passed": bool(step["passed"]), "signature": step.get("signature")}

    async def _bake(self) -> dict:
        step = await godot_step("bake", self.tree, self.repo, self.out, tag="base-")
        self.scene = bool(step.get("scene"))
        record = {"passed": bool(step["passed"]), "signature": step.get("signature")}
        self.records.setdefault(NORDIC["prefix"] + "bake", record)
        return record

    async def close(self) -> None:
        if self.tree is not None:
            await asyncio.to_thread(remove_detached, self.repo, self.tree)
            self.tree = None


# What a step carries only while the checks run.
_WORKING = ("signature", "kind", "test", "scene", "compared")


class Checks:
    """Bake the world, run the headless smoke test, then walk the player between the landmarks (the walk probe),
    all sandboxed, on the task's worktree; then the world's tests the change touches or that cover its files
    (world_tests()). Each step runs only after the one before passed, or failed only as it already did on main
    (Baseline)."""

    label = "bake, smoke test and walk probe, and the world tests the change touches (sandboxed)"

    async def run(self, workspace: Workspace, out: Path) -> dict:
        if not sandbox.available():
            return {"ran": False, "passed": False, "steps": [], "violations": [],
                    "reason": "the checks need " + sandbox.missing()}
        # Decided from the change before any of its code runs.
        changes = workspace.changes()
        tests, untested = world_tests(changes, workspace.root)
        # The Mason's buildings (DECISIONS 187): its changed Blender scripts are built first, in the sandbox, so the
        # bakes place exactly what the scripts make; and a change to a building is timed at Ultra (budget()).
        scripts = blender.script_names(changes, workspace.root)
        timed = blender.touches_buildings(changes)
        held = await asyncio.to_thread(workspace.tests_held)  # what tests/ holds before any of its code runs
        base = Baseline(workspace, out)
        expected = (1 if scripts else 0) + 3 + len(tests) + (1 if timed else 0)
        steps: list[dict] = []
        violations: list[str] = []
        async with godot_turn():  # one at a time here, and in the machine's GPU queue (concurrency.py)
            try:
                models: list[str] = []
                if scripts:
                    built = await blender.build(workspace.root, workspace.repo, out, scripts)
                    steps.append({"name": "Blender build", "passed": built["passed"],
                                  "seconds": round(built["seconds"], 1), "summary": built["summary"],
                                  "excerpt": "" if built["passed"] else built["excerpt"], "log": built["log"]})
                    models = list(built["models"])
                    violations = self._violations(workspace, held)
                if not steps or (steps[-1]["passed"] and not violations):
                    violations = await self._world(workspace, out, steps, held, base)
                # The world's tests, once the bake saved its scene.
                bakes = [step for step in steps if step.get("kind") == "bake"]
                if tests and not violations and bakes and bakes[0].get("scene") and await self._ok(bakes[0], base):
                    for test in tests:
                        steps.append(await self._test(test, workspace, out))
                        violations = self._violations(workspace, held)
                        if violations:
                            break
                if not violations:  # every failure left is compared with main too, so the report says which are new
                    for step in steps:
                        await self._ok(step, base)
                if timed and len(steps) == expected - 1 and all(ok(s) for s in steps) and not violations:
                    steps.append(await budget(workspace.root, workspace.repo, out,
                                              models or blender.models_in(changes)))
                    violations = self._violations(workspace, held)
            finally:
                await base.close()
        for step in steps:
            for key in _WORKING:
                step.pop(key, None)
        return {"ran": True, "passed": all(ok(s) for s in steps) and len(steps) == expected and not violations,
                "steps": steps, "violations": violations, "tests": tests, "tests_not_run": untested,
                **({"base": base.sha[:12]} if any(step.get("on_main") for step in steps) else {})}

    async def _world(self, workspace: Workspace, out: Path, steps: list[dict], held: dict | None = None,
                     base: Baseline | None = None) -> list[str]:
        """The world's bake, smoke test and walk probe, added to steps, each only after the one before passed or failed
        only as it already did on main. Returns the workspace's violations."""
        violations: list[str] = []
        for kind in ("bake", "smoke", "walk"):
            if kind != "bake" and (violations or not steps[-1].get("scene", True)
                                   or not await self._ok(steps[-1], base)):
                break
            # Each step loads the world the bake saved and runs the task's code in it, the same way, in the sandbox.
            step = await godot_step(kind, workspace.root, workspace.repo, out)
            step.update(kind=kind)
            steps.append(step)
            violations = self._violations(workspace, held)
        return violations

    async def _test(self, test: str, workspace: Workspace, out: Path) -> dict:
        """A world test, run once more when it fails with an error (a test can be flaky): passing the second time
        passes, and says so."""
        step = await godot_step("test", workspace.root, workspace.repo, out, test=test)
        if not step["passed"] and step.get("signature") is not None:
            again = await godot_step("test", workspace.root, workspace.repo, out, test=test, tag="again-")
            if again["passed"]:
                again["summary"] = f"passed the second time (the first run said: {step['summary']}), so it may be flaky"
                step = again
        step.update(kind="test", test=test)
        return step

    @staticmethod
    async def _ok(step: dict, base: Baseline | None) -> bool:
        """Whether a step passed, or failed only as the same step did on the base commit (asked once, when it fails)."""
        if ok(step) or base is None or not step.get("kind") or step.get("signature") is None or step.get("compared"):
            return ok(step)
        step["compared"] = True
        mark_on_main(step, await base.record(step), base.sha)
        return ok(step)

    async def bake_into(self, repo: Path, commit: str, out: Path) -> dict:
        """After a merge: bake the merged commit and put the scene it saves into the user's checkout.

        The baked scene is not in git (a binary nobody can review), so the world the user runs is always built from
        code they approved. The bake runs in the sandbox on a throwaway copy; only the finished file is copied across,
        so nothing runs in, or writes to, the user's own checkout."""
        if not sandbox.available():
            return {"ran": False, "baked": False, "summary": "the bake needs " + sandbox.missing()}
        tree = agora_home() / "worktrees" / f"bake-{commit[:12]}"
        await asyncio.to_thread(detached_copy, repo, commit, tree)
        try:
            async with godot_turn():
                result, baked, summary = await bake(tree, repo, out, name="merged-" + NORDIC["log"] + "bake")
                if not baked:
                    return {"ran": True, "baked": False, "summary": f"{summary}\n{_excerpt(result.output)}"}
                if not await asyncio.to_thread(_install, tree, repo, SCENE):
                    return {"ran": True, "baked": False, "summary": "the bake left no scene file"}
            return {"ran": True, "baked": True, "summary": summary}
        finally:
            await asyncio.to_thread(remove_detached, repo, tree)

    @staticmethod
    def _violations(workspace: Workspace, held: dict | None) -> list[str]:
        """The workspace's rules, and whether a test changed while the checks ran (the change's code may not write one,
        though its tools may: DECISIONS 163)."""
        return workspace.violations() + (workspace.tests_moved(held) if held is not None else [])

    @staticmethod
    def _step(name: str, result: sandbox.Result, passed: bool, summary: str, reported: str = "") -> dict:
        if result.timed_out:
            passed, summary = False, "timed out"
        return {"name": name, "passed": passed, "seconds": round(result.seconds, 1), "summary": summary,
                "excerpt": "" if passed else (reported or _excerpt(result.output))}


class FakeChecks:
    """For tests and the offline test model: reports a pass without running Godot, and says so."""

    label = "offline test model: checks not run"

    async def run(self, workspace: Workspace, out: Path) -> dict:
        await asyncio.sleep(0)
        violations = workspace.violations()
        step = {"name": "offline checks", "passed": True, "seconds": 0.0,
                "summary": "not run: the offline test model does not run Godot", "excerpt": ""}
        return {"ran": True, "passed": not violations, "steps": [step], "violations": violations, "fake": True}

    async def bake_into(self, repo: Path, commit: str, out: Path) -> dict:
        await asyncio.sleep(0)
        return {"ran": False, "baked": False, "summary": "the offline test model does not run Godot"}
